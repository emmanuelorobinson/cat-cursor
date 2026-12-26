import AppKit
import Carbon.HIToolbox

/// A key combination that works in every app.
public struct Shortcut: Codable, Equatable {
    public var code: UInt16
    /// `NSEvent.ModifierFlags`, only the four that count.
    public var modifiers: UInt
    /// The key as printed on it when it was chosen.
    public var key: String

    public static let standard = Shortcut(code: UInt16(kVK_ANSI_C), flags: [.control, .option, .command], key: "C")
    private static let counted: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(code: UInt16, flags: NSEvent.ModifierFlags, key: String) {
        self.code = code; modifiers = flags.intersection(Self.counted).rawValue; self.key = key
    }

    /// Nil for something that would get in the way of ordinary typing.
    public init?(code: UInt16, flags: NSEvent.ModifierFlags, typed: String) {
        let named = Self.names[Int(code)], isFunction = named?.hasPrefix("F") == true
        guard isFunction || !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
        let key = named ?? typed.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !key.isEmpty else { return nil }
        self.init(code: code, flags: flags, key: key)
    }

    public var flags: NSEvent.ModifierFlags { .init(rawValue: modifiers) }

    /// As menus show it: ⌃⌥⇧⌘ and the key.
    public var text: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }

    public var carbon: UInt32 {
        UInt32((flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0))
    }

    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
    ]
}
