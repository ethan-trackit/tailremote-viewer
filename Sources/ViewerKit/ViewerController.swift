import AppKit
import Carbon
import WebKit

/// 원격 화면 창. 호스트의 웹 뷰어를 보여 주고, 로컬 컴퓨터의 키를 그 페이지에 넣는다.
public final class ViewerController: NSObject {
    let window: NSWindow
    let webView: WKWebView
    let router = KeyRouter()
    private(set) var host: URL?

    /// 사용자가 키보드 제어권을 로컬 컴퓨터에 둔 상태. toggleKey로 바꾼다.
    private var isReleasedByUser = false
    private(set) var pageWantsKeys = false
    private var isConnected = false
    private var localMonitor: Any?
    private var refreshTimer: Timer?
    private var inputSourceBeforeCapture: TISInputSource?
    private let notice = NoticeView()
    /// 탭이 마지막으로 키를 받은 시각. 부팅 뒤 흐른 초.
    private var lastTapTime: TimeInterval = 0
    private var diagnostics = KeyDiagnostics()
    private lazy var tap = KeyboardTap { [weak self] event, type in
        self?.diagnostics.fromTap += 1
        self?.lastTapTime = ProcessInfo.processInfo.systemUptime
        return self?.route(event, type) ?? false
    }

    private let scriptWorld = WKContentWorld.world(name: "viewer")
    private static let matchResolutionKey = "matchResolution"
    private static let capsLockKey = "capsLockMode"
    private static let toggleKeyKey = "toggleKey"
    private static let hangulKeyKey = "hangulKey"
    /// 새 제어권 전환 키를 입력받는 동안 누른 조합을 받는다. 받아들이면 true를 돌려준다.
    private var recordToggleKey: ((ToggleKey) -> Bool)?

    public override init() {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), configuration: config)
        window = NSWindow(
            contentRect: webView.frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        super.init()

        let content = config.userContentController
        content.add(WeakMessageHandler(self), contentWorld: scriptWorld, name: "pageState")
        content.addScriptMessageHandler(WeakMessageHandler(self), contentWorld: .page, name: "clipboard")
        content.addUserScript(WKUserScript(
            source: PageScripts.compatibility, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        for source in [PageScripts.keyboard, PageScripts.resolution] {
            content.addUserScript(WKUserScript(
                source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: scriptWorld))
        }

        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.title = "TailRemote Viewer"
        window.backgroundColor = .black
        window.center()
        window.setFrameAutosaveName("viewer")

        router.capsLockMode = UserDefaults.standard.string(forKey: Self.capsLockKey)
            .flatMap(CapsLockMode.init) ?? .capsLock
        router.toggleKey = UserDefaults.standard.string(forKey: Self.toggleKeyKey)
            .flatMap(ToggleKey.init(saved:)) ?? .optionEscape
        router.hangulKey = UserDefaults.standard.string(forKey: Self.hangulKeyKey)
            .flatMap(HangulKey.init) ?? .sameAsLocal
        UserDefaults.standard.register(defaults: [Self.matchResolutionKey: true])
        observeFocus()
    }

    public func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
    }

    func connect(to url: URL) {
        host = url
        pageWantsKeys = false
        isConnected = false
        window.title = url.host ?? "TailRemote Viewer"
        webView.load(URLRequest(url: url))
        updateCapture()
    }

    func reload() {
        guard let host else { return }
        if webView.url == nil { connect(to: host) } else { webView.reload() }
    }

    // MARK: - 키보드

    var capsLockMode: CapsLockMode {
        get { router.capsLockMode }
        set {
            router.capsLockMode = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.capsLockKey)
        }
    }

    var hangulKey: HangulKey {
        get { router.hangulKey }
        set {
            router.hangulKey = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.hangulKeyKey)
        }
    }

    var toggleKey: ToggleKey {
        get { router.toggleKey }
        set {
            router.toggleKey = newValue
            UserDefaults.standard.set(newValue.saved, forKey: Self.toggleKeyKey)
            updateSubtitle()
        }
    }

    /// 누른 조합을 새 제어권 전환 키로 저장한다. ⌘Tab 같은 시스템 단축키도 받을 수 있다.
    func askForToggleKey() {
        guard window.attachedSheet == nil else { return }
        let field = NSTextField(labelWithString: toggleKey.label)
        field.font = .systemFont(ofSize: 24, weight: .medium)
        field.alignment = .center
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 36)

        let alert = NSAlert()
        alert.messageText = String(localized: "Press the New Shortcut")
        alert.informativeText = String(localized: "Use a function key, or a combination that includes ⌘, ⌃ or ⌥.")
        alert.accessoryView = field
        let save = alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        save.isEnabled = false

        var recorded: ToggleKey?
        recordToggleKey = { key in
            recorded = key
            field.stringValue = key.label
            save.isEnabled = true
            return true
        }
        present(alert) { [weak self] response in
            self?.recordToggleKey = nil
            if response == .alertFirstButtonReturn, let recorded { self?.toggleKey = recorded }
        }
    }

    func toggleCapture() { setReleasedByUser(!isReleasedByUser) }

    private func setReleasedByUser(_ released: Bool) {
        guard released != isReleasedByUser else { return }
        isReleasedByUser = released
        updateCapture()
        guard pageWantsKeys else { return }
        notice.show(released ? String(localized: "Keyboard: Local Computer") : String(localized: "Keyboard: Remote Computer"), in: webView)
    }

    /// 원격 화면이 로컬 컴퓨터의 키를 받을 수 있는 상태.
    private var canControlRemote: Bool {
        // 페이지가 자체 전체 화면으로 들어가면 웹 뷰가 다른 창으로 옮겨 간다.
        guard let viewerWindow = webView.window else { return false }
        return NSApp.isActive && viewerWindow.isKeyWindow && viewerWindow.attachedSheet == nil && pageWantsKeys
    }

    private func observeFocus() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(appBecameActive),
                           name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appResignedActive),
                           name: NSApplication.didResignActiveNotification, object: nil)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(updateCapture), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(viewerScreenChanged),
                           name: NSWindow.didEnterFullScreenNotification, object: window)
        center.addObserver(self, selector: #selector(viewerScreenChanged),
                           name: NSWindow.didChangeScreenNotification, object: window)

        // 탭이 놓친 키를 받는다. 권한이 없거나 다른 앱이 보안 입력을 켜 두면 탭에 키가 오지 않는다.
        let mask: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                self.send(self.router.useToggleKeyAsCommand())
                self.recaptureOnClick(event)
                return event
            }
            let isLocal = self.isReleasedByUser && self.canControlRemote
            // 탭이 보고 넘긴 키는 여기로 다시 온다. 두 번 처리하면 제어권이 두 번 바뀐다.
            if event.timestamp > self.lastTapTime, let cgEvent = event.cgEvent {
                self.diagnostics.fromApp += 1
                if self.route(cgEvent, cgEvent.type) { return nil }
            }
            guard isLocal else { return event }
            self.handleLocally(event)
            return nil
        }
        // 권한을 켜거나 다른 앱이 보안 입력을 켜는 것은 알림이 오지 않아서 직접 확인한다.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkTap()
        }
    }

    /// 웹 페이지가 받으면 원격으로 보내므로, 로컬 컴퓨터가 키보드를 쓸 때는 앱 메뉴에만 넘긴다.
    private func handleLocally(_ event: NSEvent) {
        guard event.type == .keyDown else { return }
        if event.keyCode == KeyTable.escape, webView.window !== window {
            webView.evaluateJavaScript("document.exitFullscreen()")
            return
        }
        // 편집 메뉴의 붙여넣기도 원격으로 가므로 뺀다.
        for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] where menu.identifier != AppDelegate.editMenu {
            if menu.performKeyEquivalent(with: event) { return }
        }
    }

    @objc private func appBecameActive() {
        setReleasedByUser(false)
        tap.start()
        updateCapture()
    }

    @objc private func appResignedActive() {
        tap.stop()
        updateCapture()
    }

    private func checkTap() {
        guard NSApp.isActive else { return }
        if !tap.isRunning, AXIsProcessTrusted() { tap.start() }
        updateSubtitle()
    }

    private func recaptureOnClick(_ event: NSEvent) {
        guard let window = webView.window, event.window === window,
              window.contentLayoutRect.contains(event.locationInWindow) else { return }
        setReleasedByUser(false)
    }

    @objc private func updateCapture() {
        let shouldCapture = canControlRemote && !isReleasedByUser
        if shouldCapture != router.isCapturing {
            shouldCapture ? captureWillStart() : captureDidEnd()
            send(router.setCapturing(shouldCapture))
        }
        updateSubtitle()
    }

    private func captureWillStart() {
        router.inputSourceKeys = InputSourceShortcut.currentKeyCodes()
        inputSourceBeforeCapture = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        // WebKit이 접속 암호 입력란 때문에 켠 보안 입력이 남아 있으면 탭이 키를 받지 못한다.
        if SecureInput.holder == getpid() { DisableSecureEventInput() }
    }

    /// Caps Lock으로 한/영을 바꾸는 설정은 탭보다 먼저 로컬 컴퓨터의 입력 소스를 바꾼다. 원래대로 돌려놓는다.
    private func captureDidEnd() {
        if let source = inputSourceBeforeCapture { TISSelectInputSource(source) }
        inputSourceBeforeCapture = nil
    }

    /// 키 이벤트를 처리하고, 로컬 컴퓨터에 넘기지 말아야 하면 true를 돌려준다.
    func route(_ event: CGEvent, _ type: CGEventType) -> Bool {
        let kind: KeyInput.Kind
        switch type {
        case .keyDown: kind = .down
        case .keyUp: kind = .up
        case .flagsChanged: kind = .flagsChanged
        default: return false
        }
        let input = KeyInput(
            kind: kind,
            keyCode: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags.rawValue,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        )
        if let recordToggleKey, kind == .down,
           let key = ToggleKey(keyCode: input.keyCode, modifiers: router.modifiers(input.flags)) {
            return recordToggleKey(key)
        }
        let decision = router.handle(input, canToggle: canControlRemote)
        diagnostics.record(decision.strokes)
        send(decision.strokes)
        if decision.togglesCapture, canControlRemote { toggleCapture() }
        return !decision.passToMac
    }

    func send(_ strokes: [KeyStroke]) {
        guard !strokes.isEmpty else { return }
        let payload = strokes.map { stroke -> [String: Any] in
            var fields: [String: Any] = [
                "code": stroke.code, "down": stroke.down, "repeat": stroke.isRepeat, "mods": stroke.modifiers.rawValue,
            ]
            fields["legacyCode"] = stroke.legacyCode
            return fields
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("sendKeys(\(json))", in: nil, in: scriptWorld) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { self.diagnostics.lastError = "\(error)" }
            guard case .success(let value) = result, value as? Bool == true else { return }
            // 페이지가 ⌘V 다음에 올 붙여넣기 이벤트를 기다린다.
            NSApp.sendAction(#selector(NSText.paste(_:)), to: self.webView, from: nil)
        }
    }

    /// 키가 원격으로 가지 않을 때 원인을 가릴 수 있는 상태. 평범한 글자 입력은 넣지 않는다.
    /// 개발자가 읽는 내용이라 번역하지 않는다.
    var diagnosticReport: String {
        let holder = SecureInput.holder.map { pid in
            "\(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?") (\(pid))"
        } ?? "none"
        return """
        TailRemote Viewer \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?"), \
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Accessibility: \(AXIsProcessTrusted()), event tap: \(tap.isRunning), secure input: \(holder)
        Capturing: \(router.isCapturing) (app active \(NSApp.isActive), \
        window key \(webView.window?.isKeyWindow == true), sheet \(webView.window?.attachedSheet != nil), \
        page \(pageWantsKeys), connected \(isConnected), released by user \(isReleasedByUser))
        Events received: tap \(diagnostics.fromTap), app \(diagnostics.fromApp)
        Shortcuts sent: \(diagnostics.recent.joined(separator: " | "))
        Last error: \(diagnostics.lastError ?? "none")
        """
    }

    private func updateSubtitle() {
        let text: String
        if webView.url == nil {
            text = ""
        } else if isReleasedByUser {
            text = String(localized: "Keyboard: Local Computer · Press \(toggleKey.label) to switch to remote")
        } else if !AXIsProcessTrusted() {
            text = String(localized: "Without Accessibility access, ⌘Tab, ⌘Space and similar shortcuts go to the local computer")
        } else if router.isCapturing {
            if let holder = SecureInput.holder, holder != getpid() {
                let name = NSRunningApplication(processIdentifier: holder)?.localizedName ?? String(localized: "Another app")
                text = String(localized: "\(name) has turned on secure input, so some shortcuts go to the local computer")
            } else {
                text = String(localized: "Keyboard: Remote Computer · Press \(toggleKey.label) to switch to local")
            }
        } else {
            text = ""
        }
        if window.subtitle != text { window.subtitle = text }
    }

    // MARK: - 해상도

    var matchesResolution: Bool {
        get { UserDefaults.standard.bool(forKey: Self.matchResolutionKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.matchResolutionKey)
            if newValue {
                matchResolution()
            } else if isConnected {
                callResolution("return await restoreResolution()") { _ in }
            }
        }
    }

    @objc private func viewerScreenChanged() { matchResolution() }

    /// 원격에 요청할 크기. 전체 화면에서는 노치 등을 뺀 실제 표시 영역을 먼저 쓴다.
    private func wantedSizes() -> [[String: Any]] {
        guard let screen = window.screen ?? NSScreen.main else { return [] }
        var sizes = [screen.frame.size]
        if window.styleMask.contains(.fullScreen), webView.bounds.size != sizes[0] {
            sizes.insert(webView.bounds.size, at: 0)
        }
        return sizes.map { size in
            // 영상 코덱은 짝수 크기만 받는다.
            ["width": Int(size.width) & ~1, "height": Int(size.height) & ~1, "scale": screen.backingScaleFactor]
        }
    }

    private func matchResolution() {
        guard isConnected, matchesResolution else { return }
        let sizes = wantedSizes()
        guard let first = sizes.first else { return }
        callResolution("return await matchResolution(sizes)", ["sizes": sizes]) { [weak self] value in
            guard let self, let reply = value as? [String: Any] else { return }
            switch reply["result"] as? String {
            case "needsVirtual": self.offerVirtualDisplay(first)
            case "unsupported": self.resolutionFailed(String(localized: "The remote display does not support the local computer’s resolution."))
            case "noDisplay": self.resolutionFailed(String(localized: "The remote computer has no display."))
            case "failed": self.resolutionFailed(reply["message"] as? String ?? "")
            default: break
            }
        }
    }

    private func offerVirtualDisplay(_ size: [String: Any]) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Use a virtual display?")
        let resolution = "\(size["width"]!) × \(size["height"]!)"
        alert.informativeText = String(localized: """
        The remote display does not support the local computer’s resolution (\(resolution)). \
        Adding a virtual display of this size to the remote computer lets you view it at the same resolution. \
        Windows on the original display stay there, and you can switch displays from the toolbar at the top.
        """)
        alert.addButton(withTitle: String(localized: "Use Virtual Display"))
        alert.addButton(withTitle: String(localized: "Keep Original Resolution"))
        present(alert) { [weak self] response in
            guard let self else { return }
            guard response == .alertFirstButtonReturn else {
                UserDefaults.standard.set(false, forKey: Self.matchResolutionKey)
                return
            }
            self.callResolution("return await useVirtualDisplay(size)", ["size": size]) { _ in }
        }
    }

    private func callResolution(_ body: String, _ arguments: [String: Any] = [:],
                                then: @escaping (Any?) -> Void) {
        webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: scriptWorld) { [weak self] result in
            switch result {
            case .success(let value): then(value)
            case .failure(let error):
                let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
                // 페이지를 옮기는 중이면 예외 설명 없이 끝난다. 새 페이지에서 다시 맞춘다.
                if let detail { self?.resolutionFailed(detail) }
            }
        }
    }

    private func resolutionFailed(_ message: String) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Could Not Change the Remote Resolution")
        alert.informativeText = message
        present(alert) { _ in }
    }

    /// 시트가 떠 있는 동안에는 키를 로컬 컴퓨터에서 쓴다.
    func present(_ alert: NSAlert, then: @escaping (NSApplication.ModalResponse) -> Void) {
        alert.beginSheetModal(for: window) { [weak self] response in
            then(response)
            DispatchQueue.main.async { self?.updateCapture() }
        }
        updateCapture()
    }
}

/// WKUserContentController가 컨트롤러를 붙잡아 두지 않게 한다.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    private weak var target: ViewerController?
    init(_ target: ViewerController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.pageStateChanged(message)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let target else { return replyHandler(nil, "closed") }
        target.clipboardRequested(message, reply: replyHandler)
    }
}

extension ViewerController {
    fileprivate func pageStateChanged(_ message: WKScriptMessage) {
        guard let state = message.body as? [String: Bool] else { return }
        let wasConnected = isConnected
        pageWantsKeys = state["wantsRemoteKeys"] ?? false
        isConnected = state["isConnected"] ?? false
        updateCapture()
        if isConnected, !wasConnected { matchResolution() }
    }

    /// 연결한 호스트의 페이지가 화면에 보이고 이 앱이 앞에 있을 때만 클립보드를 내준다.
    fileprivate func clipboardRequested(_ message: WKScriptMessage, reply: (Any?, String?) -> Void) {
        let origin = message.frameInfo.securityOrigin
        guard message.frameInfo.isMainFrame, let host, origin.host == host.host, origin.`protocol` == host.scheme,
              NSApp.isActive, let request = message.body as? [String: String] else {
            return reply(nil, "NotAllowedError")
        }
        let pasteboard = NSPasteboard.general
        switch request["action"] {
        case "read":
            // 암호 관리 앱은 복사한 암호에 이 형식을 붙인다.
            let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
            if pasteboard.types?.contains(concealed) == true { return reply("", nil) }
            reply(pasteboard.string(forType: .string) ?? "", nil)
        case "write":
            pasteboard.clearContents()
            pasteboard.setString(request["text"] ?? "", forType: .string)
            reply(true, nil)
        default:
            reply(nil, "NotSupportedError")
        }
    }
}

extension ViewerController: WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    // 다운로드로 끝나는 이동은 페이지를 바꾸지 않으므로, 새 페이지가 실제로 들어올 때만 초기화한다.
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        pageWantsKeys = false
        isConnected = false
        updateCapture()
    }

    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.download) }
        let isMainFrame = action.targetFrame?.isMainFrame ?? true
        if isMainFrame, let host, url.scheme?.hasPrefix("http") == true, !HostAddress.sameOrigin(url, host) {
            NSWorkspace.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let header = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isAttachment = header?.lowercased().hasPrefix("attachment") == true
        decisionHandler(isAttachment || !response.canShowMIMEType ? .download : .allow)
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                        withError error: Error) {
        let error = error as NSError
        // 취소했거나, 다운로드로 바뀌어 페이지 이동이 멈춘 경우다.
        if error.code == NSURLErrorCancelled || error.domain == "WebKitErrorDomain" { return }
        let alert = NSAlert()
        let name = host?.host ?? String(localized: "the host")
        alert.messageText = String(localized: "Could Not Connect to \(name)")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: String(localized: "Try Again"))
        alert.addButton(withTitle: String(localized: "Close"))
        present(alert) { [weak self] response in
            guard let self, let host = self.host, response == .alertFirstButtonReturn else { return }
            self.connect(to: host)
        }
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                        for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, url.scheme == "https" || url.scheme == "http" {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    public func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                        initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.beginSheetModal(for: window) { [weak self] response in
            completionHandler(response == .OK ? panel.urls : nil)
            DispatchQueue.main.async { self?.updateCapture() }
        }
        updateCapture()
    }

    public func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    public func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                         suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = suggestedFilename as NSString
        var target = folder.appendingPathComponent(suggestedFilename)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            let numbered = "\(name.deletingPathExtension) \(number)"
            target = folder.appendingPathComponent(numbered)
            if !name.pathExtension.isEmpty { target.appendPathExtension(name.pathExtension) }
            number += 1
        }
        completionHandler(target)
    }

    public func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Could Not Download the File")
        alert.informativeText = error.localizedDescription
        present(alert) { _ in }
    }
}

private struct KeyDiagnostics {
    var fromTap = 0
    var fromApp = 0
    var recent: [String] = []
    var lastError: String?

    /// 암호 같은 입력이 남지 않도록 ⌘ ⌃ ⌥가 들어간 키, 조합 키 자체, 한/영 전환만 남긴다.
    mutating func record(_ strokes: [KeyStroke]) {
        let modifierCodes = Set(KeyTable.modifiers.values.map(\.code))
        for stroke in strokes where !stroke.isRepeat {
            guard modifierCodes.contains(stroke.code) || stroke.code == KeyStroke.hangul
                || !stroke.modifiers.isDisjoint(with: [.command, .control, .option]) else { continue }
            recent.append("\(stroke.down ? "↓" : "↑")\(stroke.code) \(stroke.modifiers.rawValue)")
        }
        recent = recent.suffix(30)
    }
}

enum SecureInput {
    /// 보안 입력을 켜 둔 프로세스. 켜져 있지 않으면 nil.
    static var holder: pid_t? {
        guard IsSecureEventInputEnabled(),
              let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
        return (session["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value
    }
}
