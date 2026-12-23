import Foundation

public enum Week {
    public static var cal: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = .current
        return c
    }

    static let zhDays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    static let enDays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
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
        for y in [year, year - 1] {
            if let d = cal.date(from: DateComponents(year: y, month: p[0], day: p[1])), d <= reference { return d }
        }
        return nil
    }

    public static func daysBetween(_ a: Date, _ b: Date) -> Int {
        cal.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }
}

// MARK: - 解析

private let itemRe = try! NSRegularExpression(pattern: #"^[-*+]\s*\[([ ~xX/\->!])\]\s?(.*)$"#)
private let idRe = try! NSRegularExpression(pattern: #"\s*\^([A-Za-z0-9_-]+)\s*$"#)
private let carryRe = try! NSRegularExpression(pattern: #"\s*↩\s?(\d{1,2}-\d{1,2})"#)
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
    static func classify(header: String, monday: Date) -> SectionKind {
        let h = header.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("待排") || h.lowercased().hasPrefix("backlog") { return .backlog }
        for (i, name) in Week.zhDays.enumerated() where h.hasPrefix(name) {
            return .day(Week.day(i, from: monday))
        }
        for (i, name) in Week.enDays.enumerated() where h.lowercased().hasPrefix(name.lowercased()) {
            return .day(Week.day(i, from: monday))
        }
        if h.hasPrefix("周天") { return .day(Week.day(6, from: monday)) }
        if let m = firstMatch(mmddRe, h), let mo = Int(m[1]), let d = Int(m[2]) {
            for i in 0..<7 {
                let date = Week.day(i, from: monday)
                let c = Week.cal.dateComponents([.month, .day], from: date)
                if c.month == mo && c.day == d { return .day(date) }
            }
        }
        return .other(h)
    }

    public static func parse(_ text: String, weekId: String) -> WeekDoc {
        var doc = WeekDoc(weekId: weekId)
        var cur: Section?
        var sawTitle = false
        var inItem = false
        var pendingBlanks = 0

        func flush() {
            guard let sec = cur else { return }
            if let i = doc.sectionIndex(sec.kind) {
                doc.sections[i].items += sec.items
                doc.sections[i].extra += sec.extra
            } else {
                doc.sections.append(sec)
            }
            cur = nil
        }

        for raw in text.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if !sawTitle && cur == nil && line.hasPrefix("# ") {
                sawTitle = true
                continue
            }
            if line.hasPrefix("## ") {
                flush()
                let h = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                let kind = classify(header: h, monday: doc.monday)
                cur = Section(kind: kind, header: h)
                inItem = false
                pendingBlanks = 0
                continue
            }
            let indented = line.hasPrefix(" ") || line.hasPrefix("\t")
            if !indented, let item = Item.parse(line: line) {
                if cur == nil { cur = Section(kind: .backlog, header: Week.backlogHeader) }
                cur!.items.append(item)
                inItem = true
                pendingBlanks = 0
                continue
            }
            if trimmed.isEmpty {
                if inItem { pendingBlanks += 1 }
                continue
            }
            if indented && inItem {
                let n = cur!.items.count - 1
                cur!.items[n].notes += Array(repeating: "", count: pendingBlanks)
                pendingBlanks = 0
                cur!.items[n].notes.append(dedent(line))
                continue
            }
            inItem = false
            pendingBlanks = 0
            if cur != nil { cur!.extra.append(line) } else { doc.preamble.append(line) }
        }
        flush()

        for s in doc.sections.indices {
            switch doc.sections[s].kind {
            case .backlog: doc.sections[s].header = Week.backlogHeader
            case .day(let d): doc.sections[s].header = Week.header(for: d)
            case .other: break
            }
        }
        doc.sortSections()
        return doc
    }

    public func serialize() -> String {
        var out = ["# \(weekId)", ""]
        let pre = trimBlank(preamble)
        if !pre.isEmpty { out += pre + [""] }
        for sec in sections {
            out.append("## \(sec.header)")
            for item in sec.items {
                out.append(item.line)
                for n in trimBlank(item.notes) { out.append(n.isEmpty ? "" : "    " + n) }
            }
            out += trimBlank(sec.extra)
            out.append("")
        }
        while out.last == "" { out.removeLast() }
        return out.joined(separator: "\n") + "\n"
    }
}

private func dedent(_ line: String) -> String {
    if line.hasPrefix("\t") { return String(line.dropFirst()) }
    var s = Substring(line)
    var n = 0
    while n < 4, s.first == " " { s = s.dropFirst(); n += 1 }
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
