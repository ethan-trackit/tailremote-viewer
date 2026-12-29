import Carbon

/// 원격의 한/영을 바꿀 때 누르는 키. Caps Lock은 CapsLockMode에서 따로 정한다.
enum HangulKey: String, CaseIterable {
    /// 로컬 컴퓨터의 입력 소스 전환 단축키와 한국어 키보드의 한/영 키.
    case sameAsLocal
    /// 구름 입력기처럼 키를 바꾸지 않고 오른쪽 ⌘나 ⌥를 그대로 받아 쓰는 경우에 고른다.
    case rightCommand, rightOption

    var title: String.LocalizationValue {
        switch self {
        case .sameAsLocal: return "Same as Local Computer"
        case .rightCommand: return "Right ⌘"
        case .rightOption: return "Right ⌥"
        }
    }

    var modifierKeyCode: UInt16? {
        switch self {
        case .sameAsLocal: return nil
        case .rightCommand: return KeyTable.rightCommand
        case .rightOption: return KeyTable.rightOption
        }
    }
}

/// 로컬 컴퓨터에서 입력 소스를 바꾸는 단축키.
/// 오른쪽 ⌘를 한/영 키로 쓰는 사람은 보통 오른쪽 ⌘를 F18 같은 기능 키로 바꾸고, 그 키를 이 단축키로 등록한다.
enum InputSourceShortcut {
    /// 한국어 입력 소스가 없으면 한/영 전환이 아니므로 비어 있다.
    static func currentKeyCodes() -> Set<UInt16> {
        guard hasKoreanInputSource() else { return [] }
        let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return functionKeys(in: hotKeys ?? [:])
    }

    /// 60은 이전 입력 소스, 61은 다음 입력 소스를 고르는 단축키다.
    /// ⌃Space 같은 조합은 원격 앱에서도 쓰므로 바꾸지 않고, 혼자 누르는 기능 키만 고른다.
    static func functionKeys(in hotKeys: [String: Any]) -> Set<UInt16> {
        let keys = ["60", "61"].compactMap { id -> UInt16? in
            guard let entry = hotKeys[id] as? [String: Any], (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  let parameters = value["parameters"] as? [NSNumber], parameters.count >= 3,
                  let keyCode = UInt16(exactly: parameters[1]), KeyTable.isFunctionKey(keyCode) else { return nil }
            let shiftControlOptionCommand: UInt64 = 0x1E0000
            return parameters[2].uint64Value & shiftControlOptionCommand == 0 ? keyCode : nil
        }
        return Set(keys)
    }

    private static func hasKoreanInputSource() -> Bool {
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return sources.contains { source in
            guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return false }
            let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String]
            return languages?.first == "ko"
        }
    }
}
