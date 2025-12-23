import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState
    
    var body: some View {
        TabView {
            GeneralSettingsView(appState: appState)
                .tabItem {
                    Label("General", systemImage: "gear")
                }
            
            WebRulesSettingsView(webCategorizer: appState.webCategorizer)
                .tabItem {
                    Label("Web Rules", systemImage: "globe")
                }
        }
        .frame(width: 500, height: 400)
        .padding()
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    
    var body: some View {
        Form {
            Section {
                Toggle("Launch at Login", isOn: $appState.launchAtLogin)
            }
            
            Section {
                let minutes = Int(appState.usageTracker.idleThreshold / 60)
                Text(String(format: NSLocalizedString("Idle Timeout: %d minutes", comment: ""), minutes))
                
                Slider(value: Binding(
                    get: { appState.usageTracker.idleThreshold / 60 },
                    set: { appState.usageTracker.idleThreshold = $0 * 60 }
                ), in: 1...60, step: 1)
            }
        }
        .padding()
    }
}

struct WebRulesSettingsView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @State private var newDomain: String = ""
    @State private var selectedCategory: WebCategory = .coding
    @State private var searchText: String = ""
    
    struct RuleItem: Identifiable {
        let domain: String
        let category: WebCategory
        let isDefault: Bool
        var id: String { domain }
    }
    
    var filteredRules: [RuleItem] {
        var rules: [RuleItem] = []
        
        // 1. Add User Rules (Override Default)
        let userDomains = Set(webCategorizer.userRules.keys)
        for (domain, category) in webCategorizer.userRules {
            rules.append(RuleItem(domain: domain, category: category, isDefault: false))
        }
        
        // 2. Add Default Rules (if not overridden)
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
        VStack(alignment: .leading, spacing: 16) {
            // Add New Rule Section
            GroupBox(label: Text("Add Custom Rule")) {
                HStack {
                    TextField("Domain (e.g. example.com)", text: $newDomain)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(WebCategory.allCases) { category in
                            Text(category.displayName).tag(category)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                    
                    Button(action: addRule) {
                        Image(systemName: "plus")
                    }
                    .disabled(newDomain.isEmpty)
                }
                .padding(.top, 4)
            }
            
            Divider()
            
            // Rules List Section
            VStack(alignment: .leading) {
                HStack {
                    Text("All Rules")
                        .font(.headline)
                    Spacer()
                    TextField("Search", text: $searchText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .frame(width: 150)
                }
                
                List {
                    ForEach(filteredRules) { rule in
                        HStack {
                            Text(rule.domain)
                                .font(.body.monospaced())
                            
                            if rule.isDefault {
                                Text("Default")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 4)
                                    .background(Color.gray.opacity(0.1))
                                    .cornerRadius(4)
                            }
                            
                            Spacer()
                            
                            // Editable Category (Only for custom rules or to override default)
                            Picker("", selection: Binding(
                                get: { rule.category },
                                set: { webCategorizer.addUserRule(domain: rule.domain, category: $0) }
                            )) {
                                ForEach(WebCategory.allCases) { category in
                                    Text(category.displayName).tag(category)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 120)
                            
                            if rule.isDefault {
                                // Default rules cannot be deleted, but can be overridden (which is handled by Picker setting a user rule)
                                // If it's already overridden, it appears as isDefault=false.
                                // So if isDefault=true, we don't show delete button, maybe a "lock" or nothing.
                                Image(systemName: "lock")
                                    .foregroundColor(.secondary)
                                    .frame(width: 20)
                            } else {
                                Button(action: { deleteRule(domain: rule.domain) }) {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .frame(width: 20)
                            }
                        }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                )
            }
        }
        .padding()
    }
    
    private func addRule() {
        guard !newDomain.isEmpty else { return }
        // Simple domain validation/cleaning
        let domain = newDomain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        webCategorizer.addUserRule(domain: domain, category: selectedCategory)
        newDomain = ""
    }
    
    private func deleteRule(domain: String) {
        webCategorizer.removeUserRule(domain: domain)
    }
}
