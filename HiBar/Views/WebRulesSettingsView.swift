import SwiftUI

struct WebRulesSettingsView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @State private var searchText: String = ""
    @State private var showingAddRule = false
    @State private var selectedRule: WebRule?
    
    var filteredRules: [WebRule] {
        var rules: [WebRule] = []
        
        // 合并用户规则和默认规则，用户规则优先
        let userPatterns = Set(webCategorizer.userRules.map { "\($0.type.rawValue):\($0.pattern)" })
        
        rules.append(contentsOf: webCategorizer.userRules)
        
        for rule in webCategorizer.defaultRules {
            let identifier = "\(rule.type.rawValue):\(rule.pattern)"
            if !userPatterns.contains(identifier) {
                rules.append(rule)
            }
        }
        
        if !searchText.isEmpty {
            rules = rules.filter { $0.pattern.localizedCaseInsensitiveContains(searchText) }
        }
        
        return rules.sorted { 
            if $0.isDefault != $1.isDefault {
                return !$0.isDefault // 用户规则排在前面
            }
            return $0.pattern < $1.pattern 
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header / Filter Bar
            HStack(spacing: 12) {
                // Search Bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    TextField(NSLocalizedString("Search domains...", comment: ""), text: $searchText)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.15), lineWidth: 0.5))
                
                Spacer()
                
                Button(action: { showingAddRule = true }) {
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
                ForEach(filteredRules) { rule in
                    WebRuleRow(rule: rule) {
                        selectedRule = rule
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: Theme.horizontalPadding, bottom: 0, trailing: Theme.horizontalPadding))
                }
            }
            .listStyle(PlainListStyle())
            
            Divider()
            
            // Bottom Toolbar
            HStack {
                Spacer()
                Text(String(format: NSLocalizedString("%lld rules", comment: ""), Int64(filteredRules.count)))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.vertical, 8)
            .background(Theme.backgroundColor)
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.webRules.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.webRules.icon)
                    .foregroundColor(.secondary)
            }
        }
        .sheet(isPresented: $showingAddRule) {
            WebRuleEditorView(webCategorizer: webCategorizer, isPresented: $showingAddRule, existingRule: nil)
        }
        .sheet(item: $selectedRule) { rule in
            WebRuleEditorView(webCategorizer: webCategorizer, isPresented: Binding(
                get: { selectedRule != nil },
                set: { if !$0 { selectedRule = nil } }
            ), existingRule: rule)
        }
    }
}

struct WebRuleRow: View {
    let rule: WebRule
    let action: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 14))
                .foregroundColor(.secondary.opacity(0.6))
                .frame(width: 24)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(rule.pattern)
                        .font(.system(size: 13, weight: .regular))
                    
                    if rule.isDefault {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.4))
                    }
                }
                
                Text(rule.type.rawValue.uppercased())
                    .font(.system(size: 8, weight: .bold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.blue.opacity(0.1))
                    .foregroundColor(.blue.opacity(0.8))
                    .cornerRadius(3)
            }
            
            Spacer()
            
            // Category Badge
            CategoryTag(category: rule.category.appCategory)
            
            Button(action: action) {
                Text(NSLocalizedString("Edit", comment: ""))
                    .font(.system(size: 11))
            }
            .buttonStyle(BorderedButtonStyle())
            .controlSize(.small)
        }
        .padding(.vertical, 8)
    }
}

struct WebRuleEditorView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @Binding var isPresented: Bool
    let existingRule: WebRule?
    
    @State private var testURL: String = ""
    @State private var pattern: String = ""
    @State private var type: WebRuleType = .domainSuffix
    @State private var category: WebCategory = .coding
    
    var isEditing: Bool { existingRule != nil }
    var isMatched: Bool {
        guard !testURL.isEmpty && !pattern.isEmpty else { return false }
        return webCategorizer.testMatch(url: testURL, pattern: pattern, type: type)
    }
    
    init(webCategorizer: WebCategorizer, isPresented: Binding<Bool>, existingRule: WebRule?) {
        self.webCategorizer = webCategorizer
        self._isPresented = isPresented
        self.existingRule = existingRule
        
        // 初始化状态
        _pattern = State(initialValue: existingRule?.pattern ?? "")
        _type = State(initialValue: existingRule?.type ?? .domainSuffix)
        _category = State(initialValue: existingRule?.category ?? .coding)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(NSLocalizedString(isEditing ? "Edit Rule" : "Add Rule", comment: ""))
                    .font(.headline)
                Spacer()
            }
            .padding()
            
            ScrollView {
                VStack(spacing: 20) {
                    // Match Section (匹配)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(NSLocalizedString("Match", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        VStack(spacing: 12) {
                            // Test URL
                            HStack {
                                Text(NSLocalizedString("Test URL:", comment: ""))
                                    .frame(width: 80, alignment: .trailing)
                                TextField("https://example.com/path", text: $testURL)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                            }
                            
                            // Type
                            HStack {
                                Text(NSLocalizedString("Type:", comment: ""))
                                    .frame(width: 80, alignment: .trailing)
                                Picker("", selection: $type) {
                                    ForEach(WebRuleType.allCases, id: \.self) { type in
                                        Text(type.displayName).tag(type)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            
                            // Pattern
                            HStack {
                                Text(NSLocalizedString(type == .urlRegex ? "Regex:" : "Domain:", comment: ""))
                                    .frame(width: 80, alignment: .trailing)
                                HStack {
                                    TextField(type == .urlRegex ? "^https://.*" : "example.com", text: $pattern)
                                        .textFieldStyle(RoundedBorderTextFieldStyle())
                                    
                                    if !testURL.isEmpty && !pattern.isEmpty {
                                        Image(systemName: isMatched ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundColor(isMatched ? .green : .red)
                                    }
                                }
                            }
                        }
                        .padding()
                        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.1), lineWidth: 1))
                    }
                    
                    // Action Section (动作/分类)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(NSLocalizedString("Action", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        VStack(spacing: 12) {
                            HStack {
                                Text(NSLocalizedString("Category:", comment: ""))
                                    .frame(width: 80, alignment: .trailing)
                                Picker("", selection: $category) {
                                    ForEach(WebCategory.allCases) { cat in
                                        HStack {
                                            Image(systemName: cat.iconName)
                                            Text(cat.displayName)
                                        }.tag(cat)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding()
                        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.1), lineWidth: 1))
                    }
                }
                .padding()
            }
            
            Divider()
            
            // Footer
            HStack(spacing: 12) {
                if isEditing && !existingRule!.isDefault {
                    Button(NSLocalizedString("Delete", comment: "")) {
                        webCategorizer.removeUserRule(id: existingRule!.id)
                        isPresented = false
                    }
                    .buttonStyle(BorderedButtonStyle())
                    .foregroundColor(.red)
                }
                
                Spacer()
                
                Button(NSLocalizedString("Cancel", comment: "")) {
                    isPresented = false
                }
                .buttonStyle(BorderedButtonStyle())
                .keyboardShortcut(.cancelAction)
                
                Button(NSLocalizedString("Save", comment: "")) {
                    if isEditing {
                        var updatedRule = existingRule!
                        updatedRule.pattern = pattern
                        updatedRule.type = type
                        updatedRule.category = category
                        webCategorizer.updateRule(updatedRule)
                    } else {
                        webCategorizer.addUserRule(pattern: pattern, type: type, category: category)
                    }
                    isPresented = false
                }
                .buttonStyle(BorderedProminentButtonStyle())
                .disabled(pattern.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 450, height: 500)
    }
}
