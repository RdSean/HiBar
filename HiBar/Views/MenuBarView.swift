import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var config = MenuBarConfig.shared
    var onHoverChange: (Bool) -> Void
    var onClick: () -> Void
    var onSecondaryClick: () -> Void

    @State private var isHovering = false

    var body: some View {
        MenuBarStatusContent(appState: appState, config: config)
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(isHovering ? Color.primary.opacity(0.1) : Color.clear)
            .cornerRadius(4)
            .onHover { hovering in
                isHovering = hovering
                onHoverChange(hovering)
            }
            .gesture(
                TapGesture(count: 1)
                    .onEnded {
                        onClick()
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 1)
                    .modifiers(.control)
                    .onEnded {
                        onSecondaryClick()
                    }
            )
    }
}

/// 菜单栏实际内容（同时复用于「设置 → 菜单栏」的实时预览）
struct MenuBarStatusContent: View {
    @ObservedObject var appState: AppState
    @ObservedObject var config: MenuBarConfig
    @ObservedObject private var usageTracker: AppUsageTracker
    @ObservedObject private var agentStore: AgentStatusStore
    @ObservedObject private var yunxiao = YunxiaoService.shared
    @ObservedObject private var notesStore = QuickNotesStore.shared

    init(appState: AppState, config: MenuBarConfig) {
        self.appState = appState
        self.config = config
        self._usageTracker = ObservedObject(wrappedValue: appState.usageTracker)
        self._agentStore = ObservedObject(wrappedValue: appState.agentStatusStore)
    }

    private var enabledItems: [MenuBarItemKind] {
        config.items.filter(\.isEnabled).map(\.kind)
    }

    private var effectiveIconVisible: Bool {
        config.showIcon || enabledItems.isEmpty
    }

    private var metrics: DayProductivityMetrics {
        usageTracker.metrics(for: usageTracker.lastSaveDate)
    }

    private var yunxiaoCounts: (req: Int, task: Int, bug: Int, total: Int) {
        let source = config.yunxiaoOnlyOpen
            ? yunxiao.workItems.filter { !$0.isClosed }
            : yunxiao.workItems
        let req = source.filter { $0.categoryId == YunxiaoCategory.req.rawValue }.count
        let task = source.filter { $0.categoryId == YunxiaoCategory.task.rawValue }.count
        let bug = source.filter { $0.categoryId == YunxiaoCategory.bug.rawValue }.count
        return (req, task, bug, req + task + bug)
    }

    var body: some View {
        let m = metrics
        HStack(spacing: 5) {
            if effectiveIconVisible {
                Image("MenuBarIcon")
                    .resizable()
                    .renderingMode(.template)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 17, height: 17)
            }

            if config.agentStatusOverrides, let agentText = agentStore.menuBarStatusText, !agentText.isEmpty {
                Text(agentText)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            } else {
                let active = enabledItems
                HStack(spacing: 0) {
                    ForEach(Array(active.enumerated()), id: \.element) { idx, kind in
                        if idx > 0 && !config.separator.rawValue.isEmpty {
                            Text(config.separator.rawValue)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary.opacity(0.75))
                        }
                        itemView(for: kind, metrics: m)
                    }
                }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func itemView(for kind: MenuBarItemKind, metrics m: DayProductivityMetrics) -> some View {
        switch kind {
        case .customText:
            let text = agentStore.menuBarStatusText ?? appState.currentText
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)

        case .yunxiaoCount:
            let c = yunxiaoCounts
            let val = config.yunxiaoShowBreakdown ? "\(c.req)·\(c.task)·\(c.bug)" : "\(c.total)"
            metricChip(icon: "checklist", label: NSLocalizedString("云效", comment: ""), value: val)

        case .quickNotesCount:
            metricChip(icon: "note.text", label: NSLocalizedString("记", comment: ""), value: "\(notesStore.todoCount)")

        case .efficiencyScore:
            let val = m.productivityScore.map { config.scoreUnitSuffix ? "\($0)%" : "\($0)" } ?? "—"
            metricChip(icon: "gauge.with.dots.needle.67percent", label: NSLocalizedString("效", comment: ""), value: val)

        case .activeDuration:
            metricChip(icon: "clock", label: "", value: ProductivityMetricsCalculator.formatDuration(m.activeDuration))

        case .focusDuration:
            let val = m.hasTimeline ? ProductivityMetricsCalculator.formatDuration(m.focusDuration) : "—"
            metricChip(icon: "scope", label: NSLocalizedString("专", comment: ""), value: val)

        case .efficiencyBar:
            efficiencyBarView(m)
        }
    }

    private func metricChip(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 2.5) {
            if config.useIconsInsteadOfLabels {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
            } else if !label.isEmpty {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .lineLimit(1)
        }
    }

    private func efficiencyBarView(_ m: DayProductivityMetrics) -> some View {
        let w = CGFloat(config.efficiencyBarWidth)
        let h: CGFloat = 8
        return Group {
            switch config.efficiencyBarStyle {
            case .levelBreakdown:
                let total = max(1, m.activeDuration)
                let levels: [ProductivityLevel] = [.veryProductive, .productive, .neutral, .distracting, .veryDistracting]
                HStack(spacing: 0) {
                    if m.activeDuration > 0 {
                        ForEach(levels) { lv in
                            let dur = m.levelBreakdown[lv] ?? 0
                            if dur > 0 {
                                Rectangle()
                                    .fill(lv.color)
                                    .frame(width: max(1, CGFloat(dur / total) * w), height: h)
                            }
                        }
                    } else {
                        Rectangle().fill(Color.primary.opacity(0.18))
                    }
                }

            case .scoreProgress:
                let ratio = CGFloat(m.productivityScore ?? 0) / 100.0
                let tint = scoreBarColor(m.productivityScore)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.primary.opacity(0.18))
                    Rectangle().fill(tint).frame(width: max(m.productivityScore == nil ? 0 : 2, w * ratio), height: h)
                }

            case .timeline:
                if m.hasTimeline, let first = m.firstActiveAt, let last = m.lastActiveAt, last > first {
                    let cal = Calendar.current
                    let dayStart = cal.date(bySettingHour: min(cal.component(.hour, from: first), 8), minute: 0, second: 0, of: first) ?? first
                    let dayEnd = max(last, dayStart.addingTimeInterval(3600))
                    let span = dayEnd.timeIntervalSince(dayStart)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.primary.opacity(0.15))
                        ForEach(m.timelineBlocks) { b in
                            let x = max(0, b.start.timeIntervalSince(dayStart) / span) * w
                            let bw = max(1, b.duration / span * w)
                            Rectangle()
                                .fill(b.isIdle ? Color.secondary.opacity(0.28) : b.level.color)
                                .frame(width: bw, height: h)
                                .offset(x: x)
                        }
                    }
                } else {
                    Rectangle().fill(Color.primary.opacity(0.18))
                }
            }
        }
        .frame(width: w, height: h)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.2), lineWidth: 0.5))
    }

    private func scoreBarColor(_ score: Int?) -> Color {
        guard let s = score else { return .secondary }
        if s >= 75 { return Color(red: 0.11, green: 0.55, blue: 0.95) }
        if s >= 55 { return Color(red: 0.13, green: 0.66, blue: 0.53) }
        if s >= 35 { return .orange }
        return Color(red: 0.90, green: 0.26, blue: 0.24)
    }
}
