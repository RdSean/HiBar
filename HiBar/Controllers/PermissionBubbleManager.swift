import AppKit
import SwiftUI

@MainActor
final class PermissionBubbleManager {
    struct LayoutMetrics {
        let bubbleSize: CGSize
        let margin: CGFloat
        let gap: CGFloat
        let petGap: CGFloat

        static let `default` = LayoutMetrics(
            bubbleSize: CGSize(width: 340, height: 192),
            margin: 16,
            gap: 10,
            petGap: 12
        )
    }

    private let onDecision: (String, Bool) -> Void
    private let metrics: LayoutMetrics
    private var panelsByRequestID: [String: NSPanel] = [:]

    private(set) var activeRequestIDs: [String] = []

    init(
        metrics: LayoutMetrics = .default,
        onDecision: @escaping (String, Bool) -> Void
    ) {
        self.metrics = metrics
        self.onDecision = onDecision
    }

    func sync(
        requests: [PendingPermissionRequest],
        visibleFrame: CGRect,
        petFrame: CGRect? = nil
    ) {
        let requestIDs = Set(requests.map(\.id))

        for requestID in activeRequestIDs where !requestIDs.contains(requestID) {
            closePanel(for: requestID)
        }

        activeRequestIDs = requests.map(\.id)

        let frames = Self.stackedFrames(
            for: requests,
            visibleFrame: visibleFrame,
            petFrame: petFrame,
            metrics: metrics
        )

        for request in requests {
            let panel = panel(for: request)
            if let frame = frames[request.id] {
                panel.setFrame(frame, display: panel.isVisible)
            }
            if !panel.isVisible {
                panel.orderFrontRegardless()
            }
        }
    }

    func closeAll() {
        for requestID in activeRequestIDs {
            closePanel(for: requestID)
        }
        activeRequestIDs.removeAll()
    }

    nonisolated static func stackedFrames(
        for requests: [PendingPermissionRequest],
        visibleFrame: CGRect,
        petFrame: CGRect? = nil,
        metrics: LayoutMetrics = .default
    ) -> [String: CGRect] {
        if let petFrame {
            return anchoredFrames(
                for: requests,
                visibleFrame: visibleFrame,
                petFrame: petFrame,
                metrics: metrics
            )
        }

        var frames: [String: CGRect] = [:]
        var currentBottom = visibleFrame.maxY - metrics.margin
        let x = visibleFrame.maxX - metrics.margin - metrics.bubbleSize.width

        for request in requests.reversed() {
            let y = currentBottom - metrics.bubbleSize.height
            frames[request.id] = CGRect(
                origin: CGPoint(x: x, y: y),
                size: metrics.bubbleSize
            )
            currentBottom = y - metrics.gap
        }

        return frames
    }

    nonisolated private static func anchoredFrames(
        for requests: [PendingPermissionRequest],
        visibleFrame: CGRect,
        petFrame: CGRect,
        metrics: LayoutMetrics
    ) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        let minX = visibleFrame.minX + metrics.margin
        let maxX = visibleFrame.maxX - metrics.margin - metrics.bubbleSize.width
        let x = min(
            max(petFrame.midX - metrics.bubbleSize.width / 2, minX),
            maxX
        )

        let preferredBelowY = petFrame.minY - metrics.petGap - metrics.bubbleSize.height
        let fitsBelow = preferredBelowY >= visibleFrame.minY + metrics.margin

        if fitsBelow {
            var currentTop = petFrame.minY - metrics.petGap
            for request in requests.reversed() {
                let y = currentTop - metrics.bubbleSize.height
                frames[request.id] = CGRect(
                    origin: CGPoint(x: x, y: y),
                    size: metrics.bubbleSize
                )
                currentTop = y - metrics.gap
            }
            return frames
        }

        var currentBottom = petFrame.maxY + metrics.petGap
        for request in requests.reversed() {
            let y = min(
                currentBottom,
                visibleFrame.maxY - metrics.margin - metrics.bubbleSize.height
            )
            frames[request.id] = CGRect(
                origin: CGPoint(x: x, y: y),
                size: metrics.bubbleSize
            )
            currentBottom = y + metrics.bubbleSize.height + metrics.gap
        }

        return frames
    }

    private func panel(for request: PendingPermissionRequest) -> NSPanel {
        if let existing = panelsByRequestID[request.id] {
            update(existing, with: request)
            return existing
        }

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: metrics.bubbleSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false

        update(panel, with: request)
        panelsByRequestID[request.id] = panel
        return panel
    }

    private func update(_ panel: NSPanel, with request: PendingPermissionRequest) {
        let rootView = PermissionBubbleCardView(
            request: request,
            onAllow: { [weak self] in
                self?.onDecision(request.id, true)
            },
            onDeny: { [weak self] in
                self?.onDecision(request.id, false)
            }
        )

        if let contentView = panel.contentView as? PermissionBubblePanelContentView {
            contentView.update(rootView: rootView)
            return
        }

        panel.contentView = PermissionBubblePanelContentView(rootView: rootView)
    }

    private func closePanel(for requestID: String) {
        guard let panel = panelsByRequestID.removeValue(forKey: requestID) else {
            return
        }

        panel.orderOut(nil)
        panel.close()
    }
}

private struct PermissionBubbleCardView: View {
    let request: PendingPermissionRequest
    let onAllow: () -> Void
    let onDeny: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Vibe Agent 权限请求")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(request.toolName)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Self.captionBackColor.opacity(0.92)))
                    .foregroundStyle(.white)
            }

            ScrollView(.vertical, showsIndicators: true) {
                Text(request.commandPreview)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0.9))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 74, maxHeight: 96, alignment: .topLeading)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                    )
            )

            HStack(spacing: 10) {
                Button("Deny", action: onDeny)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                Button("Allow", action: onAllow)
                    .buttonStyle(.borderedProminent)
                    .tint(Self.themeColor)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private static let captionBackColor = Color(
        red: 127.0 / 255.0,
        green: 127.0 / 255.0,
        blue: 127.0 / 255.0
    )

    private static let themeColor = Color(
        red: 221.0 / 255.0,
        green: 139.0 / 255.0,
        blue: 113.0 / 255.0
    )
}

private final class PermissionBubblePanelContentView: NSView {
    private let materialView = NSVisualEffectView()
    private let tintView = NSView()
    private let hostingView: NSHostingView<PermissionBubbleCardView>
    private let borderLayer = CAShapeLayer()
    private let cornerRadius: CGFloat = 18

    init(rootView: PermissionBubbleCardView) {
        self.hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        materialView.translatesAutoresizingMaskIntoConstraints = false
        materialView.material = .popover
        materialView.blendingMode = .withinWindow
        materialView.state = .active
        materialView.wantsLayer = true

        tintView.translatesAutoresizingMaskIntoConstraints = false
        tintView.wantsLayer = true
        tintView.layer?.backgroundColor = NSColor(
            red: 221.0 / 255.0,
            green: 139.0 / 255.0,
            blue: 113.0 / 255.0,
            alpha: 0.9
        ).cgColor

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        borderLayer.lineWidth = 0.8
        materialView.layer?.addSublayer(borderLayer)

        addSubview(materialView)
        materialView.addSubview(tintView)
        materialView.addSubview(hostingView)

        NSLayoutConstraint.activate([
            materialView.leadingAnchor.constraint(equalTo: leadingAnchor),
            materialView.trailingAnchor.constraint(equalTo: trailingAnchor),
            materialView.topAnchor.constraint(equalTo: topAnchor),
            materialView.bottomAnchor.constraint(equalTo: bottomAnchor),

            tintView.leadingAnchor.constraint(equalTo: materialView.leadingAnchor),
            tintView.trailingAnchor.constraint(equalTo: materialView.trailingAnchor),
            tintView.topAnchor.constraint(equalTo: materialView.topAnchor),
            tintView.bottomAnchor.constraint(equalTo: materialView.bottomAnchor),

            hostingView.leadingAnchor.constraint(equalTo: materialView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: materialView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: materialView.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: materialView.bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(rootView: PermissionBubbleCardView) {
        hostingView.rootView = rootView
    }

    override func layout() {
        super.layout()
        let roundedPath = Self.roundedPath(in: bounds, cornerRadius: cornerRadius)
        let maskLayer = CAShapeLayer()
        maskLayer.path = roundedPath
        materialView.layer?.mask = maskLayer
        borderLayer.frame = bounds
        borderLayer.path = roundedPath
    }

    private static func roundedPath(in bounds: CGRect, cornerRadius: CGFloat) -> CGPath {
        CGPath(
            roundedRect: bounds.insetBy(dx: 0.4, dy: 0.4),
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
    }
}
