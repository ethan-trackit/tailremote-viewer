/// 키보드 제어권을 원격 컴퓨터와 로컬 컴퓨터 사이에서 바꾸는 키.
enum ToggleKey: Equatable {
    /// 오른쪽 ⌘만 눌렀다 뗀다.
    case rightCommand
    case chord(keyCode: UInt16, modifiers: Modifiers)

    static let optionEscape = ToggleKey.chord(keyCode: KeyTable.escape, modifiers: .option)
    static let optionTab = ToggleKey.chord(keyCode: 48, modifiers: .option)

    /// 글자를 치다가 눌리지 않도록 ⌘ ⌃ ⌥ 중 하나가 있거나 기능 키인 조합만 받는다.
    init?(keyCode: UInt16, modifiers: Modifiers) {
        guard let code = KeyTable.codes[keyCode] else { return nil }
        let modifiers = modifiers.subtracting(.capsLock)
        let isFunctionKey = code.first == "F" && Int(code.dropFirst()) != nil
        guard isFunctionKey || !modifiers.isDisjoint(with: [.command, .control, .option]) else { return nil }
        self = .chord(keyCode: keyCode, modifiers: modifiers)
    }

    /// 설정에 저장한 값. 예: "rightCommand", "4+48"
    init?(saved: String) {
        if saved == "rightCommand" {
            self = .rightCommand
            return
        }
        let parts = saved.split(separator: "+")
        guard parts.count == 2, let modifiers = Int(parts[0]), let keyCode = UInt16(parts[1]) else { return nil }
        self.init(keyCode: keyCode, modifiers: Modifiers(rawValue: modifiers))
    }

    var saved: String {
        switch self {
        case .rightCommand: return "rightCommand"
        case .chord(let keyCode, let modifiers): return "\(modifiers.rawValue)+\(keyCode)"
        }
    }

    func matches(_ keyCode: UInt16, _ modifiers: Modifiers) -> Bool {
        self == .chord(keyCode: keyCode, modifiers: modifiers.subtracting(.capsLock))
    }

    /// 메뉴와 안내에 쓰는 이름. 예: "⌥Esc"
    var label: String {
        switch self {
        case .rightCommand:
            return String(localized: "Right ⌘")
        case .chord(let keyCode, let modifiers):
            let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + Self.name(keyCode)
        }
    }

    private static func name(_ keyCode: UInt16) -> String {
        let code = KeyTable.codes[keyCode] ?? "?"
        for prefix in ["Key", "Digit"] where code.hasPrefix(prefix) { return String(code.dropFirst(prefix.count)) }
        return symbols[code] ?? code
    }

    private static let symbols = [
        "Enter": "↩", "Escape": "Esc", "Backspace": "⌫", "Delete": "⌦",
        "ArrowLeft": "←", "ArrowRight": "→", "ArrowUp": "↑", "ArrowDown": "↓",
        "Minus": "-", "Equal": "=", "BracketLeft": "[", "BracketRight": "]", "Backslash": "\\",
        "Semicolon": ";", "Quote": "'", "Backquote": "`", "Comma": ",", "Period": ".", "Slash": "/",
    ]
}
