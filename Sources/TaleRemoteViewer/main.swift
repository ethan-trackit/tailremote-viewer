import AppKit
import Sparkle
import ViewerKit

let delegate = AppDelegate()
// 새 버전을 뒤에서 내려받아 두었다가 앱을 종료할 때 설치한다. 주기와 주소는 Info.plist에 있다.
let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
let updateItem = NSMenuItem(
    title: String(localized: "Check for Updates…"), action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
updateItem.target = updater
delegate.updateItem = updateItem
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
