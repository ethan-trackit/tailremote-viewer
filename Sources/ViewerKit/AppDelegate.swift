import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    /// 앱 메뉴에 넣을 업데이트 항목. 업데이트는 실행 파일 쪽에서 맡는다.
    public var updateItem: NSMenuItem?
    lazy var viewer = ViewerController()
    static let editMenu = NSUserInterfaceItemIdentifier("edit")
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
        alert.messageText = String(localized: "Connect to a Host")
        alert.informativeText = String(localized: "Enter the address shown in the TailRemote app. You can leave out https:// and :7443.")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Connect"))
        alert.addButton(withTitle: String(localized: "Cancel"))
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
        func add(_ title: String.LocalizationValue, _ items: [NSMenuItem], id: NSUserInterfaceItemIdentifier? = nil) {
            let menu = NSMenu(title: String(localized: title))
            menu.identifier = id
            menu.items = items
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        func item(_ title: String.LocalizationValue, _ action: Selector?, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }

        add("TaleRemote Viewer", [
            item("About TaleRemote Viewer", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
        ] + [updateItem].compactMap { $0 } + [
            .separator(),
            item("Hide TaleRemote Viewer", #selector(NSApplication.hide(_:)), "h"),
            item("Quit TaleRemote Viewer", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("Connect", [
            item("Connect to Host…", #selector(askForHost), "o", target: self),
            item("Reload", #selector(reload), "r", target: self),
        ])
        add("Edit", [
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ], id: Self.editMenu)
        let capsLock = item("Caps Lock Key", nil)
        capsLock.submenu = NSMenu()
        for mode in CapsLockMode.allCases {
            let choice = item(mode.title, #selector(chooseCapsLock), target: self)
            choice.representedObject = mode.rawValue
            capsLock.submenu?.addItem(choice)
        }
        add("Keyboard", [
            item("Send Keyboard to Remote Computer (Right ⌘)", #selector(toggleCapture), target: self),
            capsLock,
            .separator(),
            item("Open Accessibility Settings…", #selector(openAccessibilitySettings), target: self),
            item("Copy Keyboard Diagnostics", #selector(copyDiagnostics), target: self),
        ])
        add("View", [
            item("Match Remote Resolution to Local Computer", #selector(toggleResolution), target: self),
            .separator(),
            item("Toggle Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.control, .command]),
        ])
        add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        return main
    }
}
