import SwiftUI

struct AppRulesSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var searchText = ""
    @State private var selectedCategory: AppCategory?
    @State private var showOnlyUncategorized = false
    @State private var showingAddRuleSheet = false

    // For adding new rule
    @State private var newRuleAppName = ""
    @State private var newRuleBundleId: String? = nil
    @State private var newRuleCategory: AppCategory = .coding

    var categorizer: AppCategorizer? {
        appState.usageTracker.appCategorizer
    }

    private struct RuleEntry: Identifiable {
        let id: String
        let appName: String
        let bundleId: String?
        let category: AppCategory
        let level: ProductivityLevel
        let isUserRule: Bool
        let duration: TimeInterval
    }

    private var filteredRules: [RuleEntry] {
        guard let categorizer = categorizer else { return [] }

        var entries: [RuleEntry] = []
        var seenBundleIds = Set<String>()
        var seenNames = Set<String>()

        // 1. 历史 + 今天用过的所有 App（按时长倒序，更贴近日常整理需求）
        for used in appState.usageTracker.allUsedApps() {
            let bid = used.bundleId
            if let bid, !seenBundleIds.insert(bid).inserted { continue }
            if bid == nil && !seenNames.insert(used.appName).inserted { continue }
            seenNames.insert(used.appName)
            let cat = categorizer.categorize(appName: used.appName, bundleId: bid)
            let lv = categorizer.level(appName: used.appName, bundleId: bid, category: cat)
            let isUser = categorizer.hasUserRule(appName: used.appName, bundleId: bid)
            entries.append(RuleEntry(
                id: bid ?? "name:\(used.appName)",
                appName: used.appName,
                bundleId: bid,
                category: cat,
                level: lv,
                isUserRule: isUser,
                duration: used.duration
            ))
        }

        // 2. 用户规则里尚未出现在使用记录里的 App
        for (app, cat) in categorizer.userRules {
            let bid = categorizer.nameToBundleId[app]
            if let bid, seenBundleIds.contains(bid) { continue }
            if seenNames.contains(app) { continue }
            let lv = categorizer.level(appName: app, bundleId: bid, category: cat)
            entries.append(RuleEntry(
                id: bid ?? "name:\(app)",
                appName: app,
                bundleId: bid,
                category: cat,
                level: lv,
                isUserRule: true,
                duration: 0
            ))
        }

        if showOnlyUncategorized {
            entries = entries.filter { $0.category == .uncategorized }
        } else if let category = selectedCategory {
            entries = entries.filter { $0.category == category }
        }
        if !searchText.isEmpty {
            entries = entries.filter {
                $0.appName.localizedCaseInsensitiveContains(searchText)
                    || ($0.bundleId?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }

        return entries.sorted {
            if $0.isUserRule != $1.isUserRule { return $0.isUserRule }
            if $0.duration != $1.duration { return $0.duration > $1.duration }
            return $0.appName < $1.appName
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    TextField(NSLocalizedString("搜索应用名或 Bundle ID…", comment: ""), text: $searchText)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.15), lineWidth: 0.5))

                Toggle(NSLocalizedString("仅未分类", comment: ""), isOn: $showOnlyUncategorized)
                    .toggleStyle(.button)
                    .controlSize(.regular)

                Picker("", selection: $selectedCategory) {
                    Text(NSLocalizedString("全部类别", comment: "")).tag(Optional<AppCategory>.none)
                    ForEach(AppCategory.assignable) { category in
                        Text(category.displayName).tag(Optional(category))
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .disabled(showOnlyUncategorized)

                Button(action: { showingAddRuleSheet = true }) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                        .padding(6)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2), lineWidth: 0.5))
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, 14)
            .background(Theme.backgroundColor)

            Divider()

            List {
                ForEach(filteredRules) { rule in
                    AppRuleRow(
                        appName: rule.appName,
                        bundleId: rule.bundleId,
                        category: rule.category,
                        level: rule.level,
                        duration: rule.duration,
                        isUserRule: rule.isUserRule,
                        onCategoryChange: { newCategory in
                            categorizer?.addUserRule(appName: rule.appName, bundleId: rule.bundleId, category: newCategory)
                        },
                        onLevelChange: { newLevel in
                            categorizer?.setLevel(newLevel, appName: rule.appName, bundleId: rule.bundleId)
                        },
                        onDelete: {
                            categorizer?.removeUserRule(appName: rule.appName, bundleId: rule.bundleId)
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 0, leading: Theme.horizontalPadding, bottom: 0, trailing: Theme.horizontalPadding))
                }
            }
            .listStyle(PlainListStyle())

            Divider()
            HStack {
                Text(String(format: NSLocalizedString("共 %d 个应用（内置规则按 Bundle ID 匹配，兼容中英文系统名）", comment: ""), filteredRules.count))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, 8)
            .background(Theme.backgroundColor)
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.appRules.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.appRules.icon)
                    .foregroundColor(.secondary)
            }
        }
        .sheet(isPresented: $showingAddRuleSheet) {
            addRuleSheet
        }
    }

    var addRuleSheet: some View {
        VStack(spacing: 20) {
            Text(NSLocalizedString("添加自定义应用规则", comment: ""))
                .font(.headline)

            Form {
                HStack {
                    Text(NSLocalizedString("应用:", comment: ""))
                        .frame(width: 80, alignment: .trailing)

                    if !newRuleAppName.isEmpty {
                        HStack {
                            Image(nsImage: AppIconUtils.getAppIcon(bundleId: newRuleBundleId, appName: newRuleAppName, category: .uncategorized))
                                .resizable()
                                .frame(width: 24, height: 24)
                            Text(newRuleAppName)
                            Spacer()
                            Button(action: {
                                newRuleAppName = ""
                                newRuleBundleId = nil
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .padding(4)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                    } else {
                        Button(NSLocalizedString("选择应用...", comment: "")) {
                            selectAppFromFile()
                        }
                    }
                }

                Picker(NSLocalizedString("类别", comment: ""), selection: $newRuleCategory) {
                    ForEach(AppCategory.assignable) { category in
                        Text(category.displayName).tag(category)
                    }
                }
            }
            .padding()

            HStack {
                Button(NSLocalizedString("取消", comment: "")) {
                    showingAddRuleSheet = false
                    newRuleAppName = ""
                    newRuleBundleId = nil
                }
                .keyboardShortcut(.cancelAction)

                Button(NSLocalizedString("添加", comment: "")) {
                    categorizer?.addUserRule(appName: newRuleAppName, bundleId: newRuleBundleId, category: newRuleCategory)
                    newRuleAppName = ""
                    newRuleBundleId = nil
                    showingAddRuleSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newRuleAppName.isEmpty)
            }
            .padding(.bottom)
        }
        .frame(width: 400)
        .padding()
    }

    func selectAppFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        panel.begin { response in
            if response == .OK, let url = panel.url {
                if let bundle = Bundle(url: url) {
                    self.newRuleAppName = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
                        ?? bundle.infoDictionary?["CFBundleDisplayName"] as? String
                        ?? bundle.infoDictionary?["CFBundleName"] as? String
                        ?? url.deletingPathExtension().lastPathComponent
                    self.newRuleBundleId = bundle.bundleIdentifier
                } else {
                    self.newRuleAppName = url.deletingPathExtension().lastPathComponent
                    self.newRuleBundleId = nil
                }
            }
        }
    }
}

struct CategoryTag: View {
    let category: AppCategory
    var showIcon: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            if showIcon {
                Image(systemName: category.iconName)
                    .font(.system(size: 10))
            }
            Text(category.displayName)
                .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(category.color.opacity(0.12))
        .foregroundColor(category.color)
        .cornerRadius(6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(category.color.opacity(0.2), lineWidth: 0.5)
        )
    }
}

struct ProductivityLevelBadge: View {
    let level: ProductivityLevel

    var body: some View {
        Text(level.shortName)
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(level.color.opacity(0.18))
            .foregroundColor(level.color)
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct AppRuleRow: View {
    let appName: String
    let bundleId: String?
    let category: AppCategory
    let level: ProductivityLevel
    let duration: TimeInterval
    let isUserRule: Bool
    let onCategoryChange: (AppCategory) -> Void
    let onLevelChange: (ProductivityLevel?) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: AppIconUtils.getAppIcon(bundleId: bundleId, appName: appName, category: category))
                .resizable()
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(appName)
                        .font(.system(size: 13))
                        .lineLimit(1)
                    if isUserRule {
                        Image(systemName: "person.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.accentColor)
                            .help(NSLocalizedString("自定义规则", comment: ""))
                    }
                }
                HStack(spacing: 6) {
                    if let bid = bundleId {
                        Text(bid)
                            .font(.system(size: 10))
                            .foregroundColor(.secondary.opacity(0.7))
                            .lineLimit(1)
                    }
                    if duration >= 60 {
                        Text("· \(ProductivityMetricsCalculator.formatDuration(duration))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            Spacer()

            Menu {
                ForEach(AppCategory.assignable) { cat in
                    Button(action: { onCategoryChange(cat) }) {
                        Text(cat == category ? "\(cat.displayName)    ✓" : cat.displayName)
                    }
                }
            } label: {
                CategoryTag(category: category)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(ProductivityLevel.allCases.reversed()) { lv in
                    Button(action: { onLevelChange(lv) }) {
                        Text(lv == level ? "\(lv.shortName) \(lv.displayName)    ✓" : "\(lv.shortName) \(lv.displayName)")
                    }
                }
                Divider()
                Button(NSLocalizedString("恢复类别默认", comment: "")) { onLevelChange(nil) }
            } label: {
                ProductivityLevelBadge(level: level)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if isUserRule {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary.opacity(0.7))
                }
                .buttonStyle(PlainButtonStyle())
                .help(NSLocalizedString("重置为默认规则", comment: ""))
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 4)
    }
}
