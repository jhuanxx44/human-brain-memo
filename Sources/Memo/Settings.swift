import SwiftUI
import AppKit
import MemoCore

/// 视图。config.json 的 views 决定显示哪些、什么顺序。
enum ViewMode: String, CaseIterable {
    case today, week, project

    var label: String {
        switch self {
        case .today: return tr("今天", "Today")
        case .week: return tr("本周", "Week")
        case .project: return tr("项目", "Projects")
        }
    }
}

/// config.json 的原始结构。所有字段都可以省略，省略的用默认值。
struct ConfigFile: Codable {
    struct FontConf: Codable { var family: String?; var size: Double? }
    struct ThemeConf: Codable {
        var background: String?
        var tag: String?
    }
    /// 旧版 config 里的 color 字段仍能解析，但不再使用：类别一律灰色显示。
    struct KindConf: Codable { var name: String; var color: String? }
    struct MarkConf: Codable { var mark: String; var label: String? }
    struct ShowConf: Codable {
        var filterBar: Bool?
        var kindHeaders: Bool?
        var tags: Bool?
        var agents: Bool?
        var carryOver: Bool?
        var progress: Bool?
        var weekends: Bool?
        var waitingPulse: Bool?
    }

    var language: String?
    var font: FontConf?
    var theme: ThemeConf?
    var kinds: [KindConf]?
    var marks: [MarkConf]?
    var views: [String]?
    var show: ShowConf?
    /// 全局快捷键，空字符串关闭
    var hotkey: String?
}

struct MarkStyle: Equatable {
    var mark: String
    var label: String
}

struct ShowOptions: Equatable {
    var filterBar = true
    var kindHeaders = true
    var tags = true
    var agents = false
    var carryOver = true
    var progress = true
    var weekends = false
    var waitingPulse = true
}

/// 合并默认值之后的配置。
struct Resolved: Equatable {
    var language: Lang = .zh
    var fontFamily = ""
    var fontSize: CGFloat = 13
    var background = "#FEF8DB"
    var tag = "#007AFF"
    /// 类别完全由用户定义，默认没有。
    var kinds: [String] = []
    var marks = [
        MarkStyle(mark: "🔥", label: "紧急"),
        MarkStyle(mark: "🚩", label: "重点"),
    ]
    var views: [ViewMode] = ViewMode.allCases
    var show = ShowOptions()
    var hotkey = "ctrl+option+m"

    init() {}

    init(_ c: ConfigFile) {
        if let l = c.language?.trimmingCharacters(in: .whitespaces).lowercased(), l.hasPrefix("en") { language = .en }
        if c.marks == nil && language == .en {
            marks = [MarkStyle(mark: "🔥", label: "Urgent"), MarkStyle(mark: "🚩", label: "Key")]
        }
        if let f = c.font?.family { fontFamily = f.trimmingCharacters(in: .whitespaces) }
        if let s = c.font?.size, s >= 8, s <= 40 { fontSize = CGFloat(s) }
        if let t = c.theme {
            background = t.background ?? background
            tag = t.tag ?? tag
        }
        if let ks = c.kinds {
            var seen = Set<String>()
            kinds = ks.compactMap { k in
                let n = k.name.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty, !n.contains(" "), !n.contains(":"), seen.insert(n.lowercased()).inserted else { return nil }
                return n
            }
        }
        if let ps = c.marks {
            var seen = Set<String>()
            marks = ps.compactMap { p in
                let m = p.mark.trimmingCharacters(in: .whitespaces)
                guard !m.isEmpty, !m.contains(" "), !m.hasPrefix("#"), !m.hasPrefix("@"), seen.insert(m).inserted else { return nil }
                return MarkStyle(mark: m, label: p.label ?? "")
            }
        }
        if let h = c.hotkey { hotkey = h.trimmingCharacters(in: .whitespaces) }
        if let vs = c.views {
            var seen = Set<ViewMode>()
            let parsed = vs.compactMap { ViewMode(rawValue: $0.lowercased()) }.filter { seen.insert($0).inserted }
            if !parsed.isEmpty { views = parsed }
        }
        if let s = c.show {
            show.filterBar = s.filterBar ?? show.filterBar
            show.kindHeaders = s.kindHeaders ?? show.kindHeaders
            show.tags = s.tags ?? show.tags
            show.agents = s.agents ?? show.agents
            show.carryOver = s.carryOver ?? show.carryOver
            show.progress = s.progress ?? show.progress
            show.weekends = s.weekends ?? show.weekends
            show.waitingPulse = s.waitingPulse ?? show.waitingPulse
        }
    }
}

/// 读数据目录里的 config.json，文件改了 1 秒内生效。JSON 写错时保留上一次的配置并显示错误。
final class Settings: ObservableObject {
    static var url: URL { Store.dir.appendingPathComponent("config.json") }
    static var memoURL: URL { Store.dir.appendingPathComponent("memo.md") }

    @Published private(set) var r = Resolved()
    @Published private(set) var error: String?
    /// 配置变化后调用（类别变了要重新解析周文件）。
    var onChange: (() -> Void)?

    private var lastStamp: (Date, Int)?
    private var timer: Timer?

    init() {
        try? FileManager.default.createDirectory(at: Store.dir, withIntermediateDirectories: true)
        Settings.writeIfMissing(Settings.url, Settings.defaultConfig)
        load()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    /// 文件不存在时写入默认内容。用 attributesOfItem 判断，它不跟随符号链接：
    /// 指向不存在的符号链接不会被一个普通文件替换掉。
    private static func writeIfMissing(_ url: URL, _ content: String) {
        guard (try? FileManager.default.attributesOfItem(atPath: url.path)) == nil else { return }
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func stamp() -> (Date, Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: Settings.url.path) else { return nil }
        return ((a[.modificationDate] as? Date) ?? .distantPast, (a[.size] as? Int) ?? 0)
    }

    private func tick() {
        let s = stamp()
        if s?.0 != lastStamp?.0 || s?.1 != lastStamp?.1 { load() }
        writeMemoIfMissing()
    }

    /// memo.md 不存在时按当前语言生成。切到英文后删掉它，就会得到英文模板。
    private func writeMemoIfMissing() {
        Settings.writeIfMissing(Settings.memoURL, r.language == .en ? Settings.defaultMemoEn : Settings.defaultMemo)
        // config.json 被删了就重建一份默认的，用户随时有文件可改
        Settings.writeIfMissing(Settings.url, Settings.defaultConfig)
    }

    private func load() {
        lastStamp = stamp()
        var next = Resolved()
        if let data = try? Data(contentsOf: Settings.url) {
            do {
                next = Resolved(try JSONDecoder().decode(ConfigFile.self, from: data))
                error = nil
            } catch {
                self.error = tr("config.json 解析失败，继续用上一版配置：", "Couldn't parse config.json, still using the last good version: ") + Settings.describe(error)
                return
            }
        } else {
            error = nil
        }
        Lang.current = next.language
        Kinds.names = next.kinds
        Marks.marks = next.marks.map(\.mark)
        if next != r {
            r = next
            onChange?()
        }
        writeMemoIfMissing()
    }

    private static func describe(_ e: Error) -> String {
        switch e {
        case DecodingError.dataCorrupted(let c): return c.debugDescription
        case DecodingError.typeMismatch(_, let c), DecodingError.valueNotFound(_, let c), DecodingError.keyNotFound(_, let c):
            let path = c.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? c.debugDescription : "\(path)：\(c.debugDescription)"
        default: return e.localizedDescription
        }
    }

    // MARK: 取值

    var nsPaper: NSColor { Settings.nsColor(r.background) ?? .windowBackgroundColor }

    var paper: Color { Color(nsColor: nsPaper) }
    var tagColor: Color { Settings.color(r.tag, .blue) }
    var kindNames: [String] { r.kinds }

    func kindRank(_ name: String?) -> Int {
        name.flatMap { n in r.kinds.firstIndex(of: n) } ?? r.kinds.count
    }

    /// base 是默认字号 13 时的尺寸，按 config 的 font.size 等比缩放。
    func font(_ base: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        let size = base * r.fontSize / 13
        if mono { return .system(size: size, weight: weight, design: .monospaced) }
        if r.fontFamily.isEmpty { return .system(size: size, weight: weight) }
        return .custom(r.fontFamily, size: size).weight(weight)
    }

    static func color(_ hex: String, _ fallback: Color) -> Color {
        nsColor(hex).map { Color(nsColor: $0) } ?? fallback
    }

    /// "#RRGGBB" 或 "#RRGGBBAA"。
    static func nsColor(_ hex: String) -> NSColor? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        let has = s.count == 8
        let r = CGFloat((v >> (has ? 24 : 16)) & 0xFF) / 255
        let g = CGFloat((v >> (has ? 16 : 8)) & 0xFF) / 255
        let b = CGFloat((v >> (has ? 8 : 0)) & 0xFF) / 255
        let a = has ? CGFloat(v & 0xFF) / 255 : 1
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    // MARK: 首次启动写入的默认文件

    static let defaultConfig = """
    {
      "language": "zh",
      "font": { "family": "", "size": 13 },
      "theme": {
        "background": "#FEF8DB",
        "tag": "#007AFF"
      },
      "kinds": [],
      "marks": [
        { "mark": "🔥", "label": "紧急" },
        { "mark": "🚩", "label": "重点" }
      ],
      "views": ["today", "week", "project"],
      "hotkey": "ctrl+option+m",
      "show": {
        "filterBar": true,
        "kindHeaders": true,
        "tags": true,
        "agents": false,
        "carryOver": true,
        "progress": true,
        "weekends": false,
        "waitingPulse": true
      }
    }

    """

    static let defaultMemo = """
    # 备忘录说明

    这是我的工作备忘录，主要由 AI 维护。桌面 App 实时显示本目录的周文件。前半是我的要求，可以随时改；「文件格式」一节是 App 解析依赖的，按它写。

    ## 记什么

    - 只记能独立成立的工作：一个调查结论、一个功能、一个 bug。
    - 一次性的问答、查个数、配置小改不单独成条。和某个已有事项相关就写进它的说明行，无关就不记。
    - 一个项目只占一条。对已有事项做的评审、测试、调研、修 bug，都写进那条的说明行，不另起一条，类别不同也一样。
    - 新增前先找已有事项（包括待排和前几天）。不要只比标题：把同标签下的条目逐条看一遍，再用项目名、分支名、编号搜标题和说明行。是同一件事就更新那条。
    - 拿不准是不是同一件时，写进已有那条，并在回复里说一声。
    - 发现和你手头这件事重复的条目，主动合并：保留较早的那条，把另一条的说明挪过去，它的标题记成「曾用名：…」，再删掉它，并在回复里说明合并了哪两条。和你手头无关的重复项不要动，在回复里提一句。
    - 找已有事项时也对照说明行里的「曾用名：」，我可能在窗口里改过标题。你自己改标题时，也在说明行追加一行「曾用名：旧标题」。

    ## 状态

    - 开始做某件事时标 `[~]`（进行中），不分是我还是你在做。
    - 需要我决定、审阅、登录、给数据时标 `[!]`（🙋 等我介入），并在说明行第一句写清要我做什么。我处理完、你接着做时改回 `[~]`。
    - 做完标 `[x]`，不做了标 `[-]`，不删事项（合并重复项除外）。有结论就在说明行追加一句。

    ## 类别

    还没定。在 config.json 的 `kinds` 里加了类别后，在这里写每个类别的含义。写法是放在标题最前，如 `fix: 修登录`。没定义的类别不要写。

    ## 标记

    标记是另一层分类，和状态无关：`🔥` 紧急，`🚩` 重点。写在类别后面、标题开头。标记由我定，没让你加就不要加，也不要改。任务进展只用状态表达，不要用 emoji。

    ## 标签

    只用下面列出的标签，不要自己新建：

    - `#工作`
    - `#个人`

    ## 文件格式

    一周一个文件，放在 `weeks/` 里，本周是 `~/human-brain-memo/weeks/$(date +%G-W%V).md`。顶层只有本文件和 config.json，不要在顶层建周文件。

    ```markdown
    ## 待排
    - [ ] 还没排到哪天的事 #工作 ^k3p

    ## 周三 12-23
    - [~] 🚩 正在做的事 #工作 @claude ↩12-22 ^d4m
        说明行缩进 4 个空格，可以多行。
    - [!] 等我拍板的事 #工作 @codex ^e7q
        要你做：选方案 A 还是 B。
    ```

    - 节标题是 `## 待排` 或 `## 周X MM-DD`，今天的节没有就加。
    - 状态：`[ ]` 未开始，`[~]` 进行中，`[!]` 进行中且等我介入（窗口里显示 🙋），`[x]` 已完成，`[-]` 放弃。
    - 一个事项一行短语。`@claude` / `@codex` 等标明哪个 AI 加的。`#` 后紧跟数字不算标签。
    - `^id` 和 `↩MM-DD` 由 App 维护：新行不用写 ID，已有的不要改。
    - 未完成的事项 App 每天自动挪到今天，不要手动挪。
    - 改之前先重读文件，只改相关的行。以前的周文件一般不要改；没让你改的话，也不要改本文件。

    """

    static let defaultMemoEn = """
    # Memo rules

    This is my work memo, mostly maintained by AI agents. A desktop app shows the week files in this folder live. The first part is my preferences, which I may change at any time. The "File format" section is what the app parses, so follow it exactly.

    ## What to record

    - Only record work that stands on its own: a finding, a feature, a bug.
    - Don't add one-off questions, quick lookups, or small config tweaks as items. If one relates to an existing item, add it to that item's notes; otherwise skip it.
    - One project gets one item. Reviews, tests, research, bug fixes, or launch checks on an existing item go into that item's notes, not a new item, even if the kind differs.
    - Before adding an item, look for an existing one (including the backlog and earlier days). Don't compare titles only: read every item with the same tag, then search titles and notes for the project name, branch name, or number. If it's the same work, update that item.
    - If you're unsure whether it's the same work, add it to the existing item and mention that in your reply.
    - If you find an item that duplicates the work you're doing, merge them: keep the older item, move the other item's notes into it, record its title as "Formerly: …", then delete it, and say in your reply which two you merged. Leave duplicates unrelated to your current work alone and just mention them in your reply.
    - When looking, also check notes lines starting with "Formerly: ". I may have renamed the item in the app. When you rename an item yourself, add a notes line "Formerly: old title".

    ## Status

    - When work starts, mark it `[~]` (in progress), whether I'm doing it or you are.
    - When you need me to decide, review, log in, or provide data, mark it `[!]` (🙋 needs me), and make the first notes line say what I need to do. When I'm done and you continue, set it back to `[~]`.
    - When done, mark `[x]`. If abandoned, mark `[-]`. Never delete items, except when merging duplicates. Add a notes line with the result if there is one.

    ## Kinds

    None yet. After adding kinds to `kinds` in config.json, describe what each one means here. A kind goes before the title, like `fix: login fails`. Don't use kinds that aren't defined.

    ## Marks

    Marks are another layer of grouping, separate from status: `🔥` urgent, `🚩` key. They go after the kind, at the start of the title. I decide the marks. Don't add or change them unless I ask. Express progress only through status, not emoji.

    ## Tags

    Only use the tags listed here. Don't create new ones:

    - `#work`
    - `#personal`

    ## File format

    One file per ISO week, in `weeks/`. This week's file is `~/human-brain-memo/weeks/$(date +%G-W%V).md`. The top level holds only this file and config.json; don't create week files there.

    ```markdown
    ## Backlog
    - [ ] Something not scheduled yet #work ^k3p

    ## Wed 12-23
    - [~] 🚩 Something in progress #work @claude ↩12-22 ^d4m
        Notes are indented 4 spaces and can span several lines.
    - [!] Something waiting on my call #work @codex ^e7q
        Needs you: pick option A or B.
    ```

    - Section headers are `## Backlog` or `## Ddd MM-DD` (Mon to Sun). Add today's section if it's missing. Chinese headers (`## 待排`, `## 周三 12-23`) are also accepted.
    - Status: `[ ]` not started, `[~]` in progress, `[!]` in progress and needs me (shown as 🙋), `[x]` done, `[-]` dropped.
    - One short phrase per item. `@claude` / `@codex` etc. mark which AI added it. `#` followed by a digit is not a tag.
    - The app maintains `^id` and `↩MM-DD`. New lines don't need an ID; don't change existing ones.
    - The app moves unfinished items to today every day. Don't move them yourself.
    - Reread the file before editing and only change the relevant lines. Usually leave earlier week files alone. Don't edit this file unless I ask.

    """
}
