import Foundation
import MemoCore

/// 周文件在 ~/human-brain-memo/weeks/*.md，顶层只放 memo.md 和 config.json。每次修改都先从磁盘重读、改完立刻写回，这样不会覆盖 AI 刚写进去的内容。
final class Store: ObservableObject {
    static let dir: URL = {
        if let p = ProcessInfo.processInfo.environment["MEMO_DIR"] { return URL(fileURLWithPath: p) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("human-brain-memo")
    }()
    static var weeksDir: URL { dir.appendingPathComponent("weeks") }
    static let weekFileRe = #"^\d{4}-W\d{2}\.md$"#

    @Published private(set) var doc: WeekDoc
    @Published private(set) var today: Date = Week.startOfDay(Date())
    @Published var viewWeek: String
    @Published var pinned: Bool = UserDefaults.standard.bool(forKey: "pinned") {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    @Published private(set) var canUndo = false
    @Published var lastError: String?
    /// 当前显示的周文件读不了时的提示。文件修好后自动消失。
    @Published private(set) var fileError: String?
    /// 本周文档，给菜单栏计数用。浏览别的周时也保持更新。
    @Published private(set) var currentDoc: WeekDoc

    /// 每次写入记下改前和改后的内容，撤销前核对文件还是「改后」的样子。
    private struct Written { let url: URL; let old: String?; let new: String }
    private var undoStack: [[Written]] = []
    private var lastStamp: (Date, Int)?
    private var currentStamp: (Date, Int)?
    private var reported = Set<String>()
    private var timer: Timer?

    var currentWeek: String { Week.id(for: today) }
    var isCurrentWeek: Bool { viewWeek == currentWeek }

    init() {
        let w = Week.id(for: Date())
        viewWeek = w
        doc = WeekDoc(weekId: w)
        currentDoc = WeekDoc(weekId: w)
        try? FileManager.default.createDirectory(at: Store.weeksDir, withIntermediateDirectories: true)
        migrateLegacy()
        rollover()
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func url(_ week: String) -> URL { Store.weeksDir.appendingPathComponent("\(week).md") }

    // MARK: 读

    private enum Raw: Equatable { case missing, text(String), unreadable }

    /// 文件存在但读不出 UTF-8 文本时返回 unreadable。这种文件一律不写，不然会被当成空文件覆盖掉。
    private func readRaw(_ u: URL) -> Raw {
        guard FileManager.default.fileExists(atPath: u.path) else { return .missing }
        guard let data = try? Data(contentsOf: u), let s = String(data: data, encoding: .utf8) else { return .unreadable }
        return .text(s)
    }

    private func text(_ r: Raw) -> String? {
        if case .text(let s) = r { return s }
        return nil
    }

    /// nil 表示文件读不了。
    private func readDoc(_ week: String) -> (doc: WeekDoc, raw: Raw)? {
        let r = readRaw(url(week))
        if r == .unreadable { return nil }
        return (WeekDoc.parse(text(r) ?? "", weekId: week), r)
    }

    private func unreadableMessage(_ week: String) -> String {
        tr("weeks/\(week).md 不是能读的 UTF-8 文本，App 不会改动它。修好后自动恢复",
           "weeks/\(week).md isn't readable UTF-8 text, so the app won't touch it. It recovers once the file is fixed")
    }

    private var changedMessage: String {
        tr("这一条刚被改动或删除了（可能是 AI），这次修改没有保存",
           "This item was just changed or removed (maybe by an AI). Your change wasn't saved")
    }

    private func stamp(_ week: String) -> (Date, Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url(week).path) else { return nil }
        return ((a[.modificationDate] as? Date) ?? .distantPast, (a[.size] as? Int) ?? 0)
    }

    func reload() {
        lastStamp = stamp(viewWeek)
        guard let (d0, raw) = readDoc(viewWeek) else {
            fileError = unreadableMessage(viewWeek)
            doc = WeekDoc(weekId: viewWeek)
            return
        }
        fileError = nil
        var d = d0
        // AI 加的行可能没有 ID，补上并写回，后续点击才能定位。写之前确认文件没变。
        if raw != .missing, d.assignMissingIds(), readRaw(url(viewWeek)) == raw {
            write([(viewWeek, d)], undoable: false)
            lastStamp = stamp(viewWeek)
        }
        if d != doc { doc = d }
        if isCurrentWeek { setCurrent(d) }
    }

    private func setCurrent(_ d: WeekDoc) {
        currentStamp = stamp(currentWeek)
        if d != currentDoc { currentDoc = d }
    }

    private func tick() {
        migrateLegacy()
        let now = Week.startOfDay(Date())
        if now != today {
            let wasCurrent = isCurrentWeek
            today = now
            if wasCurrent { viewWeek = currentWeek }
            rollover()
            reload()
            return
        }
        let s = stamp(viewWeek)
        if s?.0 != lastStamp?.0 || s?.1 != lastStamp?.1 { reload() }
        // 浏览别的周时，本周文件变了也要更新菜单栏计数
        if !isCurrentWeek {
            let c = stamp(currentWeek)
            if c?.0 != currentStamp?.0 || c?.1 != currentStamp?.1, let (d, _) = readDoc(currentWeek) { setCurrent(d) }
        }
    }

    func show(week: String) {
        viewWeek = week
        reload()
    }

    /// 旧版把周文件放在顶层。发现顶层的周文件就收进 weeks/：
    /// - weeks/ 里没有同名文件：直接挪进去。
    /// - 内容相同：删掉顶层的重复件。
    /// - 内容不同：并进 weeks/ 里的文件（规则见 WeekDoc.absorb），原件挪到 weeks/.merged/ 备份。
    /// 每秒都查一次，因为还按旧规则工作的 AI 会话可能仍往顶层写。
    private func migrateLegacy() {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: Store.dir.path)) ?? [])
            .filter { $0.range(of: Store.weekFileRe, options: .regularExpression) != nil }
        for n in names {
            let week = String(n.dropLast(3))
            let src = Store.dir.appendingPathComponent(n)
            let dst = url(week)
            let (a, b) = (readRaw(src), readRaw(dst))
            if b == .missing {
                try? fm.moveItem(at: src, to: dst)
                continue
            }
            guard let sa = text(a), let sb = text(b) else {
                report("unreadable:\(n)",
                       tr("顶层的 \(n) 或 weeks/ 里的同名文件读不了，没有合并，请手动处理",
                          "\(n) at the top level or its copy in weeks/ can't be read. Not merged, please resolve it by hand"))
                continue
            }
            if sa == sb {
                try? fm.removeItem(at: src)
                continue
            }
            var merged = WeekDoc.parse(sb, weekId: week)
            merged.absorb(WeekDoc.parse(sa, weekId: week))
            merged.assignMissingIds()
            // 先写合并结果，成功后再挪走原件；写失败时原件还在，下一秒再试。
            guard write([(week, merged)], undoable: false) else { continue }
            let backup = Store.weeksDir.appendingPathComponent(".merged")
            try? fm.createDirectory(at: backup, withIntermediateDirectories: true)
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd-HHmmss"
            try? fm.moveItem(at: src, to: backup.appendingPathComponent("\(week)-\(f.string(from: Date())).md"))
            lastError = tr("顶层有一份旧位置的 \(n)，已并进 weeks/，原件备份在 weeks/.merged/",
                           "Found \(n) at the old top-level location. Merged it into weeks/; the original is in weeks/.merged/")
            if week == viewWeek { reload() }
        }
    }

    /// 同一件事只提示一次，否则每秒重设的提示点了也关不掉。
    private func report(_ key: String, _ message: String) {
        guard reported.insert(key).inserted else { return }
        lastError = message
    }

    // MARK: 写

    /// 按顺序写一批文件。任何一个写失败就停下，并把这批里已经写了的改回去，
    /// 保证一批改动要么全生效要么全不生效（顺延、跨周移动都靠这个不丢事项）。
    @discardableResult
    private func write(_ docs: [(String, WeekDoc)], undoable: Bool = true) -> Bool {
        var done: [Written] = []
        func rollback() {
            for w in done.reversed() {
                if let old = w.old { try? old.write(to: w.url, atomically: true, encoding: .utf8) }
                else { try? FileManager.default.removeItem(at: w.url) }
            }
        }
        for (week, d) in docs {
            let u = url(week)
            let r = readRaw(u)
            if r == .unreadable {
                rollback()
                lastError = unreadableMessage(week)
                return false
            }
            let new = d.serialize()
            if text(r) == new { continue }
            do {
                try new.write(to: u, atomically: true, encoding: .utf8)
                done.append(Written(url: u, old: text(r), new: new))
            } catch {
                rollback()
                lastError = tr("写入失败，这次修改没有保存：", "Couldn't write the file, nothing was saved: ") + error.localizedDescription
                return false
            }
        }
        if undoable && !done.isEmpty {
            undoStack.append(done)
            if undoStack.count > 50 { undoStack.removeFirst() }
            canUndo = true
        }
        return true
    }

    /// 重读磁盘 → 修改 → 写回 → 刷新。
    /// - id：要改的事项。它已经被删掉或改了 ID 时不写，并提示。
    /// - 写之前再确认一次文件没被别人改过，改过就按新内容重做，避免覆盖 AI 刚写的内容。
    func mutate(_ week: String? = nil, id: String? = nil, _ f: (inout WeekDoc) -> Void) {
        let w = week ?? viewWeek
        defer { reload() }
        for _ in 0..<3 {
            guard let (d0, raw) = readDoc(w) else {
                lastError = unreadableMessage(w)
                return
            }
            if let id, d0.item(id) == nil {
                lastError = changedMessage
                return
            }
            var d = d0
            f(&d)
            d.assignMissingIds()
            guard readRaw(url(w)) == raw else { continue }
            write([(w, d)])
            return
        }
        lastError = tr("文件一直在被改写，这次修改没有保存，请再试一次", "The file kept changing, so your change wasn't saved. Please try again")
    }

    /// 只在文件还是 App 上次写的样子时撤销。之后有人（通常是 AI）改过，就不撤销，
    /// 不然会把新内容一起抹掉。顺延和补 ID 也会改文件，同样会让更早的撤销失效。
    func undo() {
        guard let batch = undoStack.popLast() else { return }
        defer {
            canUndo = !undoStack.isEmpty
            reload()
        }
        guard batch.allSatisfy({ readRaw($0.url) == .text($0.new) }) else {
            undoStack.removeAll()
            lastError = tr("文件在那之后被改过（可能是 AI），撤销会覆盖新内容，已取消",
                           "The file changed since then (maybe an AI), so undo would overwrite it. Undo cancelled")
            return
        }
        for w in batch.reversed() {
            if let old = w.old { try? old.write(to: w.url, atomically: true, encoding: .utf8) }
            else { try? FileManager.default.removeItem(at: w.url) }
        }
    }

    func rollover() {
        let cw = currentWeek
        guard let (cur0, curRaw) = readDoc(cw) else {
            report("unreadable:\(cw)", unreadableMessage(cw))
            return
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Store.weeksDir.path)) ?? []
        var prevWeeks: [String] = []
        var prev: [WeekDoc] = []
        var prevRaw: [Raw] = []
        for f in files.sorted() where f.range(of: Store.weekFileRe, options: .regularExpression) != nil {
            let w = String(f.dropLast(3))
            guard w < cw else { continue }
            // 读不了的旧周文件跳过，不从里面挪事项
            guard let (d, r) = readDoc(w) else {
                report("unreadable:\(w)", unreadableMessage(w))
                continue
            }
            prevWeeks.append(w)
            prev.append(d)
            prevRaw.append(r)
        }
        var cur = cur0
        let changed = Rollover.run(current: &cur, previous: &prev, today: today)
        cur.assignMissingIds()
        // 读完之后有文件被改过就放弃这次顺延，下次启动或过零点再做
        guard readRaw(url(cw)) == curRaw, changed.allSatisfy({ readRaw(url(prevWeeks[$0])) == prevRaw[$0] }) else { return }
        write([(cw, cur)] + changed.sorted().map { (prevWeeks[$0], prev[$0]) }, undoable: false)
    }

    // MARK: 操作

    func setStatus(_ id: String, _ s: Status) { mutate(id: id) { $0.update(id) { $0.status = s } } }

    func setText(_ id: String, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let line = t.replacingOccurrences(of: "\n", with: " ")
        mutate(id: id) { $0.update(id) { $0.rename(to: line) } }
    }

    /// base 是开始编辑时的说明。编辑期间 AI 加了新的说明行，保存时会把这些行接在后面，不会删掉。
    func setNotes(_ id: String, _ notes: String, base: [String]) {
        let lines = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : notes.components(separatedBy: "\n")
        mutate(id: id) { $0.update(id) { it in
            let added = it.visibleNotes.filter { !base.contains($0) && !lines.contains($0) }
            it.setVisibleNotes(lines + added)
        } }
    }

    func add(_ text: String, to kind: SectionKind) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { $0.insert(Item(text: t), into: kind) }
    }

    func setMark(_ id: String, _ mark: String?) {
        mutate(id: id) { $0.update(id) { $0.text = $0.textWithMark(mark) } }
    }

    func setKind(_ id: String, _ k: String?) { mutate(id: id) { $0.update(id) { $0.kind = k } } }

    func delete(_ id: String) { mutate(id: id) { $0.remove(id) } }

    func move(_ id: String, to kind: SectionKind) {
        let target: String
        if case .day(let d) = kind { target = Week.id(for: d) } else { target = kind == .backlog && !isCurrentWeek ? currentWeek : viewWeek }
        if target == viewWeek {
            mutate(id: id) { d in
                guard let it = d.remove(id) else { return }
                d.insert(it, into: kind)
            }
        } else {
            // 跨周：用刚重读的那一条（含 AI 刚加的说明），先写目标再删源，算一次撤销。
            // 任一步写失败都会整批改回去，事项不会丢。
            defer { reload() }
            guard var (src, _) = readDoc(viewWeek), var (dst, _) = readDoc(target) else {
                lastError = unreadableMessage(readDoc(viewWeek) == nil ? viewWeek : target)
                return
            }
            guard let item = src.remove(id) else {
                lastError = tr("这一条刚被改动或删除了（可能是 AI），这次修改没有保存",
                               "This item was just changed or removed (maybe by an AI). Your change wasn't saved")
                return
            }
            dst.insert(item, into: kind)
            dst.assignMissingIds()
            write([(target, dst), (viewWeek, src)])
        }
    }
}
