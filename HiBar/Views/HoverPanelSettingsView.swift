import SwiftUI
import UniformTypeIdentifiers

struct HoverPanelSettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var config = HoverPanelConfig.shared

    @State private var draggedKind: HoverPanelSectionKind?
    @State private var dropTargetKind: HoverPanelSectionKind?

    private let quickTopOptions = [3, 5, 8, 10, 15, 20]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                // 区块顺序与显隐（支持拖拽）
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    HStack {
                        Text(NSLocalizedString("浮窗内容与顺序", comment: ""))
                            .settingsSectionTitle()
                        Spacer()
                        Button(NSLocalizedString("恢复默认", comment: "")) {
                            withAnimation(.easeOut(duration: 0.15)) {
                                config.resetDefaults()
                            }
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 12))
                        .foregroundColor(.accentColor)
                    }
                    Text(NSLocalizedString("拖动左侧把手调整各个部分在 Hover 浮窗中的上下顺序，使用开关控制显示或隐藏。", comment: ""))
                        .settingsDescription()

                    VStack(spacing: 0) {
                        ForEach(Array(config.sections.enumerated()), id: \.element.id) { index, section in
                            sectionRow(index: index, section: section)
                                .onDrag {
                                    draggedKind = section.kind
                                    return NSItemProvider(object: section.kind.rawValue as NSString)
                                }
                                .onDrop(
                                    of: [.plainText],
                                    delegate: HoverSectionDropDelegate(
                                        targetKind: section.kind,
                                        config: config,
                                        draggedKind: $draggedKind,
                                        dropTargetKind: $dropTargetKind
                                    )
                                )

                            if index < config.sections.count - 1 {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                    .settingsCardStyle()
                }

                // 今日活跃 TOP N
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("「今日活跃」显示数量", comment: ""))
                        .settingsSectionTitle()
                    Text(NSLocalizedString("控制 Hover 浮窗中「今日活跃应用」展示的 TOP N 行数，直接决定该区块的高度。", comment: ""))
                        .settingsDescription()

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Text(NSLocalizedString("显示 TOP:", comment: ""))
                                .settingsLabel()

                            Stepper(value: $appState.todayAppsLimit, in: 1...30) {
                                Text("\(appState.todayAppsLimit) 个")
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .frame(width: 56, alignment: .leading)
                            }

                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Text("")
                                .settingsLabel()
                            ForEach(quickTopOptions, id: \.self) { n in
                                let selected = appState.todayAppsLimit == n
                                Button("\(n)") {
                                    appState.todayAppsLimit = n
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular).monospacedDigit())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                                )
                                .foregroundColor(selected ? .accentColor : .primary)
                            }
                            Spacer()
                        }

                        Divider()

                        Toggle(NSLocalizedString("在统计中隐藏「发呆」时长", comment: ""), isOn: $appState.hideIdleStats)
                            .font(.system(size: 13))
                    }
                    .settingsCardStyle()
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, Theme.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.hoverPanel.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.hoverPanel.icon)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func sectionRow(index: Int, section: HoverPanelSectionConfig) -> some View {
        let isDragging = draggedKind == section.kind
        let isTarget = dropTargetKind == section.kind && draggedKind != section.kind
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary.opacity(0.75))
                .frame(width: 18, height: 24)
                .contentShape(Rectangle())
                .help(NSLocalizedString("拖动排序", comment: ""))

            Image(systemName: section.kind.iconName)
                .font(.system(size: 13))
                .foregroundColor(section.isEnabled ? .accentColor : .secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(section.kind.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(section.isEnabled ? .primary : .secondary)
                Text(section.kind.description)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        config.moveItem(at: index, by: -1)
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)

                Button {
                    withAnimation(.easeOut(duration: 0.12)) {
                        config.moveItem(at: index, by: 1)
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == config.sections.count - 1)
            }

            Toggle("", isOn: Binding(
                get: { section.isEnabled },
                set: { config.toggle(section.kind, isEnabled: $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isTarget ? Color.accentColor.opacity(0.10) : (isDragging ? Color.primary.opacity(0.05) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(isTarget ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
        )
        .opacity(isDragging ? 0.6 : 1.0)
        .contentShape(Rectangle())
    }
}

private struct HoverSectionDropDelegate: DropDelegate {
    let targetKind: HoverPanelSectionKind
    let config: HoverPanelConfig
    @Binding var draggedKind: HoverPanelSectionKind?
    @Binding var dropTargetKind: HoverPanelSectionKind?

    func dropEntered(info: DropInfo) {
        guard let dragged = draggedKind, dragged != targetKind else { return }
        dropTargetKind = targetKind
        withAnimation(.easeOut(duration: 0.15)) {
            config.move(from: dragged, to: targetKind)
        }
    }

    func dropExited(info: DropInfo) {
        if dropTargetKind == targetKind {
            dropTargetKind = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedKind = nil
        dropTargetKind = nil
        return true
    }
}
