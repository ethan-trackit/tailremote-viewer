import Testing
import WebKit
@testable import ViewerKit

/// TailRemote 웹 뷰어의 포커스 상태에 따라 키를 원격으로 보내는지 확인한다.
@MainActor @Suite struct PageStateTests {
    @Test(arguments: [
        ("stage", true),
        // 터치 기기에서 원격으로 글자를 보내는 숨은 입력란이다.
        ("softKeyboard", true),
        ("pasteField", false),
        ("authToken", false),
    ])
    func remoteKeysDependOnFocus(focused: String, expected: Bool) async throws {
        let viewer = ViewerController()
        viewer.webView.loadHTMLString("""
        <div id="stage" tabindex="0">화면</div>
        <form id="authForm" \(focused == "authToken" ? "" : "hidden")><input id="authToken" type="password"></form>
        <textarea id="softKeyboard"></textarea>
        <div id="pasteField" contenteditable="true">붙여넣기</div>
        <script>document.getElementById('\(focused)').focus(); window.focused = document.activeElement.id;</script>
        """, baseURL: URL(string: "https://host.example"))

        var focusedID: String?
        for _ in 0..<100 where focusedID == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
            focusedID = try? await viewer.webView.evaluateJavaScript("window.focused") as? String
        }
        #expect(focusedID == focused)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(viewer.pageWantsKeys == expected)
    }

    @Test(arguments: [
        (#"{"platform":"windows"}"#, nil, ["Lang1", "Lang1"]),
        (#"{"platform":"linux"}"#, "F18", ["Lang1", "Lang1"]),
        (#"{"platform":"macos","stylus":true}"#, "F18", ["HangulMode", "HangulMode"]),
        // HangulMode를 모르는 옛 macOS 호스트다.
        (#"{"platform":"macos"}"#, "F18", ["F18", "F18"]),
        (#"{"platform":"macos"}"#, nil, ["ControlLeft", "Space", "Space", "ControlLeft"]),
    ] as [(String, String?, [String])])
    func hangulKeyFollowsHost(status: String, legacyCode: String?, expected: [String]) async throws {
        let viewer = ViewerController()
        let world = WKContentWorld.world(name: "viewer")
        viewer.webView.loadHTMLString("""
        <div id="stage" tabindex="0"></div><div id="connection"></div>
        <script>
        window.codes = [];
        for (const type of ['keydown', 'keyup']) stage.addEventListener(type, (e) => window.codes.push(e.code));
        window.ready = true;
        </script>
        """, baseURL: URL(string: "https://host.example"))
        for _ in 0..<100 where try await viewer.webView.evaluateJavaScript("window.ready === true") as? Bool != true {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        // 연결되면 호스트의 상태를 읽는다.
        _ = try await viewer.webView.callAsyncJavaScript("""
        globalThis.fetch = async () => new Response(status);
        document.getElementById('connection').hidden = true;
        await new Promise((done) => setTimeout(done, 200));
        """, arguments: ["status": status], in: nil, contentWorld: world)

        viewer.send([true, false].map { KeyStroke(code: KeyStroke.hangul, down: $0, legacyCode: legacyCode) })
        var codes: [String]?
        for _ in 0..<40 where codes?.count != expected.count {
            try await Task.sleep(nanoseconds: 50_000_000)
            codes = try await viewer.webView.evaluateJavaScript("window.codes") as? [String]
        }
        #expect(codes == expected)
    }

    /// WebKit은 활성 창에서 setSelectionRange를 부른 입력란에 포커스를 준다. 테스트 창은 활성화되지 않아
    /// 포커스 대신 호출이 막혔는지 본다. 막지 않으면 붙여넣은 글자가 원격에 두 번 입력된다.
    @Test func softKeyboardIgnoresSelectionWithoutFocus() async throws {
        let viewer = ViewerController()
        viewer.webView.loadHTMLString("""
        <textarea id="softKeyboard">ab</textarea>
        <script>
        const field = document.getElementById('softKeyboard');
        const select = () => { field.setSelectionRange(0, 0); field.setSelectionRange(1, 2); return field.selectionEnd; };
        const unfocused = select();
        field.focus();
        window.ends = [unfocused, select()];
        </script>
        """, baseURL: URL(string: "https://host.example"))

        var ends: [Int]?
        for _ in 0..<100 where ends == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
            ends = try? await viewer.webView.evaluateJavaScript("window.ends") as? [Int]
        }
        #expect(ends == [0, 2])
    }
}
