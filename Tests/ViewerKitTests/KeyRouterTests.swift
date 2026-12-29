import Testing
@testable import ViewerKit

private let command: UInt64 = 0x100000, control: UInt64 = 0x40000, option: UInt64 = 0x80000
private let leftCommand = command | 0x8, rightCommand = command | 0x10

@Suite struct KeyRouterTests {
    let router = KeyRouter()

    init() {
        _ = router.setCapturing(true)
        router.toggleKey = .rightCommand
    }

    @Test func commandTabGoesOnlyToRemote() {
        let decisions = [
            router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: leftCommand)),
            router.handle(KeyInput(kind: .down, keyCode: 48, flags: leftCommand)),
            router.handle(KeyInput(kind: .up, keyCode: 48, flags: leftCommand)),
            router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: 0)),
        ]
        #expect(decisions.allSatisfy { !$0.passToMac })
        #expect(decisions.flatMap(\.strokes) == [
            KeyStroke(code: "MetaLeft", down: true, modifiers: .command),
            KeyStroke(code: "Tab", down: true, modifiers: .command),
            KeyStroke(code: "Tab", down: false, modifiers: .command),
            KeyStroke(code: "MetaLeft", down: false),
        ])
    }

    @Test func leftAndRightModifiersAreSeparate() {
        _ = router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: leftCommand))
        let right = router.handle(KeyInput(kind: .flagsChanged, keyCode: 54, flags: leftCommand | rightCommand))
        let leftUp = router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: rightCommand))
        #expect(right.strokes.map(\.code) == ["MetaRight"])
        #expect(leftUp.strokes == [KeyStroke(code: "MetaLeft", down: false, modifiers: .command)])
    }

    private let rightDown = KeyInput(kind: .flagsChanged, keyCode: 54, flags: rightCommand)
    private let rightUp = KeyInput(kind: .flagsChanged, keyCode: 54, flags: 0)

    @Test func rightCommandAloneTogglesWithoutReachingRemote() {
        #expect(router.handle(rightDown) == .init())
        #expect(router.handle(rightUp) == .init(togglesCapture: true))
        // 제어권이 이 Mac에 있을 때도 같은 키로 되돌린다. 이 Mac은 누름과 뗌을 모두 받는다.
        #expect(router.setCapturing(false).isEmpty)
        #expect(router.handle(rightDown) == .init(passToMac: true))
        #expect(router.handle(rightUp) == .init(passToMac: true, togglesCapture: true))
    }

    @Test func rightCommandWithAnotherKeyIsPlainCommand() {
        _ = router.handle(rightDown)
        #expect(router.handle(KeyInput(kind: .down, keyCode: 8, flags: rightCommand)).strokes == [
            KeyStroke(code: "MetaRight", down: true, modifiers: .command),
            KeyStroke(code: "KeyC", down: true, modifiers: .command),
        ])
        _ = router.handle(KeyInput(kind: .up, keyCode: 8, flags: rightCommand))
        #expect(router.handle(rightUp) == .init(strokes: [KeyStroke(code: "MetaRight", down: false)]))
    }

    @Test func rightCommandWithClickIsPlainCommand() {
        _ = router.handle(rightDown)
        #expect(router.useToggleKeyAsCommand() == [KeyStroke(code: "MetaRight", down: true, modifiers: .command)])
        #expect(!router.handle(rightUp).togglesCapture)
    }

    @Test func rightCommandWithLocalShortcutDoesNotToggle() {
        _ = router.setCapturing(false)
        _ = router.handle(rightDown)
        #expect(router.handle(KeyInput(kind: .down, keyCode: 48, flags: rightCommand)) == .init(passToMac: true))
        #expect(router.handle(rightUp) == .init(passToMac: true))
    }

    @Test func rightCommandAfterOtherModifierDoesNotToggle() {
        _ = router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: leftCommand))
        #expect(router.handle(rightDownWithLeft).strokes.map(\.code) == ["MetaRight"])
        #expect(!router.handle(KeyInput(kind: .flagsChanged, keyCode: 54, flags: leftCommand)).togglesCapture)
    }

    private let rightDownWithLeft = KeyInput(kind: .flagsChanged, keyCode: 54, flags: leftCommand | rightCommand)

    @Test func everyChordReachesRemote() {
        for flags in [command, control | option | command] {
            for code: UInt16 in [12, 53] {
                #expect(router.handle(KeyInput(kind: .down, keyCode: code, flags: flags)).strokes.count == 1)
            }
        }
    }

    @Test func forceQuitChordGoesToRemote() {
        let decision = router.handle(KeyInput(kind: .down, keyCode: 53, flags: option | command))
        #expect(decision.strokes == [KeyStroke(code: "Escape", down: true, modifiers: [.option, .command])])
    }

    @Test func keyPressedBeforeCaptureIsReleasedLocally() {
        #expect(router.handle(KeyInput(kind: .flagsChanged, keyCode: 55, flags: 0)).passToMac)
        #expect(router.handle(KeyInput(kind: .up, keyCode: 48, flags: 0)).passToMac)
    }

    @Test func capsLockCanSwitchInputSource() {
        let press = KeyInput(kind: .flagsChanged, keyCode: 57, flags: 0x10000)
        #expect(router.handle(press).strokes.map(\.code) == ["CapsLock", "CapsLock"])
        router.capsLockMode = .controlSpace
        #expect(router.handle(press).strokes == [
            KeyStroke(code: "ControlLeft", down: true, modifiers: .control),
            KeyStroke(code: "Space", down: true, modifiers: .control),
            KeyStroke(code: "Space", down: false, modifiers: .control),
            KeyStroke(code: "ControlLeft", down: false),
        ])
        router.capsLockMode = .hangul
        #expect(router.handle(press).strokes.map(\.code) == ["HangulMode", "HangulMode"])
    }

    @Test func localInputSourceKeySwitchesHangul() {
        router.inputSourceKeys = [79]
        let down = router.handle(KeyInput(kind: .down, keyCode: 79, flags: 0x800000))
        #expect(down == .init(strokes: [
            KeyStroke(code: "HangulMode", down: true, legacyCode: "F18"),
            KeyStroke(code: "HangulMode", down: false, legacyCode: "F18"),
        ]))
        #expect(router.handle(KeyInput(kind: .down, keyCode: 79, flags: 0x800000, isRepeat: true)) == .init())
        #expect(router.handle(KeyInput(kind: .up, keyCode: 79, flags: 0x800000)) == .init())
        // 다른 기능 키와 조합은 그대로 보낸다.
        #expect(router.handle(KeyInput(kind: .down, keyCode: 80, flags: 0)).strokes.map(\.code) == ["F19"])
        #expect(router.handle(KeyInput(kind: .down, keyCode: 79, flags: command)).strokes.map(\.code) == ["F18"])
        #expect(router.handle(KeyInput(kind: .up, keyCode: 79, flags: command)).strokes.map(\.down) == [false])
    }

    @Test func rightCommandCanSwitchHangul() {
        router.toggleKey = .optionEscape
        router.hangulKey = .rightCommand
        #expect(router.handle(rightDown).strokes.map(\.code) == ["HangulMode", "HangulMode"])
        // 오른쪽 ⌘를 떼기 전에 친 글자가 단축키가 되지 않는다.
        #expect(router.handle(KeyInput(kind: .down, keyCode: 8, flags: rightCommand)).strokes == [
            KeyStroke(code: "KeyC", down: true),
        ])
        #expect(router.handle(rightUp) == .init())
        // 왼쪽 ⌘는 그대로 쓴다.
        #expect(router.handle(KeyInput(kind: .down, keyCode: 8, flags: leftCommand)).strokes == [
            KeyStroke(code: "KeyC", down: true, modifiers: .command),
        ])
        // 가로채기 전에 누른 키를 떼는 것은 로컬 컴퓨터가 받는다.
        #expect(router.handle(rightUp) == .init(passToMac: true))
    }

    @Test func toggleKeyWinsOverHangulKey() {
        router.hangulKey = .rightCommand
        #expect(router.handle(rightDown) == .init())
        #expect(router.handle(rightUp) == .init(togglesCapture: true))
    }

    @Test(arguments: [
        (79, 8_388_608, true, [79]), (79, 0, true, [79]), (79, 0, false, []),
        (49, 262_144, true, []), (79, 1_048_576, true, []), (65535, 0, true, []),
    ] as [(Int, Int, Bool, Set<UInt16>)])
    func findsFunctionKeyInShortcuts(keyCode: Int, flags: Int, enabled: Bool, expected: Set<UInt16>) {
        let entry: [String: Any] = ["enabled": enabled, "value": ["parameters": [65535, keyCode, flags], "type": "standard"]]
        #expect(InputSourceShortcut.functionKeys(in: ["60": entry]) == expected)
    }

    @Test func unknownKeysAreDropped() {
        #expect(router.handle(KeyInput(kind: .down, keyCode: 200, flags: 0)) == .init())
    }
}

@Suite struct ToggleKeyTests {
    let router = KeyRouter()
    private let optionDown = KeyInput(kind: .flagsChanged, keyCode: 58, flags: option | 0x20)
    private let optionUp = KeyInput(kind: .flagsChanged, keyCode: 58, flags: 0)
    private let escapeDown = KeyInput(kind: .down, keyCode: 53, flags: option | 0x20)
    private let escapeRepeat = KeyInput(kind: .down, keyCode: 53, flags: option | 0x20, isRepeat: true)
    private let escapeUp = KeyInput(kind: .up, keyCode: 53, flags: option | 0x20)

    @Test func optionEscapeTogglesOnceAndEscapeReachesNeitherSide() {
        _ = router.setCapturing(true)
        _ = router.handle(optionDown)
        #expect(router.handle(escapeDown) == .init(togglesCapture: true))
        // 원격에 눌린 채 남은 ⌥는 제어권을 넘길 때 놓는다.
        #expect(router.setCapturing(false) == [KeyStroke(code: "AltLeft", down: false)])
        #expect(router.handle(escapeRepeat) == .init())
        #expect(router.handle(escapeUp) == .init())
        #expect(router.handle(optionUp) == .init(passToMac: true))
        // 로컬에서 다시 누르면 원격으로 돌아온다.
        #expect(router.handle(optionDown) == .init(passToMac: true))
        #expect(router.handle(escapeDown) == .init(togglesCapture: true))
        _ = router.setCapturing(true)
        #expect(router.handle(escapeUp) == .init())
        #expect(router.handle(optionUp) == .init(passToMac: true))
    }

    @Test func missedKeyUpDoesNotSwallowNextPress() {
        _ = router.setCapturing(true)
        _ = router.handle(escapeDown)
        #expect(router.handle(KeyInput(kind: .down, keyCode: 53, flags: 0)).strokes.map(\.down) == [true])
        #expect(router.handle(KeyInput(kind: .up, keyCode: 53, flags: 0)).strokes.map(\.down) == [false])
    }

    @Test func otherModifiersDoNotToggle() {
        _ = router.setCapturing(true)
        for flags in [command, option | command, 0] {
            #expect(!router.handle(KeyInput(kind: .down, keyCode: 53, flags: flags)).togglesCapture)
        }
    }

    @Test func passesToMacWhenRemoteIsNotInFront() {
        #expect(router.handle(escapeDown, canToggle: false) == .init(passToMac: true))
        #expect(router.handle(escapeUp, canToggle: false) == .init(passToMac: true))
    }

    @Test func rightCommandIsPlainCommandByDefault() {
        _ = router.setCapturing(true)
        let down = router.handle(KeyInput(kind: .flagsChanged, keyCode: 54, flags: rightCommand))
        #expect(down.strokes.map(\.code) == ["MetaRight"])
        #expect(!router.handle(KeyInput(kind: .flagsChanged, keyCode: 54, flags: 0)).togglesCapture)
    }

    @Test func acceptsOnlyKeysThatAreNotTyping() {
        #expect(ToggleKey(keyCode: 40, modifiers: [.control, .option])?.label == "⌃⌥K")
        #expect(ToggleKey.optionEscape.label == "⌥Esc")
        #expect(ToggleKey(keyCode: 111, modifiers: [])?.label == "F12")
        #expect(ToggleKey(keyCode: 40, modifiers: []) == nil)
        #expect(ToggleKey(keyCode: 40, modifiers: .shift) == nil)
        #expect(ToggleKey(keyCode: 200, modifiers: .command) == nil)
    }

    @Test(arguments: [ToggleKey.optionEscape, .optionTab, .rightCommand, .chord(keyCode: 40, modifiers: [.control, .shift])])
    func survivesSaving(key: ToggleKey) {
        #expect(ToggleKey(saved: key.saved) == key)
    }

    @Test(arguments: ["", "4", "x+48", "0+40"])
    func rejectsBrokenSetting(saved: String) {
        #expect(ToggleKey(saved: saved) == nil)
    }
}

@Suite struct HostAddressTests {
    @Test(arguments: [
        ("my-mac.tail1.ts.net", "https://my-mac.tail1.ts.net:7443/"),
        ("https://my-mac.tail1.ts.net", "https://my-mac.tail1.ts.net:7443/"),
        ("my-mac.tail1.ts.net:9000", "https://my-mac.tail1.ts.net:9000/"),
        ("192.168.0.10", "http://192.168.0.10:7444/"),
        ("studio.local", "http://studio.local:7444/"),
        ("http://192.168.0.10:7444/?token=abc", "http://192.168.0.10:7444/?token=abc"),
        ("https://remote.example.com", "https://remote.example.com/"),
    ])
    func parses(input: String, expected: String) {
        #expect(HostAddress.parse(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "  ", "my mac", "ftp://host", "file:///etc/passwd"])
    func rejects(input: String) {
        #expect(HostAddress.parse(input) == nil)
    }

    @Test func savedAddressHasNoToken() throws {
        let url = try #require(HostAddress.parse("http://192.168.0.10:7444/T/abc?token=abc"))
        #expect(HostAddress.withoutSecrets(url) == "http://192.168.0.10:7444")
    }
}
