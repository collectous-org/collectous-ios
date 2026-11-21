import UIKit
import SwiftUI

// MARK: - Masking

private let maskedViews = NSHashTable<UIView>.weakObjects()

public extension UIView {
    /// Hide this view from Collectous screenshots (it stays visible to the user).
    var collectousMasked: Bool {
        get { maskedViews.contains(self) }
        set { newValue ? maskedViews.add(self) : maskedViews.remove(self) }
    }
}

@available(iOS 13.0, *)
private struct MaskMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        v.collectousMasked = true
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

@available(iOS 13.0, *)
public extension View {
    /// Hide this view from Collectous screenshots (it stays visible to the user).
    func collectousMasked() -> some View { background(MaskMarker()) }
}

// MARK: - Screenshot

enum Screenshot {
    // ★ تُرسم الشاشةُ قبل فتح النموذج: بعده تكون صورةَ النموذج لا الشاشةِ التي فيها المشكلة.
    static func capture(_ window: UIWindow) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, window.screen.scale)
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { ctx in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            UIColor.black.setFill()
            for v in maskedViews.allObjects where v.window === window && !v.isHidden {
                ctx.fill(v.convert(v.bounds, to: window))
            }
        }
        return image.pngData()
    }
}

// MARK: - Shake

extension UIWindow {
    // UIResponder.motionEnded هو @objc، فيجوز تجاوزُه من امتداد. لا يمسّ نوافذ التطبيق
    // إلا حين يكون .shake مطلوباً والمشروعُ مفعّلاً.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake, Shake.active { Collectous.show() }
        super.motionEnded(motion, with: event)
    }
}

enum Shake {
    static var active: Bool { Collectous.invocations.contains(.shake) && Collectous.enabled }
    static func installIfNeeded() {}
}

// MARK: - Floating button

enum FloatingButton {
    /// A pass-through window above the app that only catches touches on the button.
    final class Window: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let hit = super.hitTest(point, with: event)
            return hit === rootViewController?.view ? nil : hit
        }
    }

    private static var window: Window?

    static func sync() {
        let show = Collectous.enabled && Collectous.invocations.contains(.floatingButton)
        guard show else { window?.isHidden = true; window = nil; return }
        guard window == nil, let host = Collectous.keyWindow() else { return }
        let w: Window
        if #available(iOS 13.0, *), let scene = host.windowScene { w = Window(windowScene: scene) } else { w = Window(frame: host.bounds) }
        w.frame = host.bounds
        w.windowLevel = .alert - 1
        w.backgroundColor = .clear
        let root = UIViewController()
        root.view.backgroundColor = .clear
        w.rootViewController = root

        let b = UIButton(type: .system)
        b.backgroundColor = Collectous.brandColor
        b.tintColor = .white
        b.setTitle("!", for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 26, weight: .bold)
        b.layer.cornerRadius = 27
        b.layer.shadowOpacity = 0.25
        b.layer.shadowRadius = 6
        b.layer.shadowOffset = CGSize(width: 0, height: 3)
        b.accessibilityLabel = Collectous.strings.open
        b.addAction { Collectous.show() }
        b.translatesAutoresizingMaskIntoConstraints = false
        root.view.addSubview(b)

        let pos = Collectous.widget["position"] as? String ?? "auto"
        let rtl = UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft
        let left = pos == "bottom-left" || (pos == "auto" && rtl)
        let guide = root.view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            b.widthAnchor.constraint(equalToConstant: 54),
            b.heightAnchor.constraint(equalToConstant: 54),
            b.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -20),
            left ? b.leftAnchor.constraint(equalTo: guide.leftAnchor, constant: 18)
                 : b.rightAnchor.constraint(equalTo: guide.rightAnchor, constant: -18),
        ])
        w.isHidden = false
        window = w
    }
}

private final class ClosureTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}

private var targetKey: UInt8 = 0

extension UIControl {
    func addAction(_ action: @escaping () -> Void) {
        let t = ClosureTarget(action)
        objc_setAssociatedObject(self, &targetKey, t, .OBJC_ASSOCIATION_RETAIN)
        addTarget(t, action: #selector(ClosureTarget.run), for: .touchUpInside)
    }
}

// MARK: - Form

final class ReportViewController: UIViewController {
    private let screenshot: Data?
    private var type: ReportType
    private let s = Collectous.strings
    private let segmented = UISegmentedControl()
    private let message = UITextView()
    private let email = UITextField()
    private let attach = UISwitch()
    private let errorLabel = UILabel()
    private lazy var sendButton = UIBarButtonItem(title: s.send, style: .done, target: self, action: #selector(send))

    init(type: ReportType, screenshot: Data?) {
        self.type = type
        self.screenshot = screenshot
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = s.title
        view.backgroundColor = .systemBackground
        view.semanticContentAttribute = s.rtl ? .forceRightToLeft : .forceLeftToRight
        view.tintColor = Collectous.brandColor
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = sendButton

        segmented.insertSegment(withTitle: s.bug, at: 0, animated: false)
        segmented.insertSegment(withTitle: s.idea, at: 1, animated: false)
        segmented.selectedSegmentIndex = type == .idea ? 1 : 0
        segmented.addTarget(self, action: #selector(typeChanged), for: .valueChanged)

        message.font = .preferredFont(forTextStyle: .body)
        message.layer.borderColor = UIColor.separator.cgColor
        message.layer.borderWidth = 1
        message.layer.cornerRadius = 10
        message.textAlignment = s.rtl ? .right : .left
        message.heightAnchor.constraint(equalToConstant: 130).isActive = true

        email.placeholder = s.email
        email.keyboardType = .emailAddress
        email.autocapitalizationType = .none
        email.borderStyle = .roundedRect
        email.text = Collectous.userEmail
        email.textAlignment = s.rtl ? .right : .left

        errorLabel.textColor = .systemRed
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true

        let stack = UIStackView(arrangedSubviews: [segmented, hint(), message, email])
        if let png = screenshot, let img = UIImage(data: png) {
            let iv = UIImageView(image: img)
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.layer.cornerRadius = 8
            iv.widthAnchor.constraint(equalToConstant: 44).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 68).isActive = true
            let label = UILabel()
            label.text = s.attach
            attach.isOn = true
            let row = UIStackView(arrangedSubviews: [iv, label, attach])
            row.spacing = 10
            row.alignment = .center
            stack.addArrangedSubview(row)
        }
        stack.addArrangedSubview(errorLabel)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: g.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -18),
        ])
        message.becomeFirstResponder()
    }

    private lazy var hintLabel = UILabel()
    private func hint() -> UILabel {
        hintLabel.text = type == .idea ? s.ideaHint : s.bugHint
        hintLabel.textColor = .secondaryLabel
        hintLabel.numberOfLines = 0
        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        return hintLabel
    }

    @objc private func typeChanged() {
        type = segmented.selectedSegmentIndex == 1 ? .idea : .bug
        hintLabel.text = type == .idea ? s.ideaHint : s.bugHint
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true { Collectous.formOpen = false }
    }

    @objc private func close() {
        Collectous.formOpen = false
        dismiss(animated: true)
    }

    @objc private func send() {
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { show(error: s.emptyMessage); return }
        sendButton.isEnabled = false
        errorLabel.isHidden = true
        Collectous.send(type: type, message: text, email: email.text?.trimmingCharacters(in: .whitespaces),
                        screenshot: attach.isOn ? screenshot : nil) { [weak self] ok, code in
            guard let self = self else { return }
            if ok {
                self.title = self.s.thanks
                self.view.subviews.forEach { $0.isHidden = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.close() }
            } else {
                self.sendButton.isEnabled = true
                self.show(error: self.s.failed(code))
            }
        }
    }

    private func show(error: String) {
        errorLabel.text = error
        errorLabel.isHidden = false
    }
}

// MARK: - Strings

struct Strings {
    let rtl: Bool
    let title, bug, idea, bugHint, ideaHint, email, attach, send, thanks, emptyMessage, open, generic: String
    let reasons: [String: String]
    func failed(_ code: String?) -> String { code.flatMap { reasons[$0] } ?? generic }

    static let ar = Strings(rtl: true, title: "أرسل لنا ملاحظتك", bug: "مشكلة", idea: "اقتراح",
                            bugHint: "ماذا حدث؟ وماذا كنت تتوقّع أن يحدث؟", ideaHint: "ما الذي تقترحه؟",
                            email: "بريدك (اختياري) — لنخبرك عند الحلّ", attach: "إرفاق لقطة الشاشة", send: "إرسال",
                            thanks: "شكراً! وصلنا بلاغك", emptyMessage: "اكتب وصفاً قصيراً أولاً", open: "أبلغ عن مشكلة",
                            generic: "تعذّر الإرسال — حاول مجدداً",
                            reasons: ["network": "لا اتصال بالإنترنت — حاول مجدداً", "too_many_reports": "أرسلت بلاغات كثيرة — انتظر قليلاً"])
    static let en = Strings(rtl: false, title: "Send us feedback", bug: "Bug", idea: "Idea",
                            bugHint: "What happened? What did you expect?", ideaHint: "What would you suggest?",
                            email: "Your email (optional) — we'll tell you when it's fixed", attach: "Attach screenshot", send: "Send",
                            thanks: "Thanks! We got your report", emptyMessage: "Write a short description first", open: "Report a problem",
                            generic: "Couldn't send — please try again",
                            reasons: ["network": "No internet connection — try again", "too_many_reports": "Too many reports — wait a moment"])
    static func of(_ locale: Locale) -> Strings { locale.identifier.hasPrefix("ar") ? ar : en }
}
