import AppKit
import SwiftUI
import Combine
import ServiceManagement
import MemoCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    // settings 必须先于 store 初始化：解析周文件要先知道有哪些类别。
    let settings = Settings()
    let store = Store()
    var window: NSWindow!
    var statusItem: NSStatusItem!
    var bag = Set<AnyCancellable>()
    var clickMonitor: Any?
    var keyMonitor: Any?
    let hotKey = HotKey()
    var hotKeySpec: String?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Human Brain Memo"
        window.titlebarAppearsTransparent = true
        // 固定浅色便签纸，不跟随系统深色模式
        window.appearance = NSAppearance(named: .aqua)
        NSApp.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.backgroundColor = settings.nsPaper
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(store).environmentObject(settings))
        settings.onChange = { [weak self] in
            guard let self else { return }
            self.store.reload()
            self.window.backgroundColor = self.settings.nsPaper
            self.updateBadge(doc: self.store.currentDoc, today: self.store.today)
            self.applyHotKey()
        }
        if !window.setFrameUsingName("MemoMain") { window.center() }
        window.setFrameAutosaveName("MemoMain")
        window.delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "Human Brain Memo")
            b.imagePosition = .imageOnly
            b.target = self
            b.action = #selector(statusClicked)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // 点窗口里输入框以外的地方时结束编辑。SwiftUI 在 macOS 上不会自己让输入框失去焦点，
        // 这里在点击分发前清掉焦点，输入框的 onChange(focus) 会把内容保存下来。
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window === self.window,
                  let content = self.window.contentView,
                  self.window.firstResponder is NSTextView else { return event }
            // hitTest 要的是父视图坐标系里的点。NSHostingView 是翻转坐标系，用它自己的坐标会上下颠倒。
            let p = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
            var v = content.hitTest(p)
            while let cur = v {
                if cur is NSTextView || cur is NSTextField { return event }
                v = cur.superview
            }
            self.window.makeFirstResponder(nil)
            return event
        }

        // ⌘, 打开 config.json。App 没有主菜单，快捷键在这里截下。
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "," else { return event }
            self.openConfig()
            return nil
        }

        store.$pinned.sink { [weak self] p in self?.applyPin(p) }.store(in: &bag)
        store.$currentDoc.combineLatest(store.$today).sink { [weak self] doc, today in
            self?.updateBadge(doc: doc, today: today)
        }.store(in: &bag)

        NSApp.mainMenu = AppDelegate.makeMainMenu()
        applyHotKey()

        showWindow()
    }

    /// App 不在程序坞显示菜单，但输入框的 ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z 要靠主菜单里的编辑菜单才生效。
    /// 菜单本身看不见，快捷键照常工作。
    static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: tr("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: tr("编辑", "Edit"))
        edit.addItem(withTitle: tr("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: tr("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: tr("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    private func applyPin(_ p: Bool) {
        window.level = p ? .floating : .normal
        window.collectionBehavior = p ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
    }

    /// 菜单栏显示今天未完成的数量。
    /// 菜单栏只显示图标，数量放在悬停提示里。
    private func updateBadge(doc: WeekDoc, today: Date) {
        guard doc.weekId == Week.id(for: today) else { return }
        let open = doc.sections.first { $0.kind == .day(today) }?.items.filter { $0.status.isOpen }.count ?? 0
        let waiting = doc.sections.flatMap(\.items).filter { $0.status == .waiting }.count
        statusItem.button?.toolTip = waiting > 0
            ? tr("今天未完成 \(open) 条，\(waiting) 条等你介入", "\(open) open today, \(waiting) need you")
            : tr("今天未完成 \(open) 条", "\(open) open today")
    }

    /// config 里的 hotkey 变了才重新注册。
    private func applyHotKey() {
        let spec = settings.r.hotkey
        guard spec != hotKeySpec else { return }
        hotKeySpec = spec
        if let err = hotKey.set(spec, action: { [weak self] in self?.toggleWindow() }) {
            store.lastError = err
        }
    }

    func toggleWindow() {
        if window.isVisible && window.isKeyWindow && NSApp.isActive { window.orderOut(nil) } else { showWindow() }
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let m = NSMenu()
            m.addItem(withTitle: tr("打开数据目录", "Open data folder"), action: #selector(openFolder), keyEquivalent: "").target = self
            m.addItem(withTitle: tr("编辑 config.json", "Edit config.json"), action: #selector(openConfig), keyEquivalent: ",").target = self
            m.addItem(withTitle: tr("编辑 memo.md", "Edit memo.md"), action: #selector(openMemo), keyEquivalent: "").target = self
            let login = m.addItem(withTitle: tr("开机启动", "Launch at login"), action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            m.addItem(.separator())
            m.addItem(withTitle: tr("退出", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = m
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        toggleWindow()
    }

    @objc func openFolder() { NSWorkspace.shared.open(Store.dir) }
    @objc func openConfig() { NSWorkspace.shared.open(Settings.url) }
    @objc func openMemo() { NSWorkspace.shared.open(Settings.memoURL) }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            store.lastError = tr("开机启动设置失败：", "Couldn't change launch at login: ") + error.localizedDescription
        }
    }
}

// `--rollover`：不开窗口，只把过去没做完的事项顺延到今天。由 launchd 每天 00:05 调用，
// App 没开着也会顺延。和正在运行的 App 同时跑也安全：顺延写前会核对文件没被改过，重复跑不会重复搬。
if CommandLine.arguments.contains("--rollover") {
    _ = Settings()  // 先读 config，解析周文件要知道类别和语言
    let store = Store()  // init 里已经做了迁移旧文件、顺延和补 ID
    if let err = store.lastError ?? store.fileError {
        FileHandle.standardError.write(Data((err + "\n").utf8))
        exit(1)
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
