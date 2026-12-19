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

    /// ⌘1 / ⌘2 / ⌘3 快速切换，另支持 ⌘T / ⇧⌘T 轮换
    var shortcut: KeyEquivalent {
        switch self {
        case .yunxiao: return "1"
        case .notes: return "2"
        case .stats: return "3"
        }
    }

    var next: HiPanelTab {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }

    var previous: HiPanelTab {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx - 1 + all.count) % all.count]
    }

    static func cycle(forward: Bool = true) {
        let raw = UserDefaults.standard.string(forKey: "hiPanel.selectedTab") ?? HiPanelTab.yunxiao.rawValue
        let current = HiPanelTab(rawValue: raw) ?? .yunxiao
        let target = forward ? current.next : current.previous
        withAnimation(.easeOut(duration: 0.15)) {
            UserDefaults.standard.set(target.rawValue, forKey: "hiPanel.selectedTab")
        }
    }

    static func select(_ tab: HiPanelTab) {
        withAnimation(.easeOut(duration: 0.15)) {
            UserDefaults.standard.set(tab.rawValue, forKey: "hiPanel.selectedTab")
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
                .help("\(tab.title)  ⌘\(String(tab.shortcut.character))  ·  ⌘T 轮换")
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

/// 仿截图的按键提示徽章（圆角细边框浅灰小键帽）
struct KeyCapBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundColor(.secondary)
            .padding(.horizontal, 4.5)
            .frame(minWidth: 18, minHeight: 18)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 0.6)
            )
    }
}

/// 顶栏切换提示：「⌘ T」或「⌘ 1/2/3」，点击也可直接轮换到下一个 Tab
struct HiPanelTabShortcutHint: View {
    @Binding var selection: HiPanelTab
    var compact: Bool = false

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) {
                selection = selection.next
            }
        } label: {
            HStack(spacing: 3) {
                if !compact {
                    Text(NSLocalizedString("按", comment: ""))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.75))
                }
                KeyCapBadge(text: "⌘")
                KeyCapBadge(text: "T")
                if !compact {
                    Text(String(format: NSLocalizedString("切至%@", comment: ""), selection.next.title))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.75))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(NSLocalizedString("⌘T 轮换切换 · ⇧⌘T 反向 · ⌘1 云效 / ⌘2 记事 / ⌘3 统计", comment: ""))
    }
}
