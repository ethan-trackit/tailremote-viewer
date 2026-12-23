import Testing
@testable import ViewerKit

private let command: UInt64 = 0x100000, control: UInt64 = 0x40000, option: UInt64 = 0x80000
private let leftCommand = command | 0x8, rightCommand = command | 0x10

@Suite struct KeyRouterTests {
    let router = KeyRouter()

    init() { _ = router.setCapturing(true) }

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
        #expect(router.handle(press).strokes.map(\.code) == ["Lang1", "Lang1"])
    }

    @Test func unknownKeysAreDropped() {
        #expect(router.handle(KeyInput(kind: .down, keyCode: 200, flags: 0)) == .init())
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
