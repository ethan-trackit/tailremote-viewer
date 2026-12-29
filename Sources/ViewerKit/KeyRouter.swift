/// 로컬 컴퓨터에서 들어온 키 이벤트 하나.
struct KeyInput {
    enum Kind { case down, up, flagsChanged }
    var kind: Kind
    var keyCode: UInt16
    /// CGEventFlags의 원래 값. 왼쪽과 오른쪽을 구분하는 비트까지 들어 있다.
    var flags: UInt64
    var isRepeat = false
}

struct Modifiers: OptionSet, Equatable {
    let rawValue: Int
    static let shift = Modifiers(rawValue: 1)
    static let control = Modifiers(rawValue: 2)
    static let option = Modifiers(rawValue: 4)
    static let command = Modifiers(rawValue: 8)
    static let capsLock = Modifiers(rawValue: 16)
}

/// 원격으로 보낼 키 동작 하나.
struct KeyStroke: Equatable {
    var code: String
    var down: Bool
    var isRepeat = false
    var modifiers: Modifiers = []
    /// code가 KeyStroke.hangul인데 호스트가 그 이름을 모르면 대신 보낼 키. 없으면 ⌃Space를 보낸다.
    var legacyCode: String?

    /// 한/영 전환. 실제로 보낼 키는 호스트의 운영체제에 맞춰 PageScripts.keyboard가 고른다.
    static let hangul = "HangulMode"
}

/// Caps Lock 키를 눌렀을 때 원격으로 보낼 키.
enum CapsLockMode: String, CaseIterable {
    case capsLock, controlSpace, hangul

    var title: String.LocalizationValue {
        switch self {
        case .capsLock: return "Caps Lock"
        case .controlSpace: return "⌃Space (switch input source on a remote Mac)"
        case .hangul: return "Switch Korean/English"
        }
    }
}

/// 키 이벤트마다 로컬 컴퓨터에 넘길지, 원격으로 보낼지 정한다. AppKit에 의존하지 않는다.
final class KeyRouter {
    struct Decision: Equatable {
        var passToMac = false
        var strokes: [KeyStroke] = []
        var togglesCapture = false
    }

    private(set) var isCapturing = false
    var capsLockMode = CapsLockMode.capsLock
    var toggleKey = ToggleKey.optionEscape {
        didSet { toggleKeyIsAlone = false }
    }

    var hangulKey = HangulKey.sameAsLocal
    /// 로컬 컴퓨터에서 입력 소스를 바꾸는 기능 키.
    var inputSourceKeys: Set<UInt16> = []
    /// 한/영 전환으로 바꿔 보낸 키 중 아직 떼지 않은 키.
    private var pressedHangulKey: UInt16?

    /// 원격에서 눌려 있는 키. 놓을 때는 누른 순서의 반대로 놓는다.
    private var held: [String] = []
    /// 오른쪽 ⌘를 누르고 아직 다른 키를 누르지 않았다. 이대로 떼면 키보드 제어권을 바꾼다.
    private var toggleKeyIsAlone = false
    /// 제어권을 바꾼 조합에서 아직 떼지 않은 키. 떼는 이벤트는 로컬과 원격 어디에도 보내지 않는다.
    private var toggleChordKey: UInt16?

    /// 가로채기를 켜거나 끈다. 끌 때는 원격에 눌린 채 남은 키를 놓는 동작을 돌려준다.
    func setCapturing(_ on: Bool) -> [KeyStroke] {
        guard on != isCapturing else { return [] }
        isCapturing = on
        toggleKeyIsAlone = false
        pressedHangulKey = nil
        guard !on else { return [] }
        let releases = held.reversed().map { KeyStroke(code: $0, down: false) }
        held = []
        return releases
    }

    /// canToggle은 원격 화면이 앞에 있어서 제어권을 바꿀 수 있는지를 뜻한다.
    func handle(_ input: KeyInput, canToggle: Bool = true) -> Decision {
        if input.keyCode == toggleChordKey, input.kind != .flagsChanged {
            if input.kind == .up { toggleChordKey = nil }
            if input.kind == .up || input.isRepeat { return Decision() }
        }
        // ⌘가 들어간 조합은 떼는 이벤트가 오지 않을 수 있다. 새로 누르면 앞의 조합은 끝난 것이다.
        if input.kind == .down { toggleChordKey = nil }
        if input.kind == .down, !input.isRepeat, canToggle,
           toggleKey.matches(input.keyCode, modifiers(input.flags)) {
            toggleChordKey = input.keyCode
            return Decision(togglesCapture: true)
        }
        if toggleKey == .rightCommand, input.kind == .flagsChanged, input.keyCode == KeyTable.rightCommand {
            if toggleKeyIsAlone {
                toggleKeyIsAlone = false
                return Decision(passToMac: !isCapturing, togglesCapture: true)
            }
            let leftCommandIsDown = input.flags & 0x8 != 0
            if modifiers(input.flags).subtracting(.capsLock) == .command, !leftCommandIsDown, held.isEmpty {
                toggleKeyIsAlone = true
                // 혼자 누른 것인지 아직 모르므로 원격에는 보내지 않는다. Windows는 ⌘만 눌러도 시작 메뉴를 연다.
                return Decision(passToMac: !isCapturing)
            }
        }
        // 앞서 누른 키를 떼는 것은 새로 누른 것이 아니므로 전환을 취소하지 않는다.
        let delayed = input.kind == .up ? [] : useToggleKeyAsCommand()
        var decision = isCapturing ? forward(input) : Decision(passToMac: true)
        decision.strokes = delayed + decision.strokes
        return decision
    }

    /// 오른쪽 ⌘를 누른 채 다른 키나 마우스를 눌렀다. 평범한 ⌘로 쓰고, 미뤄 둔 누름을 돌려준다.
    func useToggleKeyAsCommand() -> [KeyStroke] {
        guard toggleKeyIsAlone else { return [] }
        toggleKeyIsAlone = false
        return isCapturing ? press("MetaRight", .command, isRepeat: false).strokes : []
    }

    private func forward(_ input: KeyInput) -> Decision {
        switch input.kind {
        case .flagsChanged: return handleFlags(input)
        case .down: return handleDown(input)
        case .up: return handleUp(input)
        }
    }

    private func handleFlags(_ input: KeyInput) -> Decision {
        let mods = modifiers(input.flags)
        if input.keyCode == KeyTable.capsLock {
            // Caps Lock은 떼는 이벤트가 따로 없어서 한 번 눌렀다 뗀 것으로 보낸다.
            switch capsLockMode {
            case .capsLock: return Decision(strokes: tap("CapsLock", mods))
            case .controlSpace: return Decision(strokes: chord("ControlLeft", .control, "Space", mods))
            case .hangul: return Decision(strokes: switchHangul(mods))
            }
        }
        guard let key = KeyTable.modifiers[input.keyCode] else { return Decision() }
        if input.keyCode == hangulKey.modifierKeyCode {
            let hasSideBits = input.flags & key.bothSides != 0
            guard input.flags & (hasSideBits ? key.sideBit : key.anySide) != 0 else { return releaseHangulKey(input) }
            pressedHangulKey = input.keyCode
            return Decision(strokes: switchHangul(mods))
        }
        let isDown: Bool
        if input.flags & key.bothSides != 0 {
            isDown = input.flags & key.sideBit != 0
        } else {
            // 소프트웨어가 만든 이벤트에는 좌우 비트가 없을 수 있다.
            isDown = input.flags & key.anySide != 0 && !held.contains(key.code)
        }
        if isDown { return press(key.code, mods, isRepeat: false) }
        return release(key.code, mods)
    }

    private func handleDown(_ input: KeyInput) -> Decision {
        let mods = modifiers(input.flags)
        if input.keyCode == KeyTable.hangul
            || inputSourceKeys.contains(input.keyCode) && mods.subtracting(.capsLock).isEmpty {
            pressedHangulKey = input.keyCode
            return Decision(strokes: input.isRepeat ? [] : switchHangul(mods, legacyCode: KeyTable.codes[input.keyCode]))
        }
        switch input.keyCode {
        case KeyTable.missionControl:
            return Decision(strokes: input.isRepeat ? [] : chord("ControlLeft", .control, "ArrowUp", mods))
        case KeyTable.spotlight:
            return Decision(strokes: input.isRepeat ? [] : chord("MetaLeft", .command, "Space", mods))
        default:
            guard let code = KeyTable.codes[input.keyCode] else { return Decision() }
            return press(code, mods, isRepeat: input.isRepeat)
        }
    }

    private func handleUp(_ input: KeyInput) -> Decision {
        if input.keyCode == pressedHangulKey { return releaseHangulKey(input) }
        guard let code = KeyTable.codes[input.keyCode] else { return Decision() }
        return release(code, modifiers(input.flags))
    }

    private func press(_ code: String, _ mods: Modifiers, isRepeat: Bool) -> Decision {
        if !held.contains(code) { held.append(code) }
        return Decision(strokes: [KeyStroke(code: code, down: true, isRepeat: isRepeat, modifiers: mods)])
    }

    private func release(_ code: String, _ mods: Modifiers) -> Decision {
        // 가로채기 전에 누른 키다. 누름을 로컬 컴퓨터가 받았으므로 뗌도 로컬 컴퓨터가 받아야 한다.
        guard let index = held.firstIndex(of: code) else { return Decision(passToMac: true) }
        held.remove(at: index)
        return Decision(strokes: [KeyStroke(code: code, down: false, modifiers: mods)])
    }

    private func releaseHangulKey(_ input: KeyInput) -> Decision {
        // 한/영은 누를 때 이미 바꿨다. 가로채기 전에 누른 키면 뗌도 로컬 컴퓨터가 받아야 한다.
        guard pressedHangulKey == input.keyCode else { return Decision(passToMac: true) }
        pressedHangulKey = nil
        return Decision()
    }

    private func switchHangul(_ mods: Modifiers, legacyCode: String? = nil) -> [KeyStroke] {
        [true, false].map {
            KeyStroke(code: KeyStroke.hangul, down: $0, modifiers: mods, legacyCode: legacyCode)
        }
    }

    private func tap(_ code: String, _ mods: Modifiers) -> [KeyStroke] {
        [KeyStroke(code: code, down: true, modifiers: mods), KeyStroke(code: code, down: false, modifiers: mods)]
    }

    private func chord(_ modifier: String, _ bit: Modifiers, _ code: String, _ mods: Modifiers) -> [KeyStroke] {
        let combo = tap(code, mods.union(bit))
        if held.contains(modifier) { return combo }
        return [KeyStroke(code: modifier, down: true, modifiers: mods.union(bit))]
            + combo + [KeyStroke(code: modifier, down: false, modifiers: mods)]
    }

    func modifiers(_ flags: UInt64) -> Modifiers {
        var result: Modifiers = []
        if flags & 0x20000 != 0 { result.insert(.shift) }
        if flags & 0x40000 != 0 { result.insert(.control) }
        if flags & 0x80000 != 0 { result.insert(.option) }
        if flags & 0x100000 != 0 { result.insert(.command) }
        // 한/영 키로 쓰는 키를 떼기 전에 다음 글자를 쳐도 단축키가 되면 안 된다.
        if let code = hangulKey.modifierKeyCode, let key = KeyTable.modifiers[code],
           flags & key.bothSides == key.sideBit, !(hangulKey == .rightCommand && toggleKey == .rightCommand) {
            result.remove(hangulKey == .rightCommand ? .command : .option)
        }
        // 다른 키로 바꿔 보낼 때는 로컬 컴퓨터의 Caps Lock 상태가 원격 글자를 대문자로 만들면 안 된다.
        if flags & 0x10000 != 0, capsLockMode == .capsLock { result.insert(.capsLock) }
        return result
    }
}
