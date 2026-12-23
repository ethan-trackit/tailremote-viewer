import Testing
import WebKit
@testable import ViewerKit

/// TailRemote 웹 뷰어의 포커스 상태에 따라 키를 원격으로 보내는지 확인한다.
@MainActor @Suite struct PageStateTests {
    @Test(arguments: [
        ("stage", true),
        // 다른 앱을 쓰다 돌아오면 WebKit이 여기로 포커스를 옮긴다.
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
}
