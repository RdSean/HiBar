import SwiftUI

// MARK: - Navigation Enum
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "通用"
    case appRules = "应用规则"
    case webRules = "浏览器规则"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .general: return "gear"
        case .appRules: return "square.grid.2x2"
        case .webRules: return "globe"
        }
    }
}

// MARK: - Main Settings View
struct SettingsView: View {
    @ObservedObject var appState: AppState
    @State private var selectedPage: SettingsPage? = .general
    
    var body: some View {
        NavigationView {
            // Sidebar
            List(selection: $selectedPage) {
                Section(header: Text("通用")) {
                    NavigationLink(destination: GeneralSettingsView(appState: appState), tag: SettingsPage.general, selection: $selectedPage) {
                        Label(SettingsPage.general.rawValue, systemImage: SettingsPage.general.icon)
                    }
                }
                
                Section(header: Text("规则")) {
                    NavigationLink(destination: AppRulesSettingsView(), tag: SettingsPage.appRules, selection: $selectedPage) {
                        Label(SettingsPage.appRules.rawValue, systemImage: SettingsPage.appRules.icon)
                    }
                    
                    NavigationLink(destination: WebRulesSettingsView(webCategorizer: appState.webCategorizer), tag: SettingsPage.webRules, selection: $selectedPage) {
                        Label(SettingsPage.webRules.rawValue, systemImage: SettingsPage.webRules.icon)
                    }
                }
            }
            .listStyle(SidebarListStyle())
            .frame(minWidth: 200)
            
            // Initial Detail View
            if let page = selectedPage {
                switch page {
                case .general: GeneralSettingsView(appState: appState)
                case .appRules: AppRulesSettingsView()
                case .webRules: WebRulesSettingsView(webCategorizer: appState.webCategorizer)
                }
            } else {
                Text("Select a setting")
                    .foregroundColor(.secondary)
            }
        }
        .frame(minWidth: 700, minHeight: 500)
    }
}

// MARK: - General Settings View
struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    
    // Helper for formatting minutes
    private let timeOptions = [1, 2, 3, 5, 10, 15, 30, 45, 60]
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                
                // Group 1: Lock Screen / Idle Detection
                HStack(alignment: .top) {
                    Text("锁定屏幕:")
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        // Launch at Login (Moved here for better grouping or keep separate?) 
                        // Let's stick to the reference style mostly.
                        // Reference has "Lock Screen: [checkbox] after [picker] minutes"
                        
                        HStack {
                            Toggle("", isOn: Binding(
                                get: { appState.usageTracker.idleThreshold > 0 },
                                set: { if !$0 { appState.usageTracker.idleThreshold = 0 } else { appState.usageTracker.idleThreshold = 60 * 5 } }
                            ))
                            .labelsHidden()
                            
                            Text("在闲置")
                            Picker("", selection: Binding(
                                get: { Int(appState.usageTracker.idleThreshold / 60) },
                                set: { appState.usageTracker.idleThreshold = Double($0 * 60) }
                            )) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text("\(minute) 分钟").tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text("之后停止统计") // Adapted for HiBar context
                        }
                        
                        Toggle("通过检测光标移动作为确定不活动状态", isOn: $appState.monitorCursorMovement)
                        Toggle("显示器关闭后立即锁定屏幕", isOn: $appState.stopOnDisplaySleep)
                        Toggle("屏幕锁定时允许显示器睡眠", isOn: $appState.allowDisplaySleepWhileLocked)
                        
                        // Launch at Login integration
                        Divider().padding(.vertical, 4)
                        Toggle("开机启动", isOn: $appState.launchAtLogin)
                    }
                }
                
                // Group 2: Cursor
                HStack(alignment: .top) {
                    Text("光标:")
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Toggle("", isOn: $appState.simulateCursorMovement)
                                .labelsHidden()
                            
                            Text("移动光标间隔为")
                            Picker("", selection: $appState.cursorMoveInterval) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text("\(minute) 分钟").tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                        }
                        
                        HStack {
                            Text("在闲置")
                                .foregroundColor(.secondary) // Indent logic visual
                                .padding(.leading, 24)
                            Picker("", selection: $appState.startCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text("\(minute) 分钟").tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text("之后开始移动")
                        }
                        
                        VStack(alignment: .leading) {
                            Text("光标移动速度:")
                            HStack {
                                Text("快")
                                Slider(value: $appState.cursorMoveSpeed, in: 0...1)
                                    .frame(width: 150)
                                Text("慢")
                            }
                            Text("较慢的移动会稍微增加 CPU 使用率")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.leading, 24)
                        
                        HStack {
                            Toggle("", isOn: $appState.stopCursorMoveEnabled)
                                .labelsHidden()
                            
                            Text("在闲置")
                            Picker("", selection: $appState.stopCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text("\(minute) 分钟").tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text("之后停止移动光标")
                        }
                    }
                }
                
                // Group 3: User Switching
                HStack(alignment: .top) {
                    Text("快速切换用户:")
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading) {
                        Toggle("切换用户时结束会话", isOn: $appState.fastUserSwitchingEndsSession)
                    }
                }
                
                Spacer()
                
                HStack {
                    Spacer()
                    Button(action: {}) {
                        Image(systemName: "questionmark.circle")
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(40)
        }
        .background(Color(NSColor.windowBackgroundColor))
        .navigationTitle("通用")
    }
}

// MARK: - App Rules Settings View (Placeholder)
struct AppRulesSettingsView: View {
    var body: some View {
        VStack {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
                .padding()
            Text("App Rules Configuration")
                .font(.headline)
            Text("Coming Soon...")
                .foregroundColor(.secondary)
        }
        .navigationTitle("App Rules")
    }
}

// MARK: - Web Rules Settings View
struct WebRulesSettingsView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @State private var searchText: String = ""
    @State private var showingAddRule = false
    @State private var selectedRule: RuleItem?
    
    struct RuleItem: Identifiable, Equatable {
        let domain: String
        let category: WebCategory
        let isDefault: Bool
        var id: String { domain }
        
        static func == (lhs: RuleItem, rhs: RuleItem) -> Bool {
            return lhs.domain == rhs.domain && lhs.category == rhs.category && lhs.isDefault == rhs.isDefault
        }
    }
    
    var filteredRules: [RuleItem] {
        var rules: [RuleItem] = []
        
        let userDomains = Set(webCategorizer.userRules.keys)
        for (domain, category) in webCategorizer.userRules {
            rules.append(RuleItem(domain: domain, category: category, isDefault: false))
        }
        
        for (domain, category) in webCategorizer.domainRules {
            if !userDomains.contains(domain) {
                rules.append(RuleItem(domain: domain, category: category, isDefault: true))
            }
        }
        
        rules.sort { $0.domain < $1.domain }
        
        if searchText.isEmpty {
            return rules
        } else {
            return rules.filter { $0.domain.contains(searchText.lowercased()) }
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Search Bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search domains...", text: $searchText)
                    .textFieldStyle(PlainTextFieldStyle())
            }
            .padding(10)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
            .padding()
            
            // Rules List
            List {
                ForEach(filteredRules) { rule in
                    RuleRow(rule: rule) {
                        selectedRule = rule
                    }
                }
            }
            .listStyle(InsetListStyle())
            
            Divider()
            
            // Bottom Toolbar
            HStack {
                Button(action: { showingAddRule = true }) {
                    Image(systemName: "plus")
                }
                .padding(.leading, 8)
                
                Spacer()
                
                Text("\(filteredRules.count) rules")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
            }
            .padding(10)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .navigationTitle("Web Rules")
        .sheet(isPresented: $showingAddRule) {
            RuleEditorView(webCategorizer: webCategorizer, isPresented: $showingAddRule, existingRule: nil)
        }
        .sheet(item: $selectedRule) { rule in
            RuleEditorView(webCategorizer: webCategorizer, isPresented: Binding(
                get: { selectedRule != nil },
                set: { if !$0 { selectedRule = nil } }
            ), existingRule: rule)
        }
    }
}

// MARK: - Rule Row View
struct RuleRow: View {
    let rule: WebRulesSettingsView.RuleItem
    let action: () -> Void
    
    var body: some View {
        HStack {
            // Domain Icon (Placeholder)
            Image(systemName: "globe")
                .foregroundColor(.secondary)
            
            Text(rule.domain)
                .font(.body)
            
            if rule.isDefault {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundColor(.secondary.opacity(0.5))
            }
            
            Spacer()
            
            // Category Badge
            Text(rule.category.displayName)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.1))
                .foregroundColor(.accentColor)
                .cornerRadius(4)
            
            Button("Edit") {
                action()
            }
            .buttonStyle(BorderedButtonStyle())
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Rule Editor View (Popup)
struct RuleEditorView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @Binding var isPresented: Bool
    let existingRule: WebRulesSettingsView.RuleItem?
    
    @State private var domain: String = ""
    @State private var category: WebCategory = .coding
    
    var isEditing: Bool { existingRule != nil }
    
    var body: some View {
        VStack(spacing: 20) {
            Text(isEditing ? "Edit Rule" : "Add Rule")
                .font(.headline)
            
            Form {
                TextField("Domain (e.g. example.com)", text: $domain)
                    .disabled(isEditing)
                
                Picker("Category", selection: $category) {
                    ForEach(WebCategory.allCases) { cat in
                        Text(cat.displayName).tag(cat)
                    }
                }
            }
            .frame(width: 300)
            
            HStack {
                if isEditing && !(existingRule?.isDefault ?? false) {
                    Button("Delete Rule") {
                        if let d = existingRule?.domain {
                            webCategorizer.removeUserRule(domain: d)
                        }
                        isPresented = false
                    }
                    .foregroundColor(.red)
                } else if isEditing && (existingRule?.isDefault ?? false) {
                     // Can't delete default rules
                     Button("Reset to Default") {
                         if let d = existingRule?.domain {
                             webCategorizer.removeUserRule(domain: d)
                         }
                         isPresented = false
                     }
                     .disabled(true) // Logic to check if overridden needed if we want to enable this
                     .hidden()
                }
                
                Spacer()
                
                Button("Cancel") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                
                Button("Save") {
                    saveRule()
                    isPresented = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(domain.isEmpty)
            }
        }
        .padding()
        .onAppear {
            if let rule = existingRule {
                domain = rule.domain
                category = rule.category
            }
        }
    }
    
    private func saveRule() {
        let cleanDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanDomain.isEmpty else { return }
        webCategorizer.addUserRule(domain: cleanDomain, category: category)
    }
}
