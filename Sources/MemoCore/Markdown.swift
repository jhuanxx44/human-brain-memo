import Foundation

public enum Week {
    public static var cal: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = .current
        return c
    }

    static let zhDays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    static let enDays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    static let enFullDays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    public static var dayNames: [String] { Lang.current == .en ? enDays : zhDays }
    public static var backlogHeader: String { tr("待排", "Backlog") }

    public static func id(for date: Date) -> String {
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear!, c.weekOfYear!)
    }

    public static func monday(for date: Date) -> Date {
        cal.dateInterval(of: .weekOfYear, for: date)!.start
    }

    public static func monday(ofId id: String) -> Date? {
        let parts = id.split(separator: "-")
        guard parts.count == 2, let y = Int(parts[0]), parts[1].hasPrefix("W"),
              let w = Int(parts[1].dropFirst()) else { return nil }
        var dc = DateComponents()
        dc.yearForWeekOfYear = y
        dc.weekOfYear = w
        dc.weekday = 2
        return cal.date(from: dc)
    }

    public static func shift(_ id: String, by weeks: Int) -> String {
        guard let m = monday(ofId: id), let d = cal.date(byAdding: .day, value: 7 * weeks, to: m) else { return id }
        return self.id(for: d)
    }

    /// 0 = 周一 … 6 = 周日
    public static func dayIndex(_ date: Date) -> Int {
        (cal.component(.weekday, from: date) + 5) % 7
    }

    public static func startOfDay(_ date: Date) -> Date { cal.startOfDay(for: date) }

    public static func day(_ offset: Int, from monday: Date) -> Date {
        cal.date(byAdding: .day, value: offset, to: monday)!
    }

    public static func mmdd(_ date: Date) -> String {
        let c = cal.dateComponents([.month, .day], from: date)
        return String(format: "%02d-%02d", c.month!, c.day!)
    }

    public static func header(for date: Date) -> String {
        "\(dayNames[dayIndex(date)]) \(mmdd(date))"
    }

    /// "MM-DD" 解析成不晚于 reference 的最近一天。
    public static func pastDate(mmdd: String, reference: Date) -> Date? {
        let p = mmdd.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        let year = cal.component(.year, from: reference)
        // 往前找最多 4 年，02-29 要落在闰年。Foundation 会把不存在的日期顺到下个月，所以要核对。
        for y in stride(from: year, through: year - 4, by: -1) {
            guard let d = cal.date(from: DateComponents(year: y, month: p[0], day: p[1])), d <= reference else { continue }
            let c = cal.dateComponents([.month, .day], from: d)
            if c.month == p[0] && c.day == p[1] { return d }
        }
        return nil
    }

    public static func daysBetween(_ a: Date, _ b: Date) -> Int {
        cal.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }
}

// MARK: - 解析

private let itemRe = try! NSRegularExpression(pattern: #"^[-*+]\s*\[([ ~xX/\->!])\]\s?(.*)$"#)
// ^id 和 ↩MM-DD 只认行尾、且前面要有空白，标题里的 2^10、「回滚 ↩12-01 的改动」不会被误识别。
private let idRe = try! NSRegularExpression(pattern: #"(?:^|\s+)\^([A-Za-z0-9_-]+)\s*$"#)
private let carryRe = try! NSRegularExpression(pattern: #"(?:^|\s+)↩\s?(\d{1,2}-\d{1,2})\s*$"#)
private let mmddRe = try! NSRegularExpression(pattern: #"(\d{1,2})-(\d{1,2})"#)

private func firstMatch(_ re: NSRegularExpression, _ s: String) -> [String]? {
    let ns = s as NSString
    guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
    return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
}

private func removing(_ re: NSRegularExpression, from s: String) -> String {
    re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
}

extension Item {
    static func parse(line: String) -> Item? {
        guard let m = firstMatch(itemRe, line), let st = Status.from(Character(m[1])) else { return nil }
        var text = m[2]
        var id = ""
        if let im = firstMatch(idRe, text) {
            id = im[1].lowercased()
            text = removing(idRe, from: text)
        }
        var carried: String?
        if let cm = firstMatch(carryRe, text) {
            let p = cm[1].split(separator: "-").compactMap { Int($0) }
            if p.count == 2 { carried = String(format: "%02d-%02d", p[0], p[1]) }
            text = removing(carryRe, from: text)
        }
        return Item(id: id, status: st, text: text, carriedFrom: carried)
    }

    var line: String {
        var s = "- [\(status.rawValue)] "
        if let kind { s += "\(kind): " }
        s += text
        if let c = carriedFrom { s += " ↩\(c)" }
        if !id.isEmpty { s += " ^\(id)" }
        return s
    }
}

extension WeekDoc {
    /// 判断节类型，并给出要保留的节标题。
    /// - 标题里有 MM-DD 时以日期为准：落在本周就是那一天，不在本周就当作普通节（不顺延）。
    /// - 没有日期时才看星期名，英文要整词匹配，`Monthly goals` 不会被当成周一。
    /// - 原标题里的备注（`周三 12-23 会议日`）保留。
    static func classify(header: String, monday: Date) -> (SectionKind, String) {
        let h = header.trimmingCharacters(in: .whitespaces)
        let lower = h.lowercased()
        if h.hasPrefix("待排") || startsWord(lower, "backlog") { return (.backlog, h) }

        let named = dayName(h)
        if let m = firstMatch(mmddRe, h), let mo = Int(m[1]), let d = Int(m[2]) {
            for i in 0..<7 {
                let date = Week.day(i, from: monday)
                let c = Week.cal.dateComponents([.month, .day], from: date)
                guard c.month == mo && c.day == d else { continue }
                // 星期名和日期对不上时按日期重写标题
                return (.day(date), named?.0 == i ? h : Week.header(for: date))
            }
            return (.other(h), h)
        }
        if let (i, rest) = named {
            let date = Week.day(i, from: monday)
            return (.day(date), rest.isEmpty ? Week.header(for: date) : "\(Week.header(for: date)) \(rest)")
        }
        return (.other(h), h)
    }

    /// 标题开头的星期名：(0=周一…6=周日, 之后的文字)。
    private static func dayName(_ h: String) -> (Int, String)? {
        let lower = h.lowercased()
        func rest(_ n: Int) -> String { String(h.dropFirst(n)).trimmingCharacters(in: .whitespaces) }
        for (i, n) in Week.zhDays.enumerated() where h.hasPrefix(n) { return (i, rest(n.count)) }
        if h.hasPrefix("周天") { return (6, rest(2)) }
        for (i, n) in Week.enFullDays.enumerated() where startsWord(lower, n) { return (i, rest(n.count)) }
        for (i, n) in Week.enDays.enumerated() where startsWord(lower, n.lowercased()) { return (i, rest(n.count)) }
        return nil
    }

    private static func startsWord(_ s: String, _ w: String) -> Bool {
        guard s.hasPrefix(w) else { return false }
        guard let next = s.dropFirst(w.count).first else { return true }
        return !next.isLetter
    }

    /// 解析周文件。不认识的内容原样保留在原位置：节开头的放进 lead，事项后面的放进该事项的 after。
    /// 代码块里的行不会被当成事项或节标题。
    public static func parse(_ text: String, weekId: String) -> WeekDoc {
        var doc = WeekDoc(weekId: weekId)
        doc.crlf = text.contains("\r\n")
        var cur: Section?
        var inItem = false
        var pendingBlanks = 0
        var fence: String?
        var noteBase = 0

        func flush() {
            guard let sec = cur else { return }
            if let i = doc.sectionIndex(sec.kind) {
                // 同一天写了两个节：合并到前一个
                if !sec.lead.isEmpty {
                    if doc.sections[i].items.isEmpty { doc.sections[i].lead += sec.lead }
                    else { doc.sections[i].items[doc.sections[i].items.count - 1].after += sec.lead }
                }
                doc.sections[i].items += sec.items
            } else {
                doc.sections.append(sec)
            }
            cur = nil
        }

        func raw(_ line: String) {
            let blanks = Array(repeating: "", count: pendingBlanks)
            pendingBlanks = 0
            inItem = false
            if cur == nil {
                doc.preamble += (doc.preamble.isEmpty ? [] : blanks) + [line]
            } else if cur!.items.isEmpty {
                cur!.lead += blanks + [line]
            } else {
                cur!.items[cur!.items.count - 1].after += blanks + [line]
            }
        }

        func note(_ line: String) {
            let n = cur!.items.count - 1
            if cur!.items[n].notes.isEmpty { noteBase = indentWidth(line) }
            cur!.items[n].notes += Array(repeating: "", count: pendingBlanks)
            pendingBlanks = 0
            cur!.items[n].notes.append(dedent(line, noteBase))
        }

        func fenceMarker(_ trimmed: String) -> String? {
            trimmed.hasPrefix("```") ? "```" : trimmed.hasPrefix("~~~") ? "~~~" : nil
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indented = line.hasPrefix(" ") || line.hasPrefix("\t")

            if let f = fence {
                if trimmed.isEmpty { pendingBlanks += 1; continue }
                if indented && inItem { note(line) } else { raw(line) }
                if trimmed.hasPrefix(f) { fence = nil }
                continue
            }
            if doc.title == nil && cur == nil && doc.preamble.isEmpty && line.hasPrefix("# ") {
                doc.title = line
                continue
            }
            if line.hasPrefix("## ") {
                flush()
                let (kind, header) = classify(header: String(line.dropFirst(3)), monday: doc.monday)
                cur = Section(kind: kind, header: header)
                inItem = false
                pendingBlanks = 0
                continue
            }
            if !indented, let item = Item.parse(line: line) {
                if cur == nil { cur = Section(kind: .backlog, header: Week.backlogHeader) }
                cur!.items.append(item)
                inItem = true
                pendingBlanks = 0
                continue
            }
            if trimmed.isEmpty { pendingBlanks += 1; continue }
            if indented && inItem { note(line) } else { raw(line) }
            fence = fenceMarker(trimmed)
        }
        flush()
        doc.sortSections()
        return doc
    }

    public func serialize() -> String {
        var out = [title ?? "# \(weekId)", ""]
        let pre = trimBlank(preamble)
        if !pre.isEmpty { out += pre + [""] }
        for sec in sections {
            out.append("## \(sec.header)")
            out += sec.lead
            for item in sec.items { out += item.markdown }
            out.append("")
        }
        while out.last == "" { out.removeLast() }
        let eol = crlf ? "\r\n" : "\n"
        return out.joined(separator: eol) + eol
    }
}

extension Item {
    /// 这一条在文件里的样子：事项行、缩进 4 格的说明、紧跟的原始行。
    public var markdown: [String] {
        [line] + trimBlank(notes).map { $0.isEmpty ? "" : "    " + $0 } + after
    }

    /// markdown 的逆操作。
    public static func fromMarkdown(_ lines: [String]) -> Item? {
        WeekDoc.parse((["## _"] + lines).joined(separator: "\n"), weekId: "2000-W01").sections.first?.items.first
    }
}

/// 行首空白的宽度，制表符算 4。
private func indentWidth(_ line: String) -> Int {
    var w = 0
    for c in line {
        if c == " " { w += 1 } else if c == "\t" { w += 4 } else { break }
    }
    return w
}

/// 去掉最多 base 列的行首空白。同一事项的说明行按第一行的缩进统一去掉，嵌套层级不变。
private func dedent(_ line: String, _ base: Int) -> String {
    var s = Substring(line)
    var w = 0
    while w < base, let c = s.first {
        if c == " " { w += 1 } else if c == "\t" { w += 4 } else { break }
        s = s.dropFirst()
    }
    return String(s)
}

private func trimBlank(_ lines: [String]) -> [String] {
    var l = lines[...]
    while l.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { l = l.dropFirst() }
    while l.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { l = l.dropLast() }
    return Array(l)
}

// MARK: - 顺延

public enum Rollover {
    /// 把今天之前未完成的事项挪到今天。
    /// - current: 今天所在周的文档
    /// - previous: 更早的周文档；它们的待排并入本周待排，日程里未完成的挪到今天
    /// - 返回 previous 中哪些下标被改动了
    @discardableResult
    public static func run(current: inout WeekDoc, previous: inout [WeekDoc], today: Date) -> Set<Int> {
        let today = Week.startOfDay(today)
        current.ensureSection(.day(today))
        var changedPrev = Set<Int>()

        func take(from doc: inout WeekDoc, onlyBefore: Bool) -> (days: [Item], backlog: [Item]) {
            var days: [Item] = []
            var backlog: [Item] = []
            for s in doc.sections.indices {
                let kind = doc.sections[s].kind
                switch kind {
                case .day(let d) where d < today:
                    let moving = doc.sections[s].items.filter { $0.status.isOpen }
                    doc.sections[s].items.removeAll { $0.status.isOpen }
                    days += moving.map { var it = $0; if it.carriedFrom == nil { it.carriedFrom = Week.mmdd(d) }; return it }
                case .backlog where !onlyBefore:
                    backlog += doc.sections[s].items.filter { $0.status.isOpen }
                    doc.sections[s].items.removeAll { $0.status.isOpen }
                default:
                    break
                }
            }
            return (days, backlog)
        }

        var movedDays: [Item] = []
        var movedBacklog: [Item] = []
        for i in previous.indices {
            let (d, b) = take(from: &previous[i], onlyBefore: false)
            if !d.isEmpty || !b.isEmpty { changedPrev.insert(i) }
            movedDays += d
            movedBacklog += b
        }
        movedDays += take(from: &current, onlyBefore: true).days

        for it in movedBacklog { current.insert(it, into: .backlog) }
        for it in movedDays { current.insert(it, into: .day(today)) }
        return changedPrev
    }
}
