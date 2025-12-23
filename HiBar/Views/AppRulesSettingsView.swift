import SwiftUI

struct AppRulesSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var searchText = ""
    @State private var selectedCategory: AppCategory?
    @State private var showingAddRuleSheet = false
    
    // For adding new rule
    @State private var newRuleAppName = ""
    @State private var newRuleCategory: AppCategory = .productivity
    
    var categorizer: AppCategorizer? {
        return appState.usageTracker.appCategorizer
    }
    
    var filteredRules: [(appName: String, category: AppCategory, isUserRule: Bool)] {
        guard let categorizer = categorizer else { return [] }
        
        var allRules: [(String, AppCategory, Bool)] = []
        
        // Add User Rules
        for (app, cat) in categorizer.userRules {
            allRules.append((app, cat, true))
        }
        
        // Add Default Rules (if not overridden by user rules)
        for (app, cat) in categorizer.defaultRules {
            if categorizer.userRules[app] == nil {
                allRules.append((app, cat, false))
            }
        }
        
        // Filter by search text
        if !searchText.isEmpty {
            allRules = allRules.filter { $0.0.localizedCaseInsensitiveContains(searchText) }
        }
        
        // Filter by category
        if let category = selectedCategory {
            allRules = allRules.filter { $0.1 == category }
        }
        
        return allRules.sorted { $0.0 < $1.0 }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header / Filter Bar
            HStack {
                // Search Field
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField(NSLocalizedString("Search Apps", comment: ""), text: $searchText)
                        .textFieldStyle(PlainTextFieldStyle())
                }
                .padding(8)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
                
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
                .frame(width: 150)
                
                Button(action: { showingAddRuleSheet = true }) {
                    Label(NSLocalizedString("Add Rule", comment: ""), systemImage: "plus")
                }
            }
            .padding()
            .background(Color(NSColor.windowBackgroundColor))
            
            // Rules List
            List {
                ForEach(filteredRules, id: \.appName) { rule in
                    AppRuleRow(appName: rule.appName, category: rule.category, isUserRule: rule.isUserRule) {
                        deleteRule(appName: rule.appName)
                    }
                }
            }
            .listStyle(InsetListStyle())
        }
        .sheet(isPresented: $showingAddRuleSheet) {
            addRuleSheet
        }
        .navigationTitle(NSLocalizedString("App Rules", comment: ""))
    }
    
    var addRuleSheet: some View {
        VStack(spacing: 20) {
            Text(NSLocalizedString("Add Custom Rule", comment: ""))
                .font(.headline)
            
            Form {
                TextField(NSLocalizedString("App Name (Exact Match)", comment: ""), text: $newRuleAppName)
                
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
                }
                .keyboardShortcut(.cancelAction)
                
                Button(NSLocalizedString("Add", comment: "")) {
                    addRule()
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
    
    func addRule() {
        categorizer?.addUserRule(appName: newRuleAppName, category: newRuleCategory)
        newRuleAppName = ""
    }
    
    func deleteRule(appName: String) {
        categorizer?.removeUserRule(appName: appName)
    }
}

struct AppRuleRow: View {
    let appName: String
    let category: AppCategory
    let isUserRule: Bool
    let onDelete: () -> Void
    
    var body: some View {
        HStack {
            // App Icon (Try to find generic icon or use system icon)
            Image(nsImage: NSWorkspace.shared.icon(for: .application))
                .resizable()
                .frame(width: 24, height: 24)
            
            Text(appName)
                .font(.body)
            
            if isUserRule {
                Image(systemName: "person.fill")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .help(NSLocalizedString("Custom User Rule", comment: ""))
            }
            
            Spacer()
            
            HStack(spacing: 6) {
                Image(systemName: category.iconName)
                Text(category.displayName)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(category.color.opacity(0.1))
            .foregroundColor(category.color)
            .cornerRadius(6)
            
            if isUserRule {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.leading, 8)
            }
        }
        .padding(.vertical, 4)
    }
}
