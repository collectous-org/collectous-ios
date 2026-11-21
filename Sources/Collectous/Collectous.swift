import UIKit

/// How the report form can be opened.
public enum Invocation: Hashable {
    /// Shaking the device opens the form.
    case shake
    /// The floating button in the corner of the screen.
    case floatingButton
}

/// The kind of report.
public enum ReportType: String {
    case bug, idea
}

/// Collectous — in-app bug reports and feedback.
///
/// ```swift
/// Collectous.start(apiKey: "pk_live_…", invocations: [.shake, .floatingButton])
/// ```
public enum Collectous {
    public static let version = "1.0.0"

    static var apiKey = ""
    static var apiBase = "https://api.collectous.com"
    static var invocations: Set<Invocation> = [.floatingButton]
    static var locale: Locale?
    static var config: [String: Any]?
    static var userId: String?
    static var userEmail: String?
    static var userName: String?
    static var metadata: [String: Any] = [:]
    static var logs: [[String: Any]] = []
    static var formOpen = false
    private static let lock = NSLock()

    /// Current screen name shown in reports. Defaults to the top view controller's class name.
    public static var screenName: String?

    static var enabled: Bool { (config?["enabled"] as? Bool) == true }
    static var widget: [String: Any] { config?["widget"] as? [String: Any] ?? [:] }

    /// Start the SDK. `apiKey` is the project's **public** key (`pk_live_…`).
    /// Add the app's Bundle Identifier to the project's allowed domains in the dashboard.
    public static func start(
        apiKey: String,
        invocations: Set<Invocation> = [.floatingButton],
        locale: Locale? = nil,
        apiBase: String = "https://api.collectous.com"
    ) {
        precondition(apiKey.hasPrefix("pk_live_"), "Collectous: use the public key (pk_live_…), never the secret key")
        self.apiKey = apiKey
        self.apiBase = apiBase.hasSuffix("/") ? String(apiBase.dropLast()) : apiBase
        self.invocations = invocations
        self.locale = locale
        refreshConfig()
    }

    /// Open the report form from your own button.
    public static func show(_ type: ReportType = .bug) {
        DispatchQueue.main.async {
            guard enabled else { NSLog("Collectous disabled: \(config?["reason"] ?? "not started")"); return }
            guard !formOpen, let window = keyWindow(), let top = topViewController(window.rootViewController) else { return }
            formOpen = true
            let shot = Screenshot.capture(window)
            let form = ReportViewController(type: type, screenshot: shot)
            let nav = UINavigationController(rootViewController: form)
            nav.modalPresentationStyle = .formSheet
            top.present(nav, animated: true)
        }
    }

    public static func identify(id: String? = nil, email: String? = nil, name: String? = nil) {
        userId = id; userEmail = email; userName = name
    }

    public static func setMetadata(_ data: [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        metadata.merge(data) { _, new in new }
    }

    /// Forget the user and metadata (call on sign-out).
    public static func reset() {
        userId = nil; userEmail = nil; userName = nil
        lock.lock(); metadata.removeAll(); lock.unlock()
    }

    /// Add a line to the log that ships with the next report (last 50 kept).
    public static func log(_ message: String, level: String = "log") {
        lock.lock(); defer { lock.unlock() }
        logs.append(["level": level, "message": String(message.prefix(1000)), "time": ISO8601DateFormatter().string(from: Date())])
        if logs.count > 50 { logs.removeFirst(logs.count - 50) }
    }

    static func refreshConfig() {
        var comps = URLComponents(string: "\(apiBase)/v1/init.php")!
        comps.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        var req = URLRequest(url: comps.url!, timeoutInterval: 10)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                config = j ?? ["enabled": false, "reason": "network"]
                if !enabled {
                    NSLog("Collectous disabled: \(config?["reason"] ?? "") — add \"\(Bundle.main.bundleIdentifier ?? "")\" to the project's allowed domains")
                }
                FloatingButton.sync()
                Shake.installIfNeeded()
            }
        }.resume()
    }

    static var headers: [String: String] {
        ["X-Collectous-App": Bundle.main.bundleIdentifier ?? "", "X-Collectous-SDK": "ios/\(version)"]
    }

    static var strings: Strings { Strings.of(locale ?? Locale.current) }

    static var brandColor: UIColor {
        let hex = (widget["color"] as? String ?? "#6B4EE6").replacingOccurrences(of: "#", with: "")
        var v: UInt64 = 0x6B4EE6
        Scanner(string: hex).scanHexInt64(&v)
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Sends a report; `done` runs on the main thread with (ok, errorCode).
    static func send(type: ReportType, message: String, email: String?, screenshot: Data?, done: @escaping (Bool, String?) -> Void) {
        let info = Bundle.main.infoDictionary ?? [:]
        let appName = info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? ""
        let screenNow = screenName ?? keyWindow().flatMap { topViewController($0.rootViewController) }.map { String(describing: Swift.type(of: $0)) } ?? ""
        let size = UIScreen.main.bounds.size
        lock.lock()
        let logsJSON = (try? JSONSerialization.data(withJSONObject: logs)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let metaJSON = (try? JSONSerialization.data(withJSONObject: metadata.mapValues { v -> Any in
            (v is NSNumber || v is String) ? v : "\(v)"
        })).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        lock.unlock()
        var fields: [(String, String)] = [
            ("key", apiKey), ("type", type.rawValue), ("message", message),
            ("page_url", "app://\(Bundle.main.bundleIdentifier ?? "")/\(screenNow)"), ("page_title", screenNow),
            ("browser", "\(appName) \(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"),
            ("os", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"),
            ("device", deviceModel()),
            ("viewport", "\(Int(size.width))x\(Int(size.height))"),
            ("locale", (locale ?? Locale.current).identifier.replacingOccurrences(of: "_", with: "-")),
            ("timezone", TimeZone.current.identifier),
            ("console", logsJSON), ("network", "[]"), ("metadata", metaJSON),
        ]
        if let e = (email?.isEmpty == false ? email : userEmail) { fields.append(("email", e)) }
        if let n = userName { fields.append(("name", n)) }
        if let i = userId { fields.append(("ext_id", i)) }

        let boundary = "collectous-\(UUID().uuidString)"
        var body = Data()
        for (k, v) in fields {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!)
        }
        if let png = screenshot {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"screenshot\"; filename=\"screenshot.png\"\r\nContent-Type: image/png\r\n\r\n".data(using: .utf8)!)
            body.append(png)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: URL(string: "\(apiBase)/v1/report.php")!, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        URLSession.shared.uploadTask(with: req, from: body) { data, _, _ in
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let ok = (j?["status"] as? String) == "success"
            DispatchQueue.main.async { done(ok, ok ? nil : (j?["message"] as? String ?? "network")) }
        }.resume()
    }

    static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .filter { !($0 is FloatingButton.Window) }
        return windows.first { $0.isKeyWindow } ?? windows.first
    }

    static func topViewController(_ vc: UIViewController?) -> UIViewController? {
        if let nav = vc as? UINavigationController { return topViewController(nav.visibleViewController) }
        if let tab = vc as? UITabBarController { return topViewController(tab.selectedViewController) }
        if let presented = vc?.presentedViewController { return topViewController(presented) }
        return vc
    }

    private static func deviceModel() -> String {
        var sys = utsname()
        uname(&sys)
        return withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }
}
