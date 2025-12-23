import SwiftUI

// MARK: - Navigation Enum
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case appRules = "App Rules"
    case webRules = "Web Rules"
    
    var id: String { rawValue }
    
    var displayName: String {
        return NSLocalizedString(self.rawValue, comment: "")
    }
    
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
        NavigationSplitView {
            // Sidebar
            List(selection: $selectedPage) {
                    Section(header: Text(NSLocalizedString("General", comment: ""))) {
                        NavigationLink(value: SettingsPage.general) {
                            Label(SettingsPage.general.displayName, systemImage: SettingsPage.general.icon)
                        }
                    }
                    
                    Section(header: Text(NSLocalizedString("Rules", comment: ""))) {
                        NavigationLink(value: SettingsPage.appRules) {
                            Label(SettingsPage.appRules.displayName, systemImage: SettingsPage.appRules.icon)
                        }
                        
                        NavigationLink(value: SettingsPage.webRules) {
                            Label(SettingsPage.webRules.displayName, systemImage: SettingsPage.webRules.icon)
                        }
                    }
                }
                .listStyle(SidebarListStyle())
            .frame(minWidth: 200)
        } detail: {
            // Detail View
            if let page = selectedPage {
                switch page {
                case .general: GeneralSettingsView(appState: appState)
                case .appRules: AppRulesSettingsView(appState: appState)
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
                    Text(NSLocalizedString("Lock Screen:", comment: ""))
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
                            
                            Text(NSLocalizedString("In Idle", comment: ""))
                            Picker("", selection: Binding(
                                get: { Int(appState.usageTracker.idleThreshold / 60) },
                                set: { appState.usageTracker.idleThreshold = Double($0 * 60) }
                            )) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Stop tracking after", comment: ""))
                        }
                        
                        HStack {
                            Text(NSLocalizedString("Today's Apps Display Limit:", comment: ""))
                            Picker("", selection: $appState.todayAppsLimit) {
                                ForEach([5, 10, 15, 20, 25, 30, 40, 50], id: \.self) { limit in
                                    Text("\(limit)").tag(limit)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                        }
                        
                        Toggle(NSLocalizedString("Determine inactivity by detecting cursor movement", comment: ""), isOn: $appState.monitorCursorMovement)
                        Toggle(NSLocalizedString("Lock screen immediately after display sleep", comment: ""), isOn: $appState.stopOnDisplaySleep)
                        Toggle(NSLocalizedString("Allow display sleep while screen is locked", comment: ""), isOn: $appState.allowDisplaySleepWhileLocked)
                        
                        // Launch at Login integration
                        Divider().padding(.vertical, 4)
                        Toggle(NSLocalizedString("Launch at Login", comment: ""), isOn: $appState.launchAtLogin)
                    }
                }
                
                // Group 2: Cursor
                HStack(alignment: .top) {
                    Text(NSLocalizedString("Cursor:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Toggle("", isOn: $appState.simulateCursorMovement)
                                .labelsHidden()
                            
                            Text(NSLocalizedString("Move cursor interval is", comment: ""))
                            Picker("", selection: $appState.cursorMoveInterval) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                        }
                        
                        HStack {
                            Text(NSLocalizedString("In Idle", comment: ""))
                                .foregroundColor(.secondary) // Indent logic visual
                                .padding(.leading, 24)
                            Picker("", selection: $appState.startCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Start moving after", comment: ""))
                        }
                        
                        VStack(alignment: .leading) {
                            Text(NSLocalizedString("Cursor move speed:", comment: ""))
                            HStack {
                                Text(NSLocalizedString("Fast", comment: ""))
                                Slider(value: $appState.cursorMoveSpeed, in: 0...1)
                                    .frame(width: 150)
                                Text(NSLocalizedString("Slow", comment: ""))
                            }
                            Text(NSLocalizedString("Slower movement will slightly increase CPU usage", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.leading, 24)
                        
                        HStack {
                            Toggle("", isOn: $appState.stopCursorMoveEnabled)
                                .labelsHidden()
                            
                            Text(NSLocalizedString("In Idle", comment: ""))
                            Picker("", selection: $appState.stopCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Stop moving cursor after", comment: ""))
                        }
                    }
                }
                
                // Group 3: User Switching
                HStack(alignment: .top) {
                    Text(NSLocalizedString("Fast User Switching:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading) {
                        Toggle(NSLocalizedString("End session when switching users", comment: ""), isOn: $appState.fastUserSwitchingEndsSession)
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
        .navigationTitle(NSLocalizedString("General", comment: ""))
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
                TextField(NSLocalizedString("Search domains...", comment: ""), text: $searchText)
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
                
                Text(String(format: NSLocalizedString("%lld rules", comment: ""), Int64(filteredRules.count)))
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
            }
            .padding(10)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .navigationTitle(NSLocalizedString("Web Rules", comment: ""))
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
            
            Button(NSLocalizedString("Edit", comment: "")) {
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
            Text(NSLocalizedString(isEditing ? "Edit Rule" : "Add Rule", comment: ""))
                .font(.headline)
            
            Form {
                TextField(NSLocalizedString("Domain (e.g. example.com)", comment: ""), text: $domain)
                    .disabled(isEditing)
                
                Picker(NSLocalizedString("Category", comment: ""), selection: $category) {
                    ForEach(WebCategory.allCases) { cat in
                        Text(cat.displayName).tag(cat)
                    }
                }
            }
            .frame(width: 300)
            
            HStack {
                if isEditing && !(existingRule?.isDefault ?? false) {
                    Button(NSLocalizedString("Delete Rule", comment: "")) {
                        if let d = existingRule?.domain {
                            webCategorizer.removeUserRule(domain: d)
                        }
                        isPresented = false
                    }
                    .foregroundColor(.red)
                } else if isEditing && (existingRule?.isDefault ?? false) {
                     // Can't delete default rules
                     Button(NSLocalizedString("Reset to Default", comment: "")) {
                         if let d = existingRule?.domain {
                             webCategorizer.removeUserRule(domain: d)
                         }
                         isPresented = false
                     }
                     .disabled(true) // Logic to check if overridden needed if we want to enable this
                     .hidden()
                }
                
                Spacer()
                
                Button(NSLocalizedString("Cancel", comment: "")) {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                
                Button(NSLocalizedString("Save", comment: "")) {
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
