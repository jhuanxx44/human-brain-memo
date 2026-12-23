import Foundation

public enum Status: Character, CaseIterable, Sendable {
    case todo = " "
    case doing = "~"
    case done = "x"
    case dropped = "-"

    public var next: Status {
        switch self {
        case .todo: return .doing
        case .doing: return .done
        case .done, .dropped: return .todo
        }
    }

    public var isOpen: Bool { self == .todo || self == .doing }

    public var label: String {
        switch self {
        case .todo: return "未开始"
        case .doing: return "进行中"
        case .done: return "已完成"
        case .dropped: return "放弃"
        }
    }

    static func from(_ c: Character) -> Status? {
        switch c {
        case " ": return .todo
        case "~", "/": return .doing
        case "x", "X": return .done
        case "-": return .dropped
        default: return nil
        }
    }
}

/// 事项类别，写在标题前：`- [ ] fix: ...`。可用的类别由 config.json 定义。
public enum Kinds {
    /// 解析时认哪些前缀，顺序即显示顺序。只在主线程修改。
    nonisolated(unsafe) public static var names: [String] = ["insight", "feature", "fix"]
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
    /// 节内无法识别的行，原样保留。
    public var extra: [String]

    public init(kind: SectionKind, header: String, items: [Item] = [], extra: [String] = []) {
        self.kind = kind
        self.header = header
        self.items = items
        self.extra = extra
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
        case .backlog: header = "待排"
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
        var taken = Set<String>()
        var changed = false
        for s in sections.indices {
            for i in sections[s].items.indices {
                let id = sections[s].items[i].id
                if id.isEmpty || taken.contains(id) {
                    sections[s].items[i].id = WeekDoc.newId(avoiding: &taken)
                    changed = true
                } else {
                    taken.insert(id)
                }
            }
        }
        return changed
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
