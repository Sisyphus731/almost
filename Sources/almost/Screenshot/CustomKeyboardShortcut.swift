import AppKit
import Carbon.HIToolbox
import Foundation

// MARK: - 0. Customizable Global Keyboard Shortcut Model

public struct CustomKeyboardShortcut: Equatable, Codable, Sendable {
    public var keyCode: UInt16
    /// Carbon modifier bitmask (`cmdKey = 0x0100`, `shiftKey = 0x0200`, `optionKey = 0x0800`, `controlKey = 0x1000`).
    public var carbonModifiers: UInt32
    public var isEnabled: Bool

    public init(keyCode: UInt16, carbonModifiers: UInt32, isEnabled: Bool = true) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.isEnabled = isEnabled
    }

    // MARK: - Default Shortcuts for the 4 Screenshot Modes

    public static let defaultInteractive = CustomKeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_S),
        carbonModifiers: UInt32(optionKey | cmdKey),
        isEnabled: true
    )

    public static let defaultFullScreen = CustomKeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_F),
        carbonModifiers: UInt32(optionKey | cmdKey),
        isEnabled: true
    )

    public static let defaultDelayed3s = CustomKeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_S),
        carbonModifiers: UInt32(controlKey | optionKey | cmdKey),
        isEnabled: true
    )

    public static let defaultClipboard = CustomKeyboardShortcut(
        keyCode: UInt16(kVK_ANSI_E),
        carbonModifiers: UInt32(optionKey | cmdKey),
        isEnabled: true
    )

    // MARK: - Popular Quick Presets for Interactive Capture

    public struct Preset: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let interactiveShortcut: CustomKeyboardShortcut
        public var shortcut: CustomKeyboardShortcut { interactiveShortcut }

        public init(id: String, title: String, subtitle: String, interactiveShortcut: CustomKeyboardShortcut) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.interactiveShortcut = interactiveShortcut
        }
    }

    public static let popularInteractivePresets: [Preset] = [
        Preset(
            id: "default_opt_cmd_s",
            title: "默认 ⌥⌘S",
            subtitle: "almost 标准",
            interactiveShortcut: .defaultInteractive
        ),
        Preset(
            id: "wechat_ctrl_cmd_a",
            title: "微信风格 ⌃⌘A",
            subtitle: "Mac 微信同款",
            interactiveShortcut: CustomKeyboardShortcut(
                keyCode: UInt16(kVK_ANSI_A),
                carbonModifiers: UInt32(controlKey | cmdKey),
                isEnabled: true
            )
        ),
        Preset(
            id: "qq_ctrl_shift_a",
            title: "效率风格 ⌃⇧A",
            subtitle: "QQ / 钉钉同款",
            interactiveShortcut: CustomKeyboardShortcut(
                keyCode: UInt16(kVK_ANSI_A),
                carbonModifiers: UInt32(controlKey | shiftKey),
                isEnabled: true
            )
        ),
        Preset(
            id: "left_hand_shift_cmd_x",
            title: "极速 ⇧⌘X",
            subtitle: "左手单手盲按",
            interactiveShortcut: CustomKeyboardShortcut(
                keyCode: UInt16(kVK_ANSI_X),
                carbonModifiers: UInt32(shiftKey | cmdKey),
                isEnabled: true
            )
        ),
        Preset(
            id: "snipaste_f1",
            title: "单键 F1",
            subtitle: "Snipaste 同款",
            interactiveShortcut: CustomKeyboardShortcut(
                keyCode: UInt16(kVK_F1),
                carbonModifiers: 0,
                isEnabled: true
            )
        )
    ]

    // MARK: - String Serialization (`"keyCode:carbonModifiers:isEnabled"`)

    public var storageString: String {
        "\(keyCode):\(carbonModifiers):\(isEnabled ? 1 : 0)"
    }

    public static func from(storageString: String?) -> CustomKeyboardShortcut? {
        guard let storageString, !storageString.isEmpty else { return nil }
        let parts = storageString.split(separator: ":")
        guard parts.count == 3,
              let code = UInt16(parts[0]),
              let mods = UInt32(parts[1])
        else {
            return nil
        }
        let enabled = (parts[2] != "0")
        return CustomKeyboardShortcut(keyCode: code, carbonModifiers: mods, isEnabled: enabled)
    }

    // MARK: - NSEvent Recording Conversion

    public static func from(recordingEvent event: NSEvent) -> CustomKeyboardShortcut? {
        let code = event.keyCode
        let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]
        if modifierKeyCodes.contains(code) {
            return nil
        }

        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        var carbonMods: UInt32 = 0
        if flags.contains(.control) { carbonMods |= UInt32(controlKey) }
        if flags.contains(.option) { carbonMods |= UInt32(optionKey) }
        if flags.contains(.shift) { carbonMods |= UInt32(shiftKey) }
        if flags.contains(.command) { carbonMods |= UInt32(cmdKey) }

        let isFunctionKey = Self.isFunctionKeyCode(code)
        let hasPrimaryModifier = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)

        guard hasPrimaryModifier || isFunctionKey else {
            return nil
        }

        return CustomKeyboardShortcut(keyCode: code, carbonModifiers: carbonMods, isEnabled: true)
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        return mask
    }

    public func matches(keyCode eventKeyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        guard isEnabled else { return false }
        let relevantFlags = modifierFlags.intersection([.control, .option, .shift, .command])
        return eventKeyCode == keyCode && Self.carbonModifiers(from: relevantFlags) == carbonModifiers
    }

    // MARK: - Human-Readable Display Formatting (`⌃⌥⇧⌘S`)

    public var displayString: String {
        var result = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { result += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { result += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { result += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { result += "⌘" }
        result += Self.keyLabel(for: keyCode)
        return result
    }

    public static func isFunctionKeyCode(_ keyCode: UInt16) -> Bool {
        let fKeys: Set<UInt16> = [
            UInt16(kVK_F1), UInt16(kVK_F2), UInt16(kVK_F3), UInt16(kVK_F4),
            UInt16(kVK_F5), UInt16(kVK_F6), UInt16(kVK_F7), UInt16(kVK_F8),
            UInt16(kVK_F9), UInt16(kVK_F10), UInt16(kVK_F11), UInt16(kVK_F12),
            UInt16(kVK_F13), UInt16(kVK_F14), UInt16(kVK_F15), UInt16(kVK_F16),
            UInt16(kVK_F17), UInt16(kVK_F18), UInt16(kVK_F19)
        ]
        return fKeys.contains(keyCode)
    }

    public static func keyLabel(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_Space: return "Space"
        case kVK_Tab: return "⇥"
        case kVK_Return: return "↩"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default: return "Key\(keyCode)"
        }
    }
}
