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

    private var undoStack: [[(URL, String?)]] = []
    private var lastStamp: (Date, Int)?
    private var timer: Timer?

    var currentWeek: String { Week.id(for: today) }
    var isCurrentWeek: Bool { viewWeek == currentWeek }

    init() {
        let w = Week.id(for: Date())
        viewWeek = w
        doc = WeekDoc(weekId: w)
        try? FileManager.default.createDirectory(at: Store.weeksDir, withIntermediateDirectories: true)
        migrateLegacy()
        rollover()
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func url(_ week: String) -> URL { Store.weeksDir.appendingPathComponent("\(week).md") }

    /// 旧版把周文件放在顶层。发现顶层的周文件就挪进 weeks/：目标不存在直接挪，
    /// 内容相同就删掉顶层的重复件，内容不同不自动合并，提示用户处理。
    /// 每秒都查一次，因为还没读到新规则的 AI 会话可能仍往顶层写。
    private func migrateLegacy() {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: Store.dir.path)) ?? [])
            .filter { $0.range(of: Store.weekFileRe, options: .regularExpression) != nil }
        var conflicts: [String] = []
        for n in names {
            let src = Store.dir.appendingPathComponent(n)
            let dst = Store.weeksDir.appendingPathComponent(n)
            if !fm.fileExists(atPath: dst.path) {
                try? fm.moveItem(at: src, to: dst)
            } else if let a = try? Data(contentsOf: src), let b = try? Data(contentsOf: dst), a == b {
                try? fm.removeItem(at: src)
            } else {
                conflicts.append(n)
            }
        }
        if !conflicts.isEmpty {
            lastError = tr("顶层的 \(conflicts.joined(separator: "、")) 和 weeks/ 里的同名文件内容不同，没有自动合并，请手动处理",
                           "\(conflicts.joined(separator: ", ")) at the top level differs from the copy in weeks/. Not merged automatically, please resolve it by hand")
        }
    }

    // MARK: 读

    private func readDoc(_ week: String) -> (WeekDoc, String?) {
        let raw = try? String(contentsOf: url(week), encoding: .utf8)
        return (WeekDoc.parse(raw ?? "", weekId: week), raw)
    }

    private func stamp() -> (Date, Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url(viewWeek).path) else { return nil }
        return ((a[.modificationDate] as? Date) ?? .distantPast, (a[.size] as? Int) ?? 0)
    }

    func reload() {
        lastStamp = stamp()
        var (d, raw) = readDoc(viewWeek)
        // AI 加的行可能没有 ID，补上并写回，后续点击才能定位。
        if raw != nil, d.assignMissingIds() {
            write([(viewWeek, d)], undoable: false)
            lastStamp = stamp()
        }
        if d != doc { doc = d }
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
        let s = stamp()
        if s?.0 != lastStamp?.0 || s?.1 != lastStamp?.1 { reload() }
    }

    func show(week: String) {
        viewWeek = week
        reload()
    }

    // MARK: 写

    private func write(_ docs: [(String, WeekDoc)], undoable: Bool = true) {
        var batch: [(URL, String?)] = []
        for (week, d) in docs {
            let u = url(week)
            let old = try? String(contentsOf: u, encoding: .utf8)
            let new = d.serialize()
            if old == new { continue }
            do {
                try new.write(to: u, atomically: true, encoding: .utf8)
                batch.append((u, old))
            } catch {
                lastError = tr("写入失败：", "Couldn't write file: ") + error.localizedDescription
            }
        }
        if undoable && !batch.isEmpty {
            undoStack.append(batch)
            if undoStack.count > 50 { undoStack.removeFirst() }
            canUndo = true
        }
    }

    /// 重读磁盘 → 修改 → 写回 → 刷新。
    func mutate(_ week: String? = nil, _ f: (inout WeekDoc) -> Void) {
        let w = week ?? viewWeek
        var (d, _) = readDoc(w)
        f(&d)
        d.assignMissingIds()
        write([(w, d)])
        reload()
    }

    func undo() {
        guard let batch = undoStack.popLast() else { return }
        for (u, old) in batch.reversed() {
            if let old { try? old.write(to: u, atomically: true, encoding: .utf8) }
            else { try? FileManager.default.removeItem(at: u) }
        }
        canUndo = !undoStack.isEmpty
        reload()
    }

    func rollover() {
        let cw = currentWeek
        var (cur, _) = readDoc(cw)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Store.weeksDir.path)) ?? []
        let prevWeeks = files
            .filter { $0.range(of: Store.weekFileRe, options: .regularExpression) != nil }
            .map { String($0.dropLast(3)) }
            .filter { $0 < cw }
            .sorted()
        var prev = prevWeeks.map { readDoc($0).0 }
        let changed = Rollover.run(current: &cur, previous: &prev, today: today)
        cur.assignMissingIds()
        // 先写本周再写旧周：中途失败只会重复，不会丢。
        write([(cw, cur)] + changed.sorted().map { (prevWeeks[$0], prev[$0]) }, undoable: false)
    }

    // MARK: 操作

    func setStatus(_ id: String, _ s: Status) { mutate { $0.update(id) { $0.status = s } } }

    func setText(_ id: String, _ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let line = t.replacingOccurrences(of: "\n", with: " ")
        mutate { $0.update(id) { $0.rename(to: line) } }
    }

    func setNotes(_ id: String, _ notes: String) {
        let lines = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : notes.components(separatedBy: "\n")
        mutate { $0.update(id) { $0.setVisibleNotes(lines) } }
    }

    func add(_ text: String, to kind: SectionKind) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { $0.insert(Item(text: t), into: kind) }
    }

    func setMark(_ id: String, _ mark: String?) {
        mutate { $0.update(id) { $0.text = $0.textWithMark(mark) } }
    }

    func setKind(_ id: String, _ k: String?) { mutate { $0.update(id) { $0.kind = k } } }

    func delete(_ id: String) { mutate { $0.remove(id) } }

    func move(_ id: String, to kind: SectionKind) {
        guard let item = doc.item(id) else { return }
        let target: String
        if case .day(let d) = kind { target = Week.id(for: d) } else { target = kind == .backlog && !isCurrentWeek ? currentWeek : viewWeek }
        if target == viewWeek {
            mutate { d in
                guard let it = d.remove(id) else { return }
                d.insert(it, into: kind)
            }
        } else {
            // 跨周：先写目标再删源，算一次撤销。
            var (dst, _) = readDoc(target)
            dst.insert(item, into: kind)
            dst.assignMissingIds()
            var (src, _) = readDoc(viewWeek)
            src.remove(id)
            write([(target, dst), (viewWeek, src)])
            reload()
        }
    }
}
