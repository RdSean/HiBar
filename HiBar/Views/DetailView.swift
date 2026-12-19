import SwiftUI

struct DetailView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var config = HoverPanelConfig.shared
    var onHoverChange: ((Bool) -> Void)? = nil

    private var visibleSections: [HoverPanelSectionKind] {
        config.sections.filter(\.isEnabled).map(\.kind)
    }

    var body: some View {
        let sections = visibleSections
        VStack(alignment: .leading, spacing: 8) {
            if sections.isEmpty {
                Text(NSLocalizedString("请在「设置 → 浮窗」中至少开启一个区块", comment: ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(Array(sections.enumerated()), id: \.element) { index, kind in
                    if index > 0 {
                        Divider()
                    }
                    sectionView(for: kind)
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onHover { hovering in
            onHoverChange?(hovering)
        }
    }

    @ViewBuilder
    private func sectionView(for kind: HoverPanelSectionKind) -> some View {
        switch kind {
        case .header:
            Text(appState.agentStatusStore.menuBarStatusText ?? "HiBar")
                .font(.headline)

        case .agent:
            VStack(alignment: .leading, spacing: 4) {
                Text("Agent")
                    .font(.subheadline.weight(.semibold))

                ForEach(appState.agentStatusStore.agentDebugLines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

        case .goldPrice:
            GoldPriceView()

        case .whiteNoise:
            WhiteNoiseView(audioManager: appState.audioManager)

        case .usageHistory:
            UsageHistorySection(usageTracker: appState.usageTracker)

        case .efficiencySummary:
            UsageEfficiencySummarySection(usageTracker: appState.usageTracker)

        case .activityPeriod:
            UsageActivityPeriodSection(usageTracker: appState.usageTracker)

        case .todayApps:
            UsageTodayAppsSection(usageTracker: appState.usageTracker)
        }
    }
}

struct DetailView_Previews: PreviewProvider {
    static var previews: some View {
        let appState = AppState()
        return DetailView(appState: appState)
    }
}
