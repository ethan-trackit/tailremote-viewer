import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    /// 앱 메뉴에 넣을 업데이트 항목. 업데이트는 실행 파일 쪽에서 맡는다.
    public var updateItem: NSMenuItem?
    lazy var viewer = ViewerController()
    private static let recentHostsKey = "recentHosts"

    private var recentHosts: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.recentHostsKey) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.prefix(10)), forKey: Self.recentHostsKey) }
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        viewer.show()
        NSApp.activate(ignoringOtherApps: true)
        if let last = recentHosts.first.flatMap(HostAddress.parse) {
            connect(to: last)
        } else {
            askForHost(nil)
        }
    }

    private func connect(to url: URL) {
        viewer.connect(to: url)
        // 권한이 없으면 macOS가 시스템 설정을 여는 안내 창을 띄운다.
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: - 메뉴 동작

    @objc private func askForHost(_ sender: Any?) {
        guard viewer.window.attachedSheet == nil else { return }
        let field = NSComboBox(frame: NSRect(x: 0, y: 0, width: 340, height: 26))
        field.addItems(withObjectValues: recentHosts)
        field.stringValue = recentHosts.first ?? ""
        field.placeholderString = "my-mac.tailnet.ts.net"
        field.completes = true

        let alert = NSAlert()
        alert.messageText = "연결할 호스트"
        alert.informativeText = "TailRemote 앱에 표시된 주소를 입력하세요. https:// 와 :7443은 생략할 수 있습니다."
        alert.accessoryView = field
        alert.addButton(withTitle: "연결")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = field
        viewer.present(alert) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            guard let url = HostAddress.parse(field.stringValue) else {
                DispatchQueue.main.async { self.askForHost(nil) }
                return
            }
            let saved = HostAddress.withoutSecrets(url)
            self.recentHosts = [saved] + self.recentHosts.filter { $0 != saved }
            self.connect(to: url)
        }
    }

    @objc private func reload(_ sender: Any?) { viewer.reload() }
    @objc private func toggleCapture(_ sender: Any?) { viewer.toggleCapture() }
    @objc private func toggleResolution(_ sender: Any?) { viewer.matchesResolution.toggle() }

    @objc private func chooseCapsLock(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = CapsLockMode(rawValue: raw) else { return }
        viewer.capsLockMode = mode
    }

    @objc private func copyDiagnostics(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(viewer.diagnosticReport, forType: .string)
    }

    @objc private func openAccessibilitySettings(_ sender: Any?) {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleCapture): item.state = viewer.router.isCapturing ? .on : .off
        case #selector(toggleResolution): item.state = viewer.matchesResolution ? .on : .off
        case #selector(chooseCapsLock):
            item.state = item.representedObject as? String == viewer.capsLockMode.rawValue ? .on : .off
        case #selector(reload): return viewer.host != nil
        default: break
        }
        return true
    }

    func makeMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            menu.items = items
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }

        add("TaleRemote Viewer", [
            item("TaleRemote Viewer에 관하여", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        ] + [updateItem].compactMap { $0 } + [
            .separator(),
            item("가리기", #selector(NSApplication.hide(_:)), "h"),
            item("종료", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("연결", [
            item("호스트에 연결…", #selector(askForHost), "o", target: self),
            item("다시 불러오기", #selector(reload), "r", target: self),
        ])
        add("편집", [
            item("오려두기", #selector(NSText.cut(_:)), "x"),
            item("복사하기", #selector(NSText.copy(_:)), "c"),
            item("붙여넣기", #selector(NSText.paste(_:)), "v"),
            item("모두 선택", #selector(NSText.selectAll(_:)), "a"),
        ])
        let capsLock = NSMenuItem(title: "Caps Lock 키", action: nil, keyEquivalent: "")
        capsLock.submenu = NSMenu()
        for mode in CapsLockMode.allCases {
            let choice = item(mode.title, #selector(chooseCapsLock), target: self)
            choice.representedObject = mode.rawValue
            capsLock.submenu?.addItem(choice)
        }
        add("키보드", [
            item("키보드를 원격 컴퓨터로 보내기 (오른쪽 ⌘)", #selector(toggleCapture), target: self),
            capsLock,
            .separator(),
            item("손쉬운 사용 설정 열기…", #selector(openAccessibilitySettings), target: self),
            item("키보드 진단 정보 복사", #selector(copyDiagnostics), target: self),
        ])
        add("보기", [
            item("원격 해상도를 로컬 컴퓨터에 맞추기", #selector(toggleResolution), target: self),
            .separator(),
            item("전체 화면", #selector(NSWindow.toggleFullScreen(_:)), "f", [.control, .command]),
        ])
        add("윈도우", [
            item("최소화", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("닫기", #selector(NSWindow.performClose(_:)), "w"),
        ])
        return main
    }
}
