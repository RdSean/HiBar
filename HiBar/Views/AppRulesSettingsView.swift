import SwiftUI

struct AppRulesSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var searchText = ""
    @State private var selectedCategory: AppCategory?
    @State private var showingAddRuleSheet = false
    @State private var editingRule: (appName: String, bundleId: String?, category: AppCategory)? = nil
    
    // For adding/editing new rule
    @State private var newRuleAppName = ""
    @State private var newRuleBundleId: String? = nil
    @State private var newRuleCategory: AppCategory = .productivity
    
    // For listing used apps
    var usedApps: [String: String] { // appName -> bundleId
        var apps: [String: String] = [:]
        
        // 1. From daily stats
        for (name, stats) in appState.usageTracker.dailyStats {
            if let bid = stats.bundleId {
                apps[name] = bid
            }
        }
        
        // 2. From history
        for _ in appState.usageTracker.historyUsageStats {
            // 我们只需要统计有多少天有历史记录，不需要具体内容
        }
        
        // 3. From user rules (if they have bundleId, though currently userRules key is just name)
        // 获取所有配置了规则的应用
        if let categorizer = categorizer {
            for _ in categorizer.bundleIdRules {
                // Try to find name for this bundleId? 
                // We might not have reverse mapping easily unless we scan apps.
                // But we can check if any known app has this bundleId.
            }
        }
        
        return apps
    }
    
    var categorizer: AppCategorizer? {
        return appState.usageTracker.appCategorizer
    }
    
    var filteredRules: [(appName: String, bundleId: String?, category: AppCategory, isUserRule: Bool)] {
        guard let categorizer = categorizer else { return [] }
        
        var allRules: [(String, String?, AppCategory, Bool)] = []
        var processedApps = Set<String>() // appName
        var processedBundleIds = Set<String>()
        
        // 1. Add User Rules (Highest Priority)
        for (app, cat) in categorizer.userRules {
            let bid = categorizer.nameToBundleId[app] ?? usedApps[app]
            allRules.append((app, bid, cat, true))
            processedApps.insert(app)
            if let bid = bid {
                processedBundleIds.insert(bid)
            }
        }
        
        // 2. Add Used Apps (that are not covered by user rules)
        for (app, bid) in usedApps {
            // Check if this app name OR bundleId is already processed
            let isProcessed = processedApps.contains(app) || processedBundleIds.contains(bid)
            
            if !isProcessed {
                // Determine category using full logic
                let cat = categorizer.categorize(appName: app, bundleId: bid)
                allRules.append((app, bid, cat, false))
                processedApps.insert(app)
                processedBundleIds.insert(bid)
            }
        }
        
        // 3. Optional: Add Default Rules (Only if we want to show ALL possible rules, 
        // but user asked to hide uninstalled/unused ones. So we skip this or make it optional.)
        // For now, let's stick to "Used Apps + User Rules".
        
        // Filter by search text
        if !searchText.isEmpty {
            allRules = allRules.filter { $0.0.localizedCaseInsensitiveContains(searchText) }
        }
        
        // Filter by category
        if let category = selectedCategory {
            allRules = allRules.filter { $0.2 == category }
        }
        
        return allRules.sorted { $0.0 < $1.0 }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header / Filter Bar
            HStack(spacing: 12) {
                // Search Field
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    TextField(NSLocalizedString("Search Apps", comment: ""), text: $searchText)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.15), lineWidth: 0.5))
                
                // Category Filter
                Picker("", selection: $selectedCategory) {
                    Text(NSLocalizedString("All Categories", comment: "")).tag(Optional<AppCategory>.none)
                    ForEach(AppCategory.allCases) { category in
                        HStack {
                            Image(systemName: category.iconName)
                            Text(category.displayName)
                        }.tag(Optional(category))
                    }
                }
                .frame(width: 140)
                .controlSize(.regular)
                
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
            .padding(.vertical, 16)
            .background(Theme.backgroundColor)
            
            Divider()
            
            // Rules List
            List {
                ForEach(filteredRules, id: \.appName) { rule in
                    AppRuleRow(appName: rule.appName, bundleId: rule.bundleId, category: rule.category, isUserRule: rule.isUserRule, onCategoryChange: { newCategory in
                        appState.usageTracker.appCategorizer?.addUserRule(appName: rule.appName, bundleId: rule.bundleId, category: newCategory)
                    }) {
                        deleteRule(appName: rule.appName, bundleId: rule.bundleId)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: Theme.horizontalPadding, bottom: 0, trailing: Theme.horizontalPadding))
                }
            }
            .listStyle(PlainListStyle())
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
            Text(editingRule == nil ? NSLocalizedString("Add Custom Rule", comment: "") : NSLocalizedString("Edit Rule", comment: ""))
                .font(.headline)
            
            Form {
                // App Selection Row
                HStack {
                    Text(NSLocalizedString("Application:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                    
                    if !newRuleAppName.isEmpty {
                        // Show selected app info
                        HStack {
                            Image(nsImage: AppIconUtils.getAppIcon(bundleId: newRuleBundleId, appName: newRuleAppName, category: .uncategorized))
                                .resizable()
                                .frame(width: 24, height: 24)
                            Text(newRuleAppName)
                            Spacer()
                            if editingRule == nil {
                                Button(action: {
                                    newRuleAppName = ""
                                    newRuleBundleId = nil
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                        .padding(4)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                    } else {
                        Button(NSLocalizedString("Select App...", comment: "")) {
                            selectAppFromFile()
                        }
                    }
                }
                
                Picker(NSLocalizedString("Category", comment: ""), selection: $newRuleCategory) {
                    ForEach(AppCategory.allCases) { category in
                        HStack {
                            Image(systemName: category.iconName)
                            Text(category.displayName)
                        }.tag(category)
                    }
                }
            }
            .padding()
            
            HStack {
                Button(NSLocalizedString("Cancel", comment: "")) {
                    showingAddRuleSheet = false
                    newRuleAppName = ""
                    newRuleBundleId = nil
                    editingRule = nil
                }
                .keyboardShortcut(.cancelAction)
                
                Button(editingRule == nil ? NSLocalizedString("Add", comment: "") : NSLocalizedString("Save", comment: "")) {
                    addRule()
                    showingAddRuleSheet = false
                    editingRule = nil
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
                    // Fallback for apps that might not be bundles (rare)
                    self.newRuleAppName = url.deletingPathExtension().lastPathComponent
                    self.newRuleBundleId = nil
                }
            }
        }
    }
    
    func addRule() {
        categorizer?.addUserRule(appName: newRuleAppName, bundleId: newRuleBundleId, category: newRuleCategory)
        newRuleAppName = ""
        newRuleBundleId = nil
    }
    
    func deleteRule(appName: String, bundleId: String?) {
        categorizer?.removeUserRule(appName: appName, bundleId: bundleId)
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

struct AppRuleRow: View {
    let appName: String
    let bundleId: String?
    let category: AppCategory
    let isUserRule: Bool
    let onCategoryChange: (AppCategory) -> Void
    let onDelete: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            // App Icon
            Image(nsImage: AppIconUtils.getAppIcon(bundleId: bundleId, appName: appName, category: category))
                .resizable()
                .frame(width: 28, height: 28)
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(appName)
                        .font(.system(size: 13, weight: .regular))
                    
                    if isUserRule {
                        Image(systemName: "person.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary.opacity(0.7))
                            .help(NSLocalizedString("Custom User Rule", comment: ""))
                    }
                }
                
                if let bid = bundleId {
                    Text(bid)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.6))
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            // Category Menu Tag
            Menu {
                ForEach(AppCategory.allCases) { cat in
                    Button(action: { onCategoryChange(cat) }) {
                        Label(cat.displayName, systemImage: cat.iconName)
                    }
                }
            } label: {
                CategoryTag(category: category)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            
            if isUserRule {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary.opacity(0.6))
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.leading, 4)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }
}
