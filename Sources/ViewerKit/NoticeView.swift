import AppKit

/// 원격 화면 가운데에 잠깐 띄우는 안내. 제목 줄이 없는 전체 화면에서도 보인다.
final class NoticeView: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "")
    private var hideTimer: Timer?

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        layer?.cornerRadius = 14
        label.font = .systemFont(ofSize: 20, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func show(_ text: String, in view: NSView) {
        label.stringValue = text
        if superview !== view {
            view.addSubview(self)
            NSLayoutConstraint.activate([
                centerXAnchor.constraint(equalTo: view.centerXAnchor),
                centerYAnchor.constraint(equalTo: view.centerYAnchor),
            ])
        }
        hideTimer?.invalidate()
        hideTimer = .scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            self?.removeFromSuperview()
        }
    }
}
