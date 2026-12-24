import SwiftUI
import AppKit
import MemoCore

enum Palette {
    static let chip = Color.primary.opacity(0.07)
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @AppStorage("mode") private var modeRaw = ViewMode.today.rawValue
    @AppStorage("tagFilter") private var tagFilter = ""
    @AppStorage("markFilter") private var markFilter = ""

    private var mode: ViewMode {
        let views = settings.r.views
        if let m = ViewMode(rawValue: modeRaw), views.contains(m) { return m }
        return views.first ?? .today
    }

    /// 筛选栏关掉时不再按标签筛选，避免看不见的筛选藏掉事项。
    private var activeTag: String { settings.r.show.filterBar ? tagFilter : "" }
    /// 配置里已经没有的标记不再生效。
    private var activeMark: String {
        guard settings.r.show.filterBar, settings.r.marks.contains(where: { $0.mark == markFilter }) else { return "" }
        return markFilter
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.5)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    switch mode {
                    case .today: todayView
                    case .week: weekView
                    case .project: projectView
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            if let err = store.lastError ?? store.fileError ?? settings.error {
                Text(err).font(.caption).foregroundStyle(.red).padding(6)
                    .onTapGesture { store.lastError = nil }
            }
        }
        .background(settings.paper)
        .frame(minWidth: 300, minHeight: 300)
    }

    // MARK: 顶栏

    private var toolbar: some View {
        HStack(spacing: 6) {
            if settings.r.views.count > 1 {
                Picker("", selection: Binding(get: { mode }, set: { modeRaw = $0.rawValue })) {
                    ForEach(settings.r.views, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if settings.r.show.filterBar { filterControls }

            Spacer(minLength: 4)

            if mode != .today {
                Button { store.show(week: Week.shift(store.viewWeek, by: -1)) } label: { Image(systemName: "chevron.left") }
                Text(String(store.viewWeek.split(separator: "-").last ?? ""))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(store.isCurrentWeek ? .primary : .secondary)
                    .onTapGesture { store.show(week: store.currentWeek) }
                    .help(tr("点击回到本周", "Back to this week"))
                Button { store.show(week: Week.shift(store.viewWeek, by: 1)) } label: { Image(systemName: "chevron.right") }
            }
            if store.canUndo {
                Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }.help(tr("撤销上一步", "Undo"))
            }
            Button { store.pinned.toggle() } label: {
                Image(systemName: store.pinned ? "pin.fill" : "pin")
            }
            .help(store.pinned ? tr("取消置顶", "Unpin") : tr("置顶", "Keep on top"))
            Button { NSWorkspace.shared.open(Store.dir) } label: { Image(systemName: "folder") }
                .help(tr("打开数据目录", "Open data folder"))
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .onChange(of: mode) { _, m in
            if m == .today && !store.isCurrentWeek { store.show(week: store.currentWeek) }
        }
    }

    // MARK: 筛选

    /// 标签收进一个下拉菜单，标记个数少，直接平铺。
    @ViewBuilder private var filterControls: some View {
        if !allTags.isEmpty || !tagFilter.isEmpty {
            Menu {
                Button { tagFilter = "" } label: { Label(tr("全部", "All"), systemImage: activeTag.isEmpty ? "checkmark" : "") }
                Divider()
                ForEach(allTags, id: \.self) { t in
                    Button { tagFilter = t } label: { Label("#\(t)", systemImage: activeTag == t ? "checkmark" : "") }
                }
            } label: {
                Text(activeTag.isEmpty ? tr("全部标签", "All tags") : "#\(activeTag)")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.leading, 6)
        }
        ForEach(presentMarks, id: \.self) { m in
            FilterChip(label: m, selected: activeMark == m) { markFilter = activeMark == m ? "" : m }
        }
    }

    /// 本周大多数事项都带的标签（超过一半）在行里不显示，每行重复一遍没有信息量。筛选里仍然有。
    private var commonTags: Set<String> {
        let items = store.doc.sections.flatMap(\.items)
        guard items.count >= 4 else { return [] }
        var count: [String: Int] = [:]
        for it in items { for t in Set(it.tags) { count[t, default: 0] += 1 } }
        return Set(count.filter { $0.value * 2 > items.count }.keys)
    }

    private var hidden: Set<String> { commonTags.union(activeTag.isEmpty ? [] : [activeTag]) }

    /// 本周出现过的标签，按出现次数排。
    private var allTags: [String] {
        var count: [String: Int] = [:]
        var order: [String] = []
        for s in store.doc.sections {
            for it in s.items {
                for t in it.tags {
                    if count[t] == nil { order.append(t) }
                    count[t, default: 0] += 1
                }
            }
        }
        return order.enumerated().sorted { a, b in
            let (ca, cb) = (count[a.element]!, count[b.element]!)
            return ca != cb ? ca > cb : a.offset < b.offset
        }.map(\.element)
    }

    /// 本周出现过的标记，按 config 里的顺序。
    private var presentMarks: [String] {
        // 正在筛选的标记即使本周没人用，也要留着，不然列表是空的却找不到地方取消筛选
        let used = Set(store.doc.sections.flatMap { $0.items.compactMap(\.mark) })
        return settings.r.marks.map(\.mark).filter { used.contains($0) || $0 == activeMark }
    }

    private func visible(_ items: [Item]) -> [Item] {
        items.filter { it in
            (activeTag.isEmpty || it.tags.contains(activeTag)) && (activeMark.isEmpty || it.mark == activeMark)
        }
    }

    // MARK: 视图

    @ViewBuilder private var todayView: some View {
        let todayKind = SectionKind.day(store.today)
        SectionView(kind: todayKind, title: Week.header(for: store.today),
                    items: visible(section(todayKind)?.items ?? []), filterTag: activeTag, filterMark: activeMark, hideTags: hidden)
        SectionView(kind: .backlog, title: Week.backlogHeader, items: visible(section(.backlog)?.items ?? []),
                    filterTag: activeTag, filterMark: activeMark, hideTags: hidden, showTrash: true)
    }

    @ViewBuilder private var weekView: some View {
        // 筛选时不显示没有匹配事项的日子（今天除外）
        let days = weekDays.filter { d in
            activeTag.isEmpty || d == store.today || !visible(section(.day(d))?.items ?? []).isEmpty
        }
        let others = activeTag.isEmpty ? store.doc.sections.filter { if case .other = $0.kind { return true }; return false } : []
        // 回收站放在最后一节的「添加」那一行
        SectionView(kind: .backlog, title: Week.backlogHeader, items: visible(section(.backlog)?.items ?? []),
                    filterTag: activeTag, filterMark: activeMark, hideTags: hidden, showTrash: days.isEmpty && others.isEmpty)
        ForEach(days, id: \.self) { d in
            let kind = SectionKind.day(d)
            let isToday = d == store.today
            let items = visible(section(kind)?.items ?? [])
            SectionView(kind: kind, title: Week.header(for: d), subtitle: isToday ? tr("今天", "Today") : nil,
                        items: items,
                        startCollapsed: d < store.today && items.allSatisfy { !$0.status.isOpen },
                        filterTag: activeTag, filterMark: activeMark, hideTags: hidden,
                        showTrash: others.isEmpty && d == days.last)
        }
        ForEach(others, id: \.header) { s in
            SectionView(kind: s.kind, title: s.header, items: s.items, extra: s.extra, showTrash: s.header == others.last?.header)
        }
    }

    @ViewBuilder private var projectView: some View {
        let groups = projectGroups
        if groups.isEmpty {
            Text(tr("本周还没有事项", "Nothing this week yet")).foregroundStyle(.secondary).padding()
        }
        ForEach(groups, id: \.0) { name, rows in
            ProjectGroupView(name: name, rows: rows, filterTag: activeTag, hideTags: hidden)
        }
        HStack {
            Spacer()
            TrashButton()
        }
        .padding(.horizontal, 8)
    }

    // MARK: 数据

    private func section(_ kind: SectionKind) -> MemoCore.Section? {
        store.doc.sections.first { $0.kind == kind }
    }

    /// 已有内容的天 + 工作日（weekends 打开时是整周）+ 今天。
    private var weekDays: [Date] {
        let monday = store.doc.monday
        var days = Set(store.doc.sections.compactMap(\.date))
        for i in 0..<(settings.r.show.weekends ? 7 : 5) { days.insert(Week.day(i, from: monday)) }
        if store.isCurrentWeek { days.insert(store.today) }
        return days.sorted()
    }

    private var projectGroups: [(String, [(Item, String)])] {
        var groups: [String: [(Item, String)]] = [:]
        for s in store.doc.sections {
            let label: String
            switch s.kind {
            case .backlog: label = Week.backlogHeader
            case .day(let d): label = Week.dayNames[Week.dayIndex(d)]
            case .other(let h): label = h
            }
            // 按第一个标签分组；筛选了某个标签时，按它之外的第一个标签分组。
            for it in visible(s.items) {
                let key = it.tags.first { $0 != activeTag } ?? "未归类"
                groups[key, default: []].append((it, label))
            }
        }
        return groups.sorted { a, b in
            if (a.key == "未归类") != (b.key == "未归类") { return b.key == "未归类" }
            return a.key < b.key
        }.map { ($0.key, $0.value) }
    }
}

// MARK: - 节

struct SectionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    let kind: SectionKind
    let title: String
    var subtitle: String? = nil
    let items: [Item]
    var highlight = false
    var extra: [String] = []
    var filterTag = ""
    var filterMark = ""
    var hideTags: Set<String> = []
    var showTrash = false
    @State private var collapsed: Bool

    init(kind: SectionKind, title: String, subtitle: String? = nil, items: [Item], highlight: Bool = false,
         startCollapsed: Bool = false, extra: [String] = [], filterTag: String = "", filterMark: String = "", hideTags: Set<String> = [], showTrash: Bool = false) {
        self.hideTags = hideTags
        self.showTrash = showTrash
        self.filterMark = filterMark
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.items = items
        self.highlight = highlight
        self.extra = extra
        self.filterTag = filterTag
        _collapsed = State(initialValue: startCollapsed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .foregroundStyle(.tertiary)
                Text(title).font(settings.font(13, .semibold))
                if let subtitle {
                    Text(subtitle).font(settings.font(10, .medium)).foregroundStyle(.secondary)
                }
                Spacer()
                if settings.r.show.progress && !items.isEmpty {
                    let done = items.filter { $0.status == .done }.count
                    Text("\(done)/\(items.filter { $0.status != .dropped }.count)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { collapsed.toggle() }

            if !collapsed {
                ForEach(KindGroup.groups(items, kinds: settings.kindNames, headers: settings.r.show.kindHeaders), id: \.title) { g in
                    if g.showHeader { KindHeader(title: g.title, kind: g.kind) }
                    ForEach(g.items) { it in
                        // 只能在同一组、同一标记里拖，否则松手后会被分组和标记排序弹回去
                        ItemRow(item: it, hideTags: hideTags.union([filterTag]),
                                peers: g.items.filter { $0.markIndex == it.markIndex }.map(\.id))
                    }
                }
                ForEach(Array(extra.enumerated()), id: \.offset) { _, l in
                    Text(l).font(settings.font(12)).foregroundStyle(.secondary).padding(.leading, 22)
                }
                HStack(spacing: 6) {
                    AddRow(kind: kind, tag: filterTag, mark: filterMark)
                    Spacer(minLength: 0)
                    if showTrash { TrashButton() }
                }
            } else if showTrash {
                HStack {
                    Spacer()
                    TrashButton()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

struct ProjectGroupView: View {
    @EnvironmentObject var settings: Settings
    let name: String
    let rows: [(Item, String)]
    var filterTag = ""
    var hideTags: Set<String> = []
    @State private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .foregroundStyle(.tertiary)
                Text(name == "未归类" ? tr("未归类", "Untagged") : "#\(name)").font(settings.font(13, .semibold))
                Spacer()
                if settings.r.show.progress {
                    Text("\(rows.filter { $0.0.status == .done }.count)/\(rows.filter { $0.0.status != .dropped }.count)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { collapsed.toggle() }
            if !collapsed {
                ForEach(rows.enumerated().sorted { a, b in
                    let (ka, kb) = (settings.kindRank(a.element.0.kind), settings.kindRank(b.element.0.kind))
                    if ka != kb { return ka < kb }
                    let (pa, pb) = (a.element.0.markIndex ?? Int.max, b.element.0.markIndex ?? Int.max)
                    return pa != pb ? pa < pb : a.offset < b.offset
                }.map(\.element), id: \.0.id) { item, day in
                    ItemRow(item: item, dayLabel: day, hideTags: hideTags.union([name, filterTag]))
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}

// MARK: - 行

/// 状态图标：空圆 = 未开始，蓝色半圆 = 进行中，绿色勾 = 已完成，斜线圆 = 放弃。
/// 等你介入也是进行中，图标一样，只在标题后多一个 🙋。
struct StatusIcon: View {
    let status: Status

    static let doing = Color.blue
    /// 🙋 的光环和行左侧竖线
    static let human = Color.orange

    var body: some View {
        switch status {
        case .todo: Image(systemName: "circle").foregroundStyle(.secondary)
        case .doing, .waiting: Image(systemName: "circle.lefthalf.filled").foregroundStyle(StatusIcon.doing)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .dropped: Image(systemName: "circle.slash").foregroundStyle(.tertiary)
        }
    }
}

/// 行尾的附属信息（标签、日期、顺延天数）。一律灰色小字、不加底，
/// 彩色只留给状态图标和「等你」。
struct Chip: View {
    @EnvironmentObject var settings: Settings
    let text: String
    var color: Color? = nil
    var body: some View {
        Text(text)
            .font(settings.font(11))
            .foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.tertiary))
            .fixedSize()
    }
}

/// 「等你」：一个举手 emoji，背后一圈向外扩散、渐隐的橙色光环。
/// 悬停时向右展开一个叉号，点叉号放下手（状态回到进行中）。
/// 系统开了「减少动态效果」或 config 关掉 waitingPulse 时光环不动。
struct WaitingChip: View {
    @EnvironmentObject var settings: Settings
    var animate: Bool
    var onDismiss: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            Text("🙋").font(settings.font(12))
            if hovering {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8 * settings.r.fontSize / 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(StatusIcon.human))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(tr("处理完了，放下手", "Handled, lower the hand"))
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(Capsule().fill(StatusIcon.human.opacity(0.18)))
        .background {
            if animate && !hovering { PulseRing() }
        }
        .fixedSize()
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// 一圈向外扩散、渐隐的橙色光环，一直循环。用 PhaseAnimator 驱动，视图移除后再出现也会重新开始。
struct PulseRing: View {
    var body: some View {
        Capsule()
            .stroke(StatusIcon.human, lineWidth: 2)
            .phaseAnimator([false, true]) { ring, out in
                ring.scaleEffect(out ? 1.5 : 1).opacity(out ? 0 : 0.8)
            } animation: { out in
                out ? .easeOut(duration: 1.6) : nil
            }
    }
}

struct ItemRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    let item: Item
    var dayLabel: String? = nil
    var hideTags: Set<String> = []
    /// 可以互相拖拽排序的事项。nil 表示不支持拖拽（按项目视图）。
    var peers: [String]? = nil

    @State private var editing = false
    /// 拖到这行上方时插入线的位置
    @State private var dropEdge: VerticalEdge?
    @State private var draft = ""
    @State private var expanded = false
    @State private var noteDraft = ""
    /// 开始编辑时的标题和说明。只有用户真改了才保存，编辑期间 AI 的改动不会被这份旧稿盖掉。
    @State private var titleBase = ""
    @State private var noteBase: [String] = []
    @State private var hovering = false
    @FocusState private var titleFocus: Bool
    @FocusState private var noteFocus: Bool

    private var faded: Bool { item.status == .done || item.status == .dropped }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Button {
                    // Option+点击直接放弃（已放弃的再点恢复为未开始）
                    if NSEvent.modifierFlags.contains(.option) {
                        store.setStatus(item.id, item.status == .dropped ? .todo : .dropped)
                    } else {
                        store.setStatus(item.id, item.status.next)
                    }
                } label: {
                    StatusIcon(status: item.status).font(settings.font(14))
                }
                .buttonStyle(.plain)
                .help(tr("\(item.status.label)。点击切换，⌥ 点击放弃", "\(item.status.label). Click to change, ⌥-click to drop"))

                if editing {
                    TextField("", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(settings.font(13))
                        .lineLimit(1...4)
                        .focused($titleFocus)
                        .onSubmit(commitTitle)
                        .onExitCommand { editing = false }
                        .onChange(of: titleFocus) { _, f in if !f { commitTitle() } }
                } else {
                    titleLine
                }
                Spacer(minLength: 0)
                // 有说明、悬停或展开时才显示，平时不占视线
                notesToggle.opacity(hovering || expanded || !item.visibleNotes.isEmpty ? 1 : 0)
            }
            // 点标题文字是编辑（见 titleLine）；点行里其他地方是展开/收起说明。
            .contentShape(Rectangle())
            .onTapGesture { if !editing { toggleExpand() } }
            .modifier(DragSource(enabled: peers != nil && !editing, id: item.id))

            if expanded {
                TextField(tr("详细说明（⌥↩ 换行，↩ 保存）", "Notes (⌥↩ new line, ↩ save)"), text: $noteDraft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(settings.font(12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1...20)
                    .focused($noteFocus)
                    .onSubmit(commitNotes)
                    .onChange(of: noteFocus) { _, f in if !f { commitNotes() } }
                    .padding(.leading, 22)
            }
        }
        .padding(.vertical, 1)
        .background(alignment: .leading) {
            // 等你的行左侧一条橙色竖线，滚动时也一眼能看到。
            if item.status == .waiting {
                RoundedRectangle(cornerRadius: 1.5).fill(StatusIcon.human).frame(width: 3)
                    .padding(.leading, -8)
                    .padding(.vertical, -1)
            }
        }
        .overlay(alignment: dropEdge == .top ? .top : .bottom) {
            if dropEdge != nil {
                Rectangle().fill(Color.accentColor).frame(height: 2).padding(.leading, 22)
                    .offset(y: dropEdge == .top ? -2 : 2)
            }
        }
        .onDrop(of: [.plainText], delegate: RowDrop(store: store, target: item.id, peers: peers ?? [], edge: $dropEdge))
        .onHover { hovering = $0 }
        .contextMenu { menu }
        .onChange(of: item.notes) { _, _ in if !noteFocus { loadNotes() } }
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(item.plainText.isEmpty ? item.text : item.plainText)
                .font(settings.font(13))
                .strikethrough(item.status == .dropped)
                .foregroundStyle(faded ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                // 悬停显示文字光标，提示点一下就能改。用 set 而不是 push/pop，避免视图消失时光标栈失衡。
                .onHover { inside in (inside ? NSCursor.iBeam : NSCursor.arrow).set() }
                .onTapGesture { startEdit() }
            if item.status == .waiting {
                WaitingChip(animate: settings.r.show.waitingPulse && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                            onDismiss: { store.setStatus(item.id, .doing) })
                    .help(tr("等你介入，展开看「要你做」", "Needs you. Expand to see what for"))
            }
            if dayLabel != nil, let k = item.kind { Chip(text: k) }
            if let dayLabel { Chip(text: dayLabel) }
            if settings.r.show.tags {
                ForEach(item.tags.filter { !hideTags.contains($0) }, id: \.self) { Chip(text: "#\($0)") }
            }
            if settings.r.show.agents {
                ForEach(item.agents, id: \.self) { Chip(text: "@\($0)") }
            }
            if settings.r.show.carryOver, let c = item.carriedFrom, item.status.isOpen,
               let d = Week.pastDate(mmdd: c, reference: store.today) {
                let n = Week.daysBetween(d, store.today)
                // 拖了 3 天才提醒，5 天以上变红
                if n >= 3 {
                    Chip(text: tr("↩\(n)天", "↩\(n)d"), color: n >= 5 ? .red : nil)
                        .help(tr("从 \(Week.header(for: d)) 顺延过来", "Carried over from \(Week.header(for: d))"))
                }
            }
        }
    }

    private var notesToggle: some View {
        Button { toggleExpand() } label: {
            Image(systemName: expanded ? "chevron.up" : "text.alignleft")
                .font(.system(size: 9))
                .foregroundStyle(item.visibleNotes.isEmpty && !expanded ? HierarchicalShapeStyle.quaternary : .tertiary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(expanded ? tr("收起说明", "Hide notes") : (item.visibleNotes.isEmpty ? tr("添加说明", "Add notes") : tr("展开说明", "Show notes")))
    }

    @ViewBuilder private var menu: some View {
        statusButton(.todo)
        statusButton(.doing)
        statusButton(.waiting, title: tr("🙋 等我介入", "🙋 Needs me"))
        statusButton(.done)
        statusButton(.dropped)
        if !settings.kindNames.isEmpty {
            Menu(tr("类别", "Kind")) {
                ForEach(settings.kindNames, id: \.self) { k in
                    Button { store.setKind(item.id, k) } label: {
                        Label(k, systemImage: item.kind == k ? "checkmark" : "")
                    }
                }
                Button(tr("无", "None")) { store.setKind(item.id, nil) }
            }
        }
        if !settings.r.marks.isEmpty {
            Menu(tr("标记", "Mark")) {
                ForEach(settings.r.marks, id: \.mark) { p in
                    Button { store.setMark(item.id, p.mark) } label: {
                        Label(p.label.isEmpty ? p.mark : "\(p.mark) \(p.label)",
                              systemImage: item.mark == p.mark ? "checkmark" : "")
                    }
                }
                Button(tr("无", "None")) { store.setMark(item.id, nil) }
            }
        }
        Divider()
        Button(tr("编辑标题", "Edit title"), action: startEdit)
        Button(expanded ? tr("收起说明", "Hide notes") : tr("展开说明", "Show notes"), action: toggleExpand)
        Divider()
        Button(tr("移到今天", "Move to today")) { store.move(item.id, to: .day(store.today)) }
        Button(tr("移到待排", "Move to backlog")) { store.move(item.id, to: .backlog) }
        Divider()
        Button(tr("复制 ID ^\(item.id)", "Copy ID ^\(item.id)")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.id, forType: .string)
        }
        Button(tr("删除", "Delete"), role: .destructive) { store.delete(item.id) }
    }

    private func statusButton(_ s: Status, title: String? = nil) -> some View {
        Button { store.setStatus(item.id, s) } label: {
            Label(title ?? s.label, systemImage: s == item.status ? "checkmark" : "")
        }
    }

    private func startEdit() {
        draft = item.kind.map { "\($0): \(item.text)" } ?? item.text
        titleBase = draft
        editing = true
        DispatchQueue.main.async { titleFocus = true }
    }

    private func commitTitle() {
        guard editing else { return }
        editing = false
        if draft != titleBase { store.setText(item.id, draft) }
    }

    private func toggleExpand() {
        if !expanded { loadNotes() }
        else { commitNotes() }
        expanded.toggle()
    }

    private func loadNotes() {
        noteBase = item.visibleNotes
        noteDraft = noteBase.joined(separator: "\n")
    }

    /// 失焦和收起都会调用，没改过就什么都不做，所以重复调用也只写一次。
    private func commitNotes() {
        let base = noteBase.joined(separator: "\n")
        guard noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) != base.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        store.setNotes(item.id, noteDraft, base: noteBase)
        noteBase = noteDraft.components(separatedBy: "\n")
    }
}

/// 只在允许时挂上 onDrag，编辑标题时不抢文字选择的拖动。
struct DragSource: ViewModifier {
    @EnvironmentObject var store: Store
    let enabled: Bool
    let id: String
    func body(content: Content) -> some View {
        if enabled {
            content.onDrag {
                store.dragging = id
                return NSItemProvider(object: id as NSString)
            }
        } else {
            content
        }
    }
}

/// 把拖着的事项放到这一行。从上往下拖放在它后面，从下往上拖放在它前面。
struct RowDrop: DropDelegate {
    let store: Store
    let target: String
    let peers: [String]
    @Binding var edge: VerticalEdge?

    private var source: String? {
        guard let d = store.dragging, d != target, peers.contains(d), peers.contains(target) else { return nil }
        return d
    }

    func validateDrop(info: DropInfo) -> Bool { source != nil }

    func dropEntered(info: DropInfo) {
        guard let s = source, let a = peers.firstIndex(of: s), let b = peers.firstIndex(of: target) else { return }
        edge = a < b ? .bottom : .top
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: source == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) { edge = nil }

    func performDrop(info: DropInfo) -> Bool {
        edge = nil
        guard let s = source else { return false }
        store.dragging = nil
        store.reorder(s, onto: target)
        return true
    }
}

struct AddRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    let kind: SectionKind
    var tag = ""
    var mark = ""
    @State private var adding = false
    @State private var text = ""
    @FocusState private var focus: Bool

    private var placeholder: String {
        let kinds = settings.kindNames.map { "\($0):" }.joined(separator: " / ")
        return kinds.isEmpty
            ? tr("新事项，可写 #标签，↩ 添加", "New item, #tags OK, ↩ to add")
            : tr("\(kinds) 开头，可写 #标签，↩ 添加", "Start with \(kinds), #tags OK, ↩ to add")
    }

    var body: some View {
        if adding {
            HStack(spacing: 7) {
                Image(systemName: "circle").font(settings.font(14)).foregroundStyle(.quaternary)
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(settings.font(13))
                    .focused($focus)
                    .onSubmit {
                        store.add(tagged(text), to: kind)
                        text = ""
                        DispatchQueue.main.async { focus = true }
                    }
                    .onExitCommand { adding = false; text = "" }
                    .onChange(of: focus) { _, f in
                        if !f {
                            if !text.trimmingCharacters(in: .whitespaces).isEmpty { store.add(tagged(text), to: kind) }
                            text = ""
                            adding = false
                        }
                    }
            }
            .onAppear { DispatchQueue.main.async { focus = true } }
        } else {
            Button { adding = true } label: {
                Label(tr("添加", "Add"), systemImage: "plus").font(settings.font(11.5)).foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .padding(.leading, 1)
        }
    }

    /// 正在按标签或标记筛选时，新事项自动带上它们，不然一加就被筛掉了。
    private func tagged(_ t: String) -> String {
        var it = Item(text: t)
        if !mark.isEmpty, it.mark != mark { it.text = it.textWithMark(mark) }
        if !tag.isEmpty, !it.tags.contains(tag) { it.text = it.text.trimmingCharacters(in: .whitespaces) + " #\(tag)" }
        return it.kind.map { "\($0): \(it.text)" } ?? it.text
    }
}

struct FilterChip: View {
    @EnvironmentObject var settings: Settings
    let label: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(settings.font(11))
                .foregroundStyle(selected ? Color.white : settings.tagColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(selected ? settings.tagColor : Palette.chip))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 类别分组

struct KindGroup {
    let title: String
    let kind: String?
    let items: [Item]
    let showHeader: Bool

    /// 按 config 里 kinds 的顺序分组，没写类别的放最后。
    static func groups(_ items: [Item], kinds: [String], headers: Bool) -> [KindGroup] {
        var out: [KindGroup] = []
        for k in kinds {
            let g = byMark(items.filter { $0.kind == k })
            if !g.isEmpty { out.append(KindGroup(title: k, kind: k, items: g, showHeader: headers)) }
        }
        let rest = byMark(items.filter { $0.kind == nil || !kinds.contains($0.kind!) })
        if !rest.isEmpty {
            out.append(KindGroup(title: tr("未分类", "Other"), kind: nil, items: rest, showHeader: headers && !out.isEmpty))
        }
        return out
    }

    /// 带标记的按 config 里的顺序排在前面，其余保持文件里的顺序。
    static func byMark(_ items: [Item]) -> [Item] {
        items.enumerated().sorted { a, b in
            let (pa, pb) = (a.element.markIndex ?? Int.max, b.element.markIndex ?? Int.max)
            return pa != pb ? pa < pb : a.offset < b.offset
        }.map(\.element)
    }
}

struct KindHeader: View {
    @EnvironmentObject var settings: Settings
    let title: String
    let kind: String?
    var body: some View {
        Text(title)
            .font(settings.font(10.5, .medium))
            .foregroundStyle(.tertiary)
            .padding(.top, 3)
            .padding(.leading, 2)
    }
}

// MARK: - 回收站

/// 不显眼的垃圾桶图标，点开是删除过的事项列表，可以逐条恢复。
struct TrashButton: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "trash")
                .font(settings.font(11))
                .foregroundStyle(.quaternary)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(store.trash.isEmpty ? tr("回收站是空的", "Trash is empty")
                                  : tr("回收站：\(store.trash.count) 条", "Trash: \(store.trash.count)"))
        .popover(isPresented: $open, arrowEdge: .top) {
            TrashList().environmentObject(store).environmentObject(settings)
        }
    }
}

struct TrashList: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: Settings
    @State private var confirmEmpty = false

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("回收站", "Trash")).font(settings.font(13, .semibold))
            if store.trash.isEmpty {
                Text(tr("没有删除过的事项", "Nothing deleted"))
                    .font(settings.font(12)).foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.trash) { row($0) }
                    }
                }
                .frame(maxHeight: 360)
                Divider()
                HStack {
                    Text(tr("最多保留 \(Store.trashLimit) 条", "Keeps up to \(Store.trashLimit)"))
                        .font(settings.font(10.5)).foregroundStyle(.tertiary)
                    Spacer()
                    Button(tr("清空", "Empty"), role: .destructive) { confirmEmpty = true }
                        .buttonStyle(.borderless)
                        .font(settings.font(11.5))
                }
            }
        }
        .padding(12)
        .frame(width: 320)
        .confirmationDialog(tr("清空回收站？清空后无法恢复。", "Empty the trash? This can't be undone."), isPresented: $confirmEmpty) {
            Button(tr("清空", "Empty"), role: .destructive) { store.emptyTrash() }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        }
    }

    @ViewBuilder private func row(_ e: Store.TrashEntry) -> some View {
        let it = e.item
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            StatusIcon(status: it?.status ?? .todo).font(settings.font(12))
            VStack(alignment: .leading, spacing: 2) {
                Text(it.map { $0.plainText.isEmpty ? $0.text : $0.plainText } ?? e.lines.first ?? "")
                    .font(settings.font(12.5))
                    .lineLimit(2)
                Text("\(e.week == store.currentWeek ? "" : e.week + " · ")\(e.header) · \(TrashList.time.string(from: e.deletedAt))")
                    .font(settings.font(10.5))
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 4)
            Button(tr("恢复", "Restore")) { store.restore(e) }
                .buttonStyle(.borderless)
                .font(settings.font(11.5))
        }
    }
}
