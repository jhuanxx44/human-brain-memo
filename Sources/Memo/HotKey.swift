import AppKit
import Carbon.HIToolbox
import MemoCore

/// 全局快捷键。用 Carbon 的 RegisterEventHotKey 注册，不需要辅助功能权限，也不会弹授权框。
final class HotKey {
    /// Carbon 的回调是 C 函数指针，拿不到实例，只能通过静态变量回到 App。只在主线程读写。
    nonisolated(unsafe) private static var action: (() -> Void)?
    nonisolated(unsafe) private static var handlerInstalled = false
    private var ref: EventHotKeyRef?

    /// 注册快捷键，spec 为空表示关闭。成功返回 nil，失败返回给用户看的错误信息。
    func set(_ spec: String, action: @escaping () -> Void) -> String? {
        unregister()
        let t = spec.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        guard let (key, mods) = HotKey.parse(t) else {
            return tr("config.json 里的 hotkey「\(t)」写法不对，例如 ctrl+option+m；至少要带 cmd、ctrl、option 中的一个",
                      "hotkey \"\(t)\" in config.json isn't valid. Example: ctrl+option+m, with at least one of cmd, ctrl, option")
        }
        HotKey.action = action
        HotKey.installHandler()
        let id = EventHotKeyID(signature: OSType(0x4842_4D4D), id: 1) // 'HBMM'
        let status = RegisterEventHotKey(key, mods, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr else {
            ref = nil
            return tr("快捷键 \(t) 注册失败，可能已被别的 App 占用。可以在 config.json 的 hotkey 里换一个",
                      "Couldn't register the shortcut \(t); another app may be using it. Pick another in hotkey in config.json")
        }
        return nil
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &type, nil, nil)
    }

    /// 解析 "ctrl+option+m"、"cmd+shift+space"、"⌃⌥M" 这样的写法，返回 (键码, 修饰键)。
    static func parse(_ spec: String) -> (UInt32, UInt32)? {
        var s = spec.lowercased()
        // 允许直接写符号：⌘⌃⌥⇧
        for (sym, word) in [("⌘", "cmd+"), ("⌃", "ctrl+"), ("⌥", "option+"), ("⇧", "shift+")] {
            s = s.replacingOccurrences(of: sym, with: word)
        }
        let parts = s.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let keyName = parts.last else { return nil }
        var mods: UInt32 = 0
        for p in parts.dropLast() {
            switch p {
            case "cmd", "command": mods |= UInt32(cmdKey)
            case "ctrl", "control": mods |= UInt32(controlKey)
            case "opt", "option", "alt": mods |= UInt32(optionKey)
            case "shift": mods |= UInt32(shiftKey)
            default: return nil
            }
        }
        // 只按 shift 或不按修饰键会抢走普通打字，不允许
        guard mods & UInt32(cmdKey | controlKey | optionKey) != 0, let key = keyCodes[keyName] else { return nil }
        return (UInt32(key), mods)
    }

    private static let keyCodes: [String: Int] = {
        var m: [String: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
            "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
            "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
            "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
            "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
            "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "space": kVK_Space, "return": kVK_Return, "enter": kVK_Return, "tab": kVK_Tab, "escape": kVK_Escape, "esc": kVK_Escape,
            ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, ";": kVK_ANSI_Semicolon,
            "'": kVK_ANSI_Quote, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket, "\\": kVK_ANSI_Backslash,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "`": kVK_ANSI_Grave,
        ]
        let f = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        for (i, k) in f.enumerated() { m["f\(i + 1)"] = k }
        return m
    }()
}
