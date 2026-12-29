/// macOS 가상 키 코드를 TailRemote 호스트가 받는 W3C KeyboardEvent.code 이름으로 바꾼다.
enum KeyTable {
    static let escape: UInt16 = 53
    static let rightCommand: UInt16 = 54
    static let capsLock: UInt16 = 57
    static let rightOption: UInt16 = 61
    static let hangul: UInt16 = 104
    static let missionControl: UInt16 = 160
    static let spotlight: UInt16 = 177

    static let codes: [UInt16: String] = [
        // 글자
        0: "KeyA", 11: "KeyB", 8: "KeyC", 2: "KeyD", 14: "KeyE", 3: "KeyF", 5: "KeyG",
        4: "KeyH", 34: "KeyI", 38: "KeyJ", 40: "KeyK", 37: "KeyL", 46: "KeyM", 45: "KeyN",
        31: "KeyO", 35: "KeyP", 12: "KeyQ", 15: "KeyR", 1: "KeyS", 17: "KeyT", 32: "KeyU",
        9: "KeyV", 13: "KeyW", 7: "KeyX", 16: "KeyY", 6: "KeyZ",
        // 숫자와 기호
        18: "Digit1", 19: "Digit2", 20: "Digit3", 21: "Digit4", 23: "Digit5",
        22: "Digit6", 26: "Digit7", 28: "Digit8", 25: "Digit9", 29: "Digit0",
        27: "Minus", 24: "Equal", 33: "BracketLeft", 30: "BracketRight", 42: "Backslash",
        41: "Semicolon", 39: "Quote", 50: "Backquote", 43: "Comma", 47: "Period", 44: "Slash",
        10: "IntlBackslash", 93: "IntlYen", 94: "IntlRo",
        // 편집과 이동
        36: "Enter", 48: "Tab", 49: "Space", 51: "Backspace", 53: "Escape", 117: "Delete",
        114: "Insert", 115: "Home", 119: "End", 116: "PageUp", 121: "PageDown",
        123: "ArrowLeft", 124: "ArrowRight", 125: "ArrowDown", 126: "ArrowUp",
        110: "ContextMenu", 104: "Lang1", 102: "Lang2",
        // 기능 키
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        // 숫자 패드
        82: "Numpad0", 83: "Numpad1", 84: "Numpad2", 85: "Numpad3", 86: "Numpad4",
        87: "Numpad5", 88: "Numpad6", 89: "Numpad7", 91: "Numpad8", 92: "Numpad9",
        65: "NumpadDecimal", 67: "NumpadMultiply", 69: "NumpadAdd", 75: "NumpadDivide",
        76: "NumpadEnter", 78: "NumpadSubtract", 81: "NumpadEqual", 95: "NumpadComma",
        71: "NumLock",
        // 음량
        72: "AudioVolumeUp", 73: "AudioVolumeDown", 74: "AudioVolumeMute",
    ]

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        guard let code = codes[keyCode] else { return false }
        return code.first == "F" && Int(code.dropFirst()) != nil
    }

    /// 단독으로 눌러도 flagsChanged 이벤트로만 들어오는 키.
    struct ModifierKey {
        let code: String
        /// 왼쪽과 오른쪽을 구분하는 비트 (IOLLEvent.h의 NX_DEVICE*KEYMASK).
        let sideBit: UInt64
        /// 같은 종류의 왼쪽과 오른쪽 비트를 합친 값.
        let bothSides: UInt64
        /// 왼쪽과 오른쪽을 구분하지 않는 CGEventFlags 비트.
        let anySide: UInt64
    }

    static let modifiers: [UInt16: ModifierKey] = [
        59: .init(code: "ControlLeft", sideBit: 0x1, bothSides: 0x2001, anySide: 0x40000),
        62: .init(code: "ControlRight", sideBit: 0x2000, bothSides: 0x2001, anySide: 0x40000),
        56: .init(code: "ShiftLeft", sideBit: 0x2, bothSides: 0x6, anySide: 0x20000),
        60: .init(code: "ShiftRight", sideBit: 0x4, bothSides: 0x6, anySide: 0x20000),
        55: .init(code: "MetaLeft", sideBit: 0x8, bothSides: 0x18, anySide: 0x100000),
        54: .init(code: "MetaRight", sideBit: 0x10, bothSides: 0x18, anySide: 0x100000),
        58: .init(code: "AltLeft", sideBit: 0x20, bothSides: 0x60, anySide: 0x80000),
        61: .init(code: "AltRight", sideBit: 0x40, bothSides: 0x60, anySide: 0x80000),
        63: .init(code: "Fn", sideBit: 0, bothSides: 0, anySide: 0x800000),
    ]
}
