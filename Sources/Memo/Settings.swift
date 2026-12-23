import SwiftUI
import AppKit
import MemoCore

/// 视图。config.json 的 views 决定显示哪些、什么顺序。
enum ViewMode: String, CaseIterable {
    case today, week, project

    var label: String {
        switch self {
        case .today: return "今天"
        case .week: return "本周"
        case .project: return "项目"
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

    var font: FontConf?
    var theme: ThemeConf?
    var kinds: [KindConf]?
    var marks: [MarkConf]?
    var views: [String]?
    var show: ShowConf?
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

    init() {}

    init(_ c: ConfigFile) {
        if let f = c.font?.family { fontFamily = f.trimmingCharacters(in: .whitespaces) }
        if let s = c.font?.size, s >= 8, s <= 40 { fontSize = CGFloat(s) }
        if let t = c.theme {
            background = t.background ?? background
            tag = t.tag ?? tag
        }
        if let ks = c.kinds {
            kinds = ks.compactMap { k in
                let n = k.name.trimmingCharacters(in: .whitespaces)
                guard !n.isEmpty, !n.contains(" "), !n.contains(":") else { return nil }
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
        if let vs = c.views {
            let parsed = vs.compactMap { ViewMode(rawValue: $0.lowercased()) }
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
        Settings.writeIfMissing(Settings.memoURL, Settings.defaultMemo)
        load()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private static func writeIfMissing(_ url: URL, _ content: String) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }

    private func stamp() -> (Date, Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: Settings.url.path) else { return nil }
        return ((a[.modificationDate] as? Date) ?? .distantPast, (a[.size] as? Int) ?? 0)
    }

    private func tick() {
        let s = stamp()
        if s?.0 != lastStamp?.0 || s?.1 != lastStamp?.1 { load() }
    }

    private func load() {
        lastStamp = stamp()
        var next = Resolved()
        if let data = try? Data(contentsOf: Settings.url) {
            do {
                next = Resolved(try JSONDecoder().decode(ConfigFile.self, from: data))
                error = nil
            } catch {
                self.error = "config.json 解析失败，继续用上一版配置：\(Settings.describe(error))"
                return
            }
        } else {
            error = nil
        }
        Kinds.names = next.kinds
        Marks.marks = next.marks.map(\.mark)
        if next != r {
            r = next
            onChange?()
        }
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
    - 新增前先找已有事项（包括待排和前几天），是同一件事就更新那条。
    - 找已有事项时也对照说明行里的「曾用名：」，我可能在窗口里改过标题。你自己改标题时，也在说明行追加一行「曾用名：旧标题」。

    ## 状态

    - AI 开始做某件事时标 `[>]`。
    - 需要我决定、审阅、登录、给数据时标 `[!]`，并在说明行第一句写清要我做什么。我处理完、你接着做时改回 `[>]`。
    - `[~]` 是我自己在做的事。
    - 做完标 `[x]`，不做了标 `[-]`，不删事项。有结论就在说明行追加一句。

    ## 类别

    还没定。在 config.json 的 `kinds` 里加了类别后，在这里写每个类别的含义。写法是放在标题最前，如 `fix: 修登录`。没定义的类别不要写。

    ## 标记

    标记是另一层分类，和状态无关：`🔥` 紧急，`🚩` 重点。写在类别后面、标题开头。标记由我定，没让你加就不要加，也不要改。任务进展只用状态表达，不要用 emoji。

    ## 标签

    只用下面列出的标签，不要自己新建：

    - `#工作`
    - `#个人`

    ## 文件格式

    一周一个文件，本周是 `~/human-brain-memo/$(date +%G-W%V).md`。

    ```markdown
    ## 待排
    - [ ] 还没排到哪天的事 #工作 ^k3p

    ## 周三 12-23
    - [>] 🚩 AI 正在做的事 #工作 @claude ↩12-22 ^d4m
        说明行缩进 4 个空格，可以多行。
    - [!] 等我拍板的事 #工作 @codex ^e7q
        要你做：选方案 A 还是 B。
    ```

    - 节标题是 `## 待排` 或 `## 周X MM-DD`，今天的节没有就加。
    - 状态：`[ ]` 未开始，`[~]` 进行中，`[>]` AI 工作中，`[!]` 等待人介入，`[x]` 已完成，`[-]` 放弃。
    - 一个事项一行短语。`@claude` / `@codex` 等标明哪个 AI 加的。`#` 后紧跟数字不算标签。
    - `^id` 和 `↩MM-DD` 由 App 维护：新行不用写 ID，已有的不要改。
    - 未完成的事项 App 每天自动挪到今天，不要手动挪。
    - 改之前先重读文件，只改相关的行。以前的周文件一般不要改；没让你改的话，也不要改本文件。

    """
}
