import AppKit
import WebKit

@MainActor
final class DesktopPetView: NSView {
    static let defaultPreferredSize = DesktopPetSize.defaultValue.nsSize
    private static let requiredReactionSVGNames = [
        "clawd-react-left.svg",
        "clawd-react-right.svg",
        "clawd-react-double.svg",
        "clawd-react-drag.svg"
    ]

    var onFocusSession: (() -> Void)?
    var onPauseCursorPolling: (() -> Void)?
    var onResumeCursorPolling: (() -> Void)?
    var onShowContextMenu: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onBeginNativeDrag: (() -> Void)?
    var onEndNativeDrag: (() -> Void)?
    var onDebugLog: ((String) -> Void)?

    private var hasCreatedWebView = false

    private lazy var webView: WKWebView = {
        hasCreatedWebView = true
        let userContentController = WKUserContentController()
        userContentController.add(scriptBridge, name: "desktopPet")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        webView.translatesAutoresizingMaskIntoConstraints = false
        return webView
    }()

    /// 彻底释放 WKWebView 与 scriptMessageHandler 循环引用，确保 WebKit 子进程退出、无残留 CPU/内存占用
    func teardown() {
        guard hasCreatedWebView else { return }
        hasLoadedRenderer = false
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "desktopPet")
        webView.removeFromSuperview()
        webView.loadHTMLString("", baseURL: nil)
    }

    private lazy var scriptBridge = DesktopPetScriptBridge(owner: self)
    private let resourceRoot: URL?
    private var hasLoadedRenderer = false
    private var pendingState: DesktopPetState?
    private var pendingEyeOffset: CGPoint?
    private var preferredSize: NSSize
    private var injectedSVGNames = Set<String>()

    override init(frame frameRect: NSRect) {
        let resolvedSize: NSSize
        if frameRect.size.width > 1, frameRect.size.height > 1 {
            resolvedSize = frameRect.size
        } else {
            resolvedSize = Self.defaultPreferredSize
        }

        self.preferredSize = resolvedSize
        self.resourceRoot = Bundle.main.resourceURL?.appendingPathComponent(
            "DesktopPet",
            isDirectory: true
        )
        super.init(frame: NSRect(origin: frameRect.origin, size: resolvedSize))
        setupView()
        loadRenderer()
    }

    convenience init(size: DesktopPetSize) {
        self.init(frame: NSRect(origin: .zero, size: size.nsSize))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        preferredSize
    }

    func setPreferredSize(_ size: DesktopPetSize) {
        preferredSize = size.nsSize
        frame.size = preferredSize
        invalidateIntrinsicContentSize()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func render(_ state: DesktopPetState) {
        pendingState = state
        guard hasLoadedRenderer else {
            return
        }

        ensureSVGsInjected(
            names: Self.requiredReactionSVGNames + [state.svgName]
        ) { [weak self] in
            guard let self else {
                return
            }

            self.evaluateJavaScript(
                "window.desktopPetSetState(\(self.javaScriptLiteral(state.state.rawValue)), \(self.javaScriptLiteral(state.svgName)));"
            )
        }
    }

    func setEyeOffset(dx: CGFloat, dy: CGFloat) {
        pendingEyeOffset = CGPoint(x: dx, y: dy)
        guard hasLoadedRenderer else {
            return
        }

        evaluateJavaScript(
            "window.desktopPetSetEye(\(javaScriptNumber(dx)), \(javaScriptNumber(dy)));"
        )
    }

    private func setupView() {
        wantsLayer = true
        layer?.backgroundColor = .clear

        addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func loadRenderer() {
        guard let resourceRoot else {
            print("[DesktopPet] Missing resource root")
            return
        }

        let indexURL = resourceRoot.appendingPathComponent("index.html")
        print("[DesktopPet] Loading renderer from \(indexURL.path)")
        webView.loadFileURL(indexURL, allowingReadAccessTo: resourceRoot)
    }

    private func rendererDidFinishLoading() {
        hasLoadedRenderer = true
        print("[DesktopPet] Renderer finished loading")

        if let pendingState {
            render(pendingState)
        }

        if let pendingEyeOffset {
            setEyeOffset(dx: pendingEyeOffset.x, dy: pendingEyeOffset.y)
        }
    }

    private func ensureSVGsInjected(
        names: [String],
        completion: @escaping () -> Void
    ) {
        let missingNames = Array(Set(names))
            .sorted()
            .filter { !injectedSVGNames.contains($0) }

        guard !missingNames.isEmpty else {
            completion()
            return
        }

        guard let resourceRoot else {
            completion()
            return
        }

        let registry = Self.loadSVGRegistryEntries(
            names: missingNames,
            resourceRoot: resourceRoot
        )
        guard !registry.isEmpty else {
            print("[DesktopPet] No SVG assets found for injection: \(missingNames.joined(separator: ", "))")
            completion()
            return
        }

        print("[DesktopPet] Injecting SVG assets: \(registry.keys.sorted().joined(separator: ", "))")
        let script = Self.makeSVGRegistryInjectionScripts(registry: registry).joined()
        evaluateJavaScript(script) { [weak self] _, error in
            if error == nil {
                self?.injectedSVGNames.formUnion(registry.keys)
            }
            completion()
        }
    }

    fileprivate func handleScriptMessage(_ body: Any) {
        guard
            let payload = body as? [String: Any],
            let type = payload["type"] as? String
        else {
            return
        }

        switch type {
        case "focusSession":
            onFocusSession?()
        case "pauseCursorPolling":
            onPauseCursorPolling?()
        case "resumeCursorPolling":
            onResumeCursorPolling?()
        case "showContextMenu":
            onShowContextMenu?()
        case "dragEnd":
            onDragEnd?()
        case "beginNativeDrag":
            onBeginNativeDrag?()
        case "endNativeDrag":
            onEndNativeDrag?()
        case "debugLog":
            if let message = payload["message"] as? String {
                onDebugLog?(message)
            }
        default:
            break
        }
    }

    private func evaluateJavaScript(
        _ script: String,
        completion: ((Any?, Error?) -> Void)? = nil
    ) {
        webView.evaluateJavaScript(script) { result, error in
            if let error {
                print("[DesktopPet] JavaScript error: \(Self.describeJavaScriptError(error))")
            }
            completion?(result, error)
        }
    }

    private func javaScriptLiteral(_ string: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [string])
        let encoded = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(encoded.dropFirst().dropLast())
    }

    private func javaScriptNumber(_ value: CGFloat) -> String {
        String(format: "%.2f", value)
    }

    nonisolated static func loadSVGRegistry(resourceRoot: URL) -> [String: String]? {
        let svgDirectory = resourceRoot.appendingPathComponent("svg", isDirectory: true)
        guard let fileURLs = try? FileManager.default.contentsOfDirectory(
            at: svgDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let registry = fileURLs
            .filter { $0.pathExtension == "svg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .reduce(into: [String: String]()) { partialResult, fileURL in
                guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                    return
                }
                partialResult[fileURL.lastPathComponent] = content
            }

        guard !registry.isEmpty else {
            return nil
        }

        return registry
    }

    nonisolated static func loadSVGRegistryEntries(
        names: [String],
        resourceRoot: URL
    ) -> [String: String] {
        let svgDirectory = resourceRoot.appendingPathComponent("svg", isDirectory: true)
        return names.reduce(into: [String: String]()) { partialResult, name in
            let fileURL = svgDirectory.appendingPathComponent(name)
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                return
            }
            partialResult[name] = content
        }
    }

    nonisolated static func makeSVGRegistryInjectionScripts(registry: [String: String]) -> [String] {
        var scripts = ["window.desktopPetBeginSVGRegistry();"]
        let sortedEntries = registry.sorted { $0.key < $1.key }

        for (name, markup) in sortedEntries {
            scripts.append(
                "window.desktopPetAppendSVG(\(javaScriptLiteral(name)), \(javaScriptLiteral(markup)));"
            )
        }

        scripts.append("window.desktopPetCommitSVGRegistry();")
        return scripts
    }

    nonisolated static func makeSVGRegistryBootstrapScript(resourceRoot: URL) -> String? {
        guard let registry = loadSVGRegistry(resourceRoot: resourceRoot) else {
            return nil
        }

        return makeSVGRegistryInjectionScripts(registry: registry).joined()
    }

    nonisolated private static func javaScriptLiteral(_ string: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [string])
        let encoded = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(encoded.dropFirst().dropLast())
    }

    nonisolated private static func describeJavaScriptError(_ error: Error) -> String {
        let nsError = error as NSError
        let message = (nsError.userInfo["WKJavaScriptExceptionMessage"] as? String)
            ?? error.localizedDescription
        let line = (nsError.userInfo["WKJavaScriptExceptionLineNumber"] as? NSNumber)?.intValue
        let column = (nsError.userInfo["WKJavaScriptExceptionColumnNumber"] as? NSNumber)?.intValue

        if let line, let column {
            return "\(message) (line \(line), column \(column))"
        }

        if let line {
            return "\(message) (line \(line))"
        }

        return message
    }
}

@MainActor
extension DesktopPetView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        rendererDidFinishLoading()
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        print("[DesktopPet] Renderer navigation failed: \(error)")
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        print("[DesktopPet] Renderer provisional navigation failed: \(error)")
    }
}

private final class DesktopPetScriptBridge: NSObject, WKScriptMessageHandler {
    weak var owner: DesktopPetView?

    init(owner: DesktopPetView) {
        self.owner = owner
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        owner?.handleScriptMessage(message.body)
    }
}
