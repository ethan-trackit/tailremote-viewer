import AppKit

/// WindowServer가 ⌘Tab 같은 시스템 단축키를 처리하기 전에 키 이벤트를 받는다.
/// 손쉬운 사용 권한이 있어야 만들어진다.
///
/// 콜백은 메인 스레드에서 돈다. 앱이 멈추면 macOS가 응답 없는 탭을 꺼서 키보드가 로컬 컴퓨터로 돌아온다.
final class KeyboardTap {
    /// true를 돌려주면 로컬 컴퓨터에 이벤트를 넘기지 않는다.
    private let handler: (CGEvent, CGEventType) -> Bool
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    init(handler: @escaping (CGEvent, CGEventType) -> Bool) {
        self.handler = handler
    }

    deinit { stop() }

    var isRunning: Bool {
        guard let port else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }

    /// 새로 만든 탭은 다른 앱의 탭보다 앞에 놓인다. 그래서 앱이 앞으로 나올 때마다 다시 만든다.
    func start() {
        stop()
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                let tap = Unmanaged<KeyboardTap>.fromOpaque(context!).takeUnretainedValue()
                return tap.receive(event, type) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        self.port = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(port)
        self.port = nil
        source = nil
    }

    private func receive(_ event: CGEvent, _ type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        return handler(event, type)
    }
}
