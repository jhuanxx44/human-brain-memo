import Foundation

/// 界面和写入文件时用的语言，由 config.json 的 language 决定。解析时两种语言都认。只在主线程修改。
public enum Lang: String, Sendable {
    case zh, en
    nonisolated(unsafe) public static var current: Lang = .zh
}

/// 按当前语言取文案。
public func tr(_ zh: String, _ en: String) -> String { Lang.current == .en ? en : zh }

public enum Status: Character, CaseIterable, Sendable {
    case todo = " "
    /// 进行中，不分是人还是 AI 在做。
    case doing = "~"
    /// 进行中且举手等人介入：等决定、审阅、登录、给数据。
    case waiting = "!"
    case done = "x"
    case dropped = "-"

    /// 点击状态图标时的下一个状态。
    public var next: Status {
        switch self {
        case .todo: return .doing
        case .doing, .waiting: return .done
        case .done, .dropped: return .todo
        }
    }

    public var isOpen: Bool {
        switch self {
        case .todo, .doing, .waiting: return true
        case .done, .dropped: return false
        }
    }

    public var label: String {
        switch self {
        case .todo: return tr("未开始", "Not started")
        case .doing: return tr("进行中", "In progress")
        case .waiting: return tr("进行中 · 🙋 等你介入", "In progress · 🙋 needs you")
        case .done: return tr("已完成", "Done")
        case .dropped: return tr("放弃", "Dropped")
        }
    }

    static func from(_ c: Character) -> Status? {
        switch c {
        case " ": return .todo
        // ">" 是旧版的「AI 工作中」，现在并入进行中
        case "~", "/", ">": return .doing
        case "!": return .waiting
        case "x", "X": return .done
        case "-": return .dropped
        default: return nil
        }
    }
}

/// 事项类别，写在标题前：`- [ ] fix: ...`。可用的类别由 config.json 定义。
/// 标记：另一层用户自定义的任务分类，和状态无关。写在标题开头或用空格隔开：`- [ ] fix: 🚩 标题`。
/// 由 config.json 的 marks 定义，数组顺序就是显示顺序。只在主线程修改。
public enum Marks {
    nonisolated(unsafe) public static var marks: [String] = ["🔥", "🚩"]
}

public enum Kinds {
    /// 解析时认哪些前缀，顺序即显示顺序。只在主线程修改。
    nonisolated(unsafe) public static var names: [String] = []
}

public struct Item: Identifiable, Equatable, Sendable {
    /// 短 ID。AI 新加的行可以没有，App 下次写入时补上。
    public var id: String
    public var status: Status
    /// 一行正文，含 #项目 和 @agent，不含 ^id 和 ↩ 标记。
    public var text: String
    /// 顺延前最早所在的日期，"MM-DD"。
    public var carriedFrom: String?
    public var notes: [String]
    public var kind: String?
    /// 紧跟在这一条后面、不属于说明的原始行（段落、代码块等），原样写回。
    public var after: [String] = []

    /// text 开头如果是 "fix:" 这类前缀，会解析进 kind。
    public init(id: String = "", status: Status = .todo, text: String, carriedFrom: String? = nil, notes: [String] = [], kind: String? = nil) {
        let (k, rest) = Item.splitKind(text)
        self.id = id
        self.status = status
        self.text = rest
        self.carriedFrom = carriedFrom
        self.notes = notes
        self.kind = kind ?? k
    }

    public static func splitKind(_ text: String) -> (String?, String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        for k in Kinds.names where !k.isEmpty {
            for sep in [":", "\u{FF1A}"] {
                let p = k.lowercased() + sep
                if t.lowercased().hasPrefix(p) {
                    return (k, String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return (nil, t)
    }

    /// 标记在 config 里的下标，没有标记时为 nil。一条里有多个标记时取排在最前的。
    public var markIndex: Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let words = Set(t.split(separator: " ").map(String.init))
        for (i, m) in Marks.marks.enumerated() where !m.isEmpty {
            if t.hasPrefix(m) || words.contains(m) { return i }
        }
        return nil
    }

    public var mark: String? { markIndex.map { Marks.marks[$0] } }

    /// 去掉所有标记，再把 mark（不为 nil 时）放到标题开头。
    public func textWithMark(_ mark: String?) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        var stripped = true
        while stripped {
            stripped = false
            for m in Marks.marks where !m.isEmpty && t.hasPrefix(m) {
                t = String(t.dropFirst(m.count)).trimmingCharacters(in: .whitespaces)
                stripped = true
            }
        }
        t = t.split(separator: " ").filter { !Marks.marks.contains(String($0)) }.joined(separator: " ")
        guard let mark, !mark.isEmpty else { return t }
        return t.isEmpty ? mark : "\(mark) \(t)"
    }

    /// 说明行里记录旧标题的前缀。写入时用当前语言，读取时两种都认。
    public static var formerNamePrefix: String { tr("曾用名：", "Formerly: ") }
    static let formerNamePrefixes = ["曾用名：", "Formerly: ", "Formerly:"]

    private static func stripFormerName(_ line: String) -> String? {
        let t = line.trimmingCharacters(in: .whitespaces)
        for p in formerNamePrefixes where t.hasPrefix(p) { return String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces) }
        return nil
    }

    /// 去掉标记、#标签、@AI 之后的名字，用来判断是不是改了名。
    public var coreName: String { Item(text: textWithMark(nil)).plainText }

    public static func isFormerName(_ line: String) -> Bool { stripFormerName(line) != nil }

    /// 窗口里显示和编辑的说明：不含「曾用名」行，那些只留在文件里给 AI 看。
    public var visibleNotes: [String] { notes.filter { !Item.isFormerName($0) } }

    /// 用窗口里编辑后的说明替换可见部分，保留「曾用名」行。
    public mutating func setVisibleNotes(_ lines: [String]) {
        notes = lines + notes.filter(Item.isFormerName)
    }

    public var formerNames: [String] {
        notes.compactMap(Item.stripFormerName)
    }

    /// 改标题（可以带类别前缀）。名字本身变了时，把旧名记进说明行，
    /// 这样 AI 之后按旧名找也能找到这一条。只改标签、标记、类别不算改名。
    public mutating func rename(to newText: String) {
        let old = coreName
        let (k, rest) = Item.splitKind(newText)
        text = rest
        kind = k
        guard !old.isEmpty, coreName != old, !formerNames.contains(old) else { return }
        notes.append(Item.formerNamePrefix + old)
    }

    public var tags: [String] { Item.tokens(in: text, prefix: "#") }
    public var agents: [String] { Item.tokens(in: text, prefix: "@") }

    /// 去掉 #项目 和 @agent 后的正文，用于显示。
    public var plainText: String {
        text.split(separator: " ", omittingEmptySubsequences: true)
            .filter { !(isToken($0, "#") || isToken($0, "@")) }
            .joined(separator: " ")
    }

    static func tokens(in text: String, prefix: Character) -> [String] {
        text.split(separator: " ").filter { isToken($0, prefix) }.map { String($0.dropFirst()) }
    }
}

/// #标签：# 后不能是数字（"#107" 是编号）。@名字：只由字母数字和 - _ 组成（"@scope/pkg" 不算）。
private func isToken(_ s: Substring, _ prefix: Character) -> Bool {
    guard s.count > 1, s.first == prefix, let second = s.dropFirst().first, second != prefix else { return false }
    if prefix == "#" { return !second.isNumber }
    return s.dropFirst().allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
}

public enum SectionKind: Equatable, Sendable {
    case backlog
    case day(Date)
    case other(String)
}

public struct Section: Equatable, Sendable {
    public var kind: SectionKind
    public var header: String
    public var items: [Item]
    /// 节标题和第一条事项之间无法识别的行，原样保留。
    public var lead: [String]

    public init(kind: SectionKind, header: String, items: [Item] = [], lead: [String] = []) {
        self.kind = kind
        self.header = header
        self.items = items
        self.lead = lead
    }

    /// 节内所有无法识别的非空行，给界面显示用。
    public var extra: [String] {
        (lead + items.flatMap(\.after)).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    public var date: Date? {
        if case .day(let d) = kind { return d }
        return nil
    }
}

public struct WeekDoc: Equatable, Sendable {
    public var weekId: String
    public var monday: Date
    public var preamble: [String]
    public var sections: [Section]
    /// 文件里原有的 `# 标题` 行，写回时保留。
    public var title: String?
    /// 原文件用 CRLF 换行时按 CRLF 写回。
    public var crlf = false

    public init(weekId: String) {
        self.weekId = weekId
        self.monday = Week.monday(ofId: weekId) ?? Week.monday(for: Date())
        self.preamble = []
        self.sections = []
    }

    // MARK: 查找

    public var allIds: Set<String> {
        Set(sections.flatMap { $0.items.map(\.id) }.filter { !$0.isEmpty })
    }

    public func locate(_ id: String) -> (Int, Int)? {
        for (s, sec) in sections.enumerated() {
            if let i = sec.items.firstIndex(where: { $0.id == id }) { return (s, i) }
        }
        return nil
    }

    public func item(_ id: String) -> Item? {
        locate(id).map { sections[$0.0].items[$0.1] }
    }

    public func sectionIndex(_ kind: SectionKind) -> Int? {
        sections.firstIndex { $0.kind == kind }
    }

    /// 返回该节下标，不存在则创建。
    @discardableResult
    public mutating func ensureSection(_ kind: SectionKind) -> Int {
        if let i = sectionIndex(kind) { return i }
        let header: String
        switch kind {
        case .backlog: header = Week.backlogHeader
        case .day(let d): header = Week.header(for: d)
        case .other(let h): header = h
        }
        sections.append(Section(kind: kind, header: header))
        sortSections()
        return sectionIndex(kind)!
    }

    // MARK: 修改

    public mutating func update(_ id: String, _ f: (inout Item) -> Void) {
        guard let (s, i) = locate(id) else { return }
        f(&sections[s].items[i])
    }

    @discardableResult
    public mutating func remove(_ id: String) -> Item? {
        guard let (s, i) = locate(id) else { return nil }
        return sections[s].items.remove(at: i)
    }

    /// 把 id 挪到同一节里 target 的前面或后面，只改行序。不在同一节、或两者相同时不动，返回 false。
    @discardableResult
    public mutating func reorder(_ id: String, relativeTo target: String, after: Bool) -> Bool {
        guard id != target, let (s, i) = locate(id), let (t, _) = locate(target), s == t else { return false }
        let item = sections[s].items.remove(at: i)
        let j = sections[s].items.firstIndex { $0.id == target }!
        sections[s].items.insert(item, at: after ? j + 1 : j)
        return true
    }

    public mutating func insert(_ item: Item, into kind: SectionKind) {
        var item = item
        var taken = allIds
        if item.id.isEmpty || taken.contains(item.id) { item.id = WeekDoc.newId(avoiding: &taken) }
        let s = ensureSection(kind)
        sections[s].items.append(item)
    }

    /// 给没有 ID 的事项补 ID。返回是否有改动。
    @discardableResult
    public mutating func assignMissingIds() -> Bool {
        // 先登记文件里所有已有的 ID，新 ID 才不会抢占后面某条的 ID
        var taken = allIds
        var seen = Set<String>()
        var changed = false
        for s in sections.indices {
            for i in sections[s].items.indices {
                let id = sections[s].items[i].id
                if id.isEmpty || seen.contains(id) {
                    let n = WeekDoc.newId(avoiding: &taken)
                    sections[s].items[i].id = n
                    seen.insert(n)
                    changed = true
                } else {
                    seen.insert(id)
                }
            }
        }
        return changed
    }

    /// 把另一份同周文件（比如按旧规则写在顶层的）并进来。
    /// - 这里没有的事项（按 ID，没有 ID 时按名字）加进对应的节。
    /// - 两边都有的：补上对方多出的说明行；这里还没完成时才采用对方的状态，已完成或放弃的不会被改回去。
    public mutating func absorb(_ other: WeekDoc) {
        for line in other.preamble where !preamble.contains(line) { preamble.append(line) }
        for sec in other.sections {
            if !sec.lead.isEmpty {
                let s = ensureSection(sec.kind)
                for l in sec.lead where !sections[s].lead.contains(l) { sections[s].lead.append(l) }
            }
            for it in sec.items {
                let hit = it.id.isEmpty ? nil : locate(it.id)
                if let (s, i) = hit ?? locate(name: it.coreName) {
                    var t = sections[s].items[i]
                    if t.status.isOpen { t.status = it.status }
                    for n in it.notes where !t.notes.contains(n) { t.notes.append(n) }
                    for a in it.after where !t.after.contains(a) { t.after.append(a) }
                    sections[s].items[i] = t
                } else {
                    insert(it, into: sec.kind)
                }
            }
        }
    }

    private func locate(name: String) -> (Int, Int)? {
        guard !name.isEmpty else { return nil }
        for (s, sec) in sections.enumerated() {
            if let i = sec.items.firstIndex(where: { $0.coreName == name }) { return (s, i) }
        }
        return nil
    }

    public static func newId(avoiding taken: inout Set<String>) -> String {
        let chars = Array("abcdefghijkmnpqrstuvwxyz23456789")
        while true {
            let id = String((0..<3).map { _ in chars.randomElement()! })
            if !taken.contains(id) { taken.insert(id); return id }
        }
    }

    mutating func sortSections() {
        func rank(_ s: Section) -> Int {
            switch s.kind {
            case .backlog: return 0
            case .day: return 1
            case .other: return 2
            }
        }
        let indexed = sections.enumerated().map { ($0.offset, $0.element) }
        sections = indexed.sorted { a, b in
            let (ra, rb) = (rank(a.1), rank(b.1))
            if ra != rb { return ra < rb }
            if let da = a.1.date, let db = b.1.date { return da < db }
            return a.0 < b.0
        }.map(\.1)
    }
}
