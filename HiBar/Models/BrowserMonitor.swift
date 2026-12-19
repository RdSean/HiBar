import Foundation
import AppKit
import Carbon

/// 支持读取当前网址的浏览器。Chromium 系用 `active tab`，Safari 系用 `current tab`。
enum BrowserType: String, CaseIterable {
    case safari = "com.apple.Safari"
    case safariPreview = "com.apple.SafariTechnologyPreview"
    case orion = "com.kagi.kagimacOS"
    case chrome = "com.google.Chrome"
    case chromeBeta = "com.google.Chrome.beta"
    case chromeDev = "com.google.Chrome.dev"
    case chromeCanary = "com.google.Chrome.canary"
    case chromium = "org.chromium.Chromium"
    case edge = "com.microsoft.edgemac"
    case edgeBeta = "com.microsoft.edgemac.Beta"
    case edgeDev = "com.microsoft.edgemac.Dev"
    case brave = "com.brave.Browser"
    case vivaldi = "com.vivaldi.Vivaldi"
    case opera = "com.operasoftware.Opera"
    case arc = "company.thebrowser.Browser"
    case dia = "company.thebrowser.dia"
    case unknown

    static func from(bundleId: String) -> BrowserType {
        BrowserType(rawValue: bundleId) ?? .unknown
    }

    static var allBundleIds: Set<String> {
        Set(allCases.filter { $0 != .unknown }.map(\.rawValue))
    }

    var isSafariFamily: Bool { self == .safari || self == .safariPreview || self == .orion }

    var displayName: String {
        switch self {
        case .safari: return "Safari"
        case .safariPreview: return "Safari Technology Preview"
        case .orion: return "Orion"
        case .chrome: return "Google Chrome"
        case .chromeBeta: return "Chrome Beta"
        case .chromeDev: return "Chrome Dev"
        case .chromeCanary: return "Chrome Canary"
        case .chromium: return "Chromium"
        case .edge: return "Microsoft Edge"
        case .edgeBeta: return "Edge Beta"
        case .edgeDev: return "Edge Dev"
        case .brave: return "Brave"
        case .vivaldi: return "Vivaldi"
        case .opera: return "Opera"
        case .arc: return "Arc"
        case .dia: return "Dia"
        case .unknown: return "—"
        }
    }

    fileprivate var scriptSource: String? {
        guard self != .unknown else { return nil }
        let tab = isSafariFamily ? "current tab" : "active tab"
        return """
        tell application id "\(rawValue)"
            if (count of windows) > 0 then
                return URL of \(tab) of front window
            end if
        end tell
        """
    }
}

/// 自动化（Apple Events）授权状态
enum AutomationPermission: Equatable {
    case granted
    case denied
    case notDetermined
    case notRunning
    case unknown(OSStatus)
}

/// 浏览器当前网址采集。
///
/// v1 在统计主循环里每秒同步执行 AppleScript（主线程），且 Info.plist 缺少 NSAppleEventsUsageDescription，
/// 系统直接拒绝、不弹授权框，所以网站统计从未生效。v2：
/// - 后台串行队列每 2 秒只对「前台浏览器」取一次网址并缓存，统计主循环只读缓存；
/// - 编译好的脚本按浏览器复用；
/// - 用 AEDeterminePermissionToAutomateTarget 检测 / 申请授权。
final class BrowserMonitor {
    static let shared = BrowserMonitor()

    private let queue = DispatchQueue(label: "com.1more.HiBar.browser-url", qos: .utility)
    private let lock = NSLock()
    private var cache: [String: (url: String, at: Date)] = [:]
    private var scripts: [String: NSAppleScript] = [:]
    private var timer: Timer?
    private var inFlight = false
    /// 被拒绝授权的浏览器不再反复尝试（直到用户在设置页重新检测）
    private var deniedBundleIds = Set<String>()

    private init() {}

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.sampleFrontmost()
        }
        sampleFrontmost()
    }

    /// 最近一次取到的网址（超过 maxAge 视为过期）
    func currentURL(for bundleId: String, maxAge: TimeInterval = 6) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let entry = cache[bundleId], Date().timeIntervalSince(entry.at) <= maxAge else { return nil }
        return entry.url
    }

    private func sampleFrontmost() {
        guard let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              BrowserType.from(bundleId: bid) != .unknown,
              !deniedBundleIds.contains(bid) else { return }
        lock.lock()
        if inFlight { lock.unlock(); return }
        inFlight = true
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            let url = self.fetchURL(bundleId: bid)
            self.lock.lock()
            self.inFlight = false
            if let url, !url.isEmpty { self.cache[bid] = (url, Date()) }
            self.lock.unlock()
        }
    }

    /// 只在后台队列调用
    private func fetchURL(bundleId: String) -> String? {
        let browser = BrowserType.from(bundleId: bundleId)
        guard let source = browser.scriptSource else { return nil }
        let script: NSAppleScript
        if let cached = scripts[bundleId] {
            script = cached
        } else {
            guard let s = NSAppleScript(source: source) else { return nil }
            var compileError: NSDictionary?
            s.compileAndReturnError(&compileError)
            scripts[bundleId] = s
            script = s
        }
        var error: NSDictionary?
        let output = script.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                // 未授权：不再反复尝试
                DispatchQueue.main.async { self.deniedBundleIds.insert(bundleId) }
            }
            return nil
        }
        return output.stringValue
    }

    // MARK: - 兼容 v1 的同步接口（仅供旧调用，内部读缓存）

    static func getActiveURL(for browser: BrowserType) -> String? {
        shared.currentURL(for: browser.rawValue)
    }

    // MARK: - 授权

    /// 检测（ask = true 时会弹系统授权框，会阻塞直到用户选择，请在后台线程调用）
    func automationPermission(for bundleId: String, ask: Bool) -> AutomationPermission {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == bundleId }) else {
            return .notRunning
        }
        var target = AEAddressDesc()
        let status: OSStatus = bundleId.withCString { ptr -> OSStatus in
            let createErr = AECreateDesc(DescType(typeApplicationBundleID), ptr, strlen(ptr), &target)
            guard createErr == noErr else { return OSStatus(createErr) }
            defer { AEDisposeDesc(&target) }
            return AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        }
        switch status {
        case noErr:
            DispatchQueue.main.async { self.deniedBundleIds.remove(bundleId) }
            return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        case OSStatus(procNotFound): return .notRunning
        default: return .unknown(status)
        }
    }

    /// 当前正在运行的受支持浏览器
    var runningBrowsers: [BrowserType] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return BrowserType.allCases.filter { $0 != .unknown && running.contains($0.rawValue) }
    }

    /// v1 设置页用：true 已授权 / false 被拒绝 / nil 不确定
    static func checkAutomationAccess(for browser: BrowserType) -> Bool? {
        switch shared.automationPermission(for: browser.rawValue, ask: false) {
        case .granted: return true
        case .denied: return false
        default: return nil
        }
    }
}
