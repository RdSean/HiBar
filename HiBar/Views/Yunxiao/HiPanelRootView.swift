import SwiftUI

/// 唤出面板的顶层 Tab：云效（需求/任务/缺陷）、快捷记事、效率统计并列。
enum HiPanelTab: String, CaseIterable, Identifiable {
    case yunxiao
    case notes
    case stats

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yunxiao: return NSLocalizedString("云效", comment: "云效 Tab")
        case .notes: return NSLocalizedString("记事", comment: "快捷记事 Tab")
        case .stats: return NSLocalizedString("统计", comment: "效率统计 Tab")
        }
    }

    /// ⌘1 / ⌘2 / ⌘3 快速切换
    var shortcut: KeyEquivalent {
        switch self {
        case .yunxiao: return "1"
        case .notes: return "2"
        case .stats: return "3"
        }
    }
}

/// 面板根视图：根据顶层 Tab 切换内容，Tab 选择会被记住。
struct HiPanelRootView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    @AppStorage("hiPanel.selectedTab") private var selectedTabRaw: String = HiPanelTab.yunxiao.rawValue

    private var selectedTab: Binding<HiPanelTab> {
        Binding(
            get: { HiPanelTab(rawValue: selectedTabRaw) ?? .yunxiao },
            set: { selectedTabRaw = $0.rawValue }
        )
    }

    var body: some View {
        Group {
            switch selectedTab.wrappedValue {
            case .yunxiao:
                YunxiaoPanelView(selectedTab: selectedTab)
            case .notes:
                QuickNotesView(selectedTab: selectedTab)
            case .stats:
                StatsDashboardView(selectedTab: selectedTab, usageTracker: usageTracker)
            }
        }
        .frame(width: 800, height: 600)
    }
}

/// 参考 Raycast/截图里「应用 | 文档」的紧凑分段切换：浅灰底槽 + 白色选中块。
struct HiPanelTabSwitcher: View {
    @Binding var selection: HiPanelTab
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(HiPanelTab.allCases) { tab in
                let isSelected = tab == selection
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = tab }
                } label: {
                    Text(tab.title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundColor(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 11)
                        .frame(height: 24)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                                    .matchedGeometryEffect(id: "tab", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(tab.shortcut, modifiers: .command)
                .help("\(tab.title)  ⌘\(String(tab.shortcut.character))")
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.07))
        )
        .fixedSize()
    }
}
