import SwiftUI

struct MenuBarSettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var config = MenuBarConfig.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                // 实时预览
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("实时预览", comment: ""))
                        .settingsSectionTitle()
                    Text(NSLocalizedString("配置修改后立即在顶部菜单栏生效。", comment: ""))
                        .settingsDescription()

                    HStack {
                        Spacer()
                        HStack(spacing: 16) {
                            Text("文件  编辑  视图")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary.opacity(0.6))
                            Spacer()
                            MenuBarStatusContent(appState: appState, config: config)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
                            Text("15:35")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundColor(.secondary.opacity(0.75))
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.windowBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                        Spacer()
                    }
                    .settingsCardStyle()
                }

                // 快捷预设
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("快捷预设", comment: ""))
                        .settingsSectionTitle()
                    HStack(spacing: 10) {
                        ForEach(MenuBarPreset.allCases) { preset in
                            Button(preset.displayName) {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    config.apply(preset: preset)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                        Spacer()
                    }
                    .settingsCardStyle()
                }

                // 显示项与排序
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("显示内容与顺序", comment: ""))
                        .settingsSectionTitle()
                    Text(NSLocalizedString("勾选要在菜单栏展示的内容，用右侧箭头调整从左到右的顺序。", comment: ""))
                        .settingsDescription()

                    VStack(spacing: 0) {
                        Toggle(isOn: $config.showIcon) {
                            HStack(spacing: 8) {
                                Image(systemName: "app.badge")
                                    .foregroundColor(.secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(NSLocalizedString("HiBar 图标", comment: ""))
                                        .font(.system(size: 13))
                                    Text(NSLocalizedString("若关闭且未启用其他文字项，将保留图标防止无法点击", comment: ""))
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 8)

                        Divider()

                        ForEach(Array(config.items.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 10) {
                                Toggle(isOn: Binding(
                                    get: { item.isEnabled },
                                    set: { config.toggleItem(item.kind, isEnabled: $0) }
                                )) {
                                    HStack(spacing: 8) {
                                        Image(systemName: item.kind.iconName)
                                            .foregroundColor(item.isEnabled ? .accentColor : .secondary)
                                            .frame(width: 18)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.kind.displayName)
                                                .font(.system(size: 13))
                                            Text(item.kind.sampleDescription)
                                                .font(.system(size: 10))
                                                .foregroundColor(.secondary)
                                        }
                                    }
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
                                            .frame(width: 22, height: 22)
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
                                            .frame(width: 22, height: 22)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(index == config.items.count - 1)
                                }
                            }
                            .padding(.vertical, 7)

                            if index < config.items.count - 1 {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                    .settingsCardStyle()
                }

                // 样式细节
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("样式细节", comment: ""))
                        .settingsSectionTitle()

                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(NSLocalizedString("Agent 活跃时优先显示 Agent 状态", comment: ""), isOn: $config.agentStatusOverrides)
                            .font(.system(size: 13))

                        HStack {
                            Text(NSLocalizedString("分隔符:", comment: ""))
                                .settingsLabel()
                            Picker("", selection: $config.separator) {
                                ForEach(MenuBarSeparator.allCases) { sep in
                                    Text(sep.displayName).tag(sep)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 160)
                            Spacer()
                        }

                        Toggle(NSLocalizedString("使用小图标替代文字前缀（更省菜单栏空间）", comment: ""), isOn: $config.useIconsInsteadOfLabels)
                            .font(.system(size: 13))

                        Divider()

                        HStack {
                            Text(NSLocalizedString("效率彩条样式:", comment: ""))
                                .settingsLabel()
                            Picker("", selection: $config.efficiencyBarStyle) {
                                ForEach(EfficiencyBarStyle.allCases) { style in
                                    Text(style.displayName).tag(style)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 180)
                            Spacer()
                        }

                        HStack {
                            Text(NSLocalizedString("效率彩条宽度:", comment: ""))
                                .settingsLabel()
                            Slider(value: $config.efficiencyBarWidth, in: 24...80, step: 4)
                                .frame(width: 180)
                            Text("\(Int(config.efficiencyBarWidth)) pt")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundColor(.secondary)
                            Spacer()
                        }

                        Toggle(NSLocalizedString("效率得分带「%」后缀", comment: ""), isOn: $config.scoreUnitSuffix)
                            .font(.system(size: 13))

                        Divider()

                        Toggle(NSLocalizedString("云效仅统计未关闭的工作项", comment: ""), isOn: $config.yunxiaoOnlyOpen)
                            .font(.system(size: 13))
                        Toggle(NSLocalizedString("云效显示「需求·任务·缺陷」细项数字", comment: ""), isOn: $config.yunxiaoShowBreakdown)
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
        .navigationTitle(SettingsPage.menuBar.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.menuBar.icon)
                    .foregroundColor(.secondary)
            }
        }
    }
}
