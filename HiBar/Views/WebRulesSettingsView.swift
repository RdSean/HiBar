import SwiftUI

struct WebRulesSettingsView: View {
    @ObservedObject var webCategorizer: WebCategorizer
    @State private var searchText: String = ""
    @State private var selectedCategory: AppCategory?
    @State private var showingAddRule = false
    @State private var selectedRule: WebRule?

    var filteredRules: [WebRule] {
        var rules: [WebRule] = []

        let userPatterns = Set(webCategorizer.userRules.map { "\($0.type.rawValue):\($0.pattern)" })
        rules.append(contentsOf: webCategorizer.userRules)

        for rule in webCategorizer.defaultRules {
            let identifier = "\(rule.type.rawValue):\(rule.pattern)"
            if !userPatterns.contains(identifier) {
                rules.append(rule)
            }
        }

        if let cat = selectedCategory {
            rules = rules.filter { $0.category == cat }
        }
        if !searchText.isEmpty {
            rules = rules.filter { $0.pattern.localizedCaseInsensitiveContains(searchText) }
        }

        return rules.sorted {
            if $0.isDefault != $1.isDefault {
                return !$0.isDefault
            }
            return $0.pattern < $1.pattern
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    TextField(NSLocalizedString("搜索域名或正则…", comment: ""), text: $searchText)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.15), lineWidth: 0.5))

                Picker("", selection: $selectedCategory) {
                    Text(NSLocalizedString("全部类别", comment: "")).tag(Optional<AppCategory>.none)
                    ForEach(AppCategory.assignable) { category in
                        Text(category.displayName).tag(Optional(category))
                    }
                }
                .labelsHidden()
                .frame(width: 130)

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
            .padding(.vertical, 14)
            .background(Theme.backgroundColor)

            Divider()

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

            HStack {
                Text(String(format: NSLocalizedString("共 %lld 条规则（用户规则 → 内置正则 → 最长域名后缀）", comment: ""), Int64(filteredRules.count)))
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
            Image(systemName: rule.type == .urlRegex ? "curlybraces" : "globe")
                .font(.system(size: 13))
                .foregroundColor(.secondary.opacity(0.7))
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.pattern)
                        .font(.system(size: 12.5))
                        .lineLimit(1)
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

            CategoryTag(category: rule.category)
            ProductivityLevelBadge(level: rule.level ?? rule.category.defaultLevel)

            Button(action: action) {
                Text(NSLocalizedString(rule.isDefault ? "覆盖" : "编辑", comment: ""))
                    .font(.system(size: 11))
            }
            .buttonStyle(BorderedButtonStyle())
            .controlSize(.small)
        }
        .padding(.vertical, 6)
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
    @State private var levelOverride: ProductivityLevel? = nil

    var isEditing: Bool { existingRule != nil }
    var isEditingDefault: Bool { existingRule?.isDefault == true }
    var isMatched: Bool {
        guard !testURL.isEmpty && !pattern.isEmpty else { return false }
        return webCategorizer.testMatch(url: testURL, pattern: pattern, type: type)
    }

    init(webCategorizer: WebCategorizer, isPresented: Binding<Bool>, existingRule: WebRule?) {
        self.webCategorizer = webCategorizer
        self._isPresented = isPresented
        self.existingRule = existingRule

        _pattern = State(initialValue: existingRule?.pattern ?? "")
        _type = State(initialValue: existingRule?.type ?? .domainSuffix)
        _category = State(initialValue: existingRule?.category ?? .coding)
        _levelOverride = State(initialValue: existingRule?.level)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(NSLocalizedString(isEditingDefault ? "覆盖默认规则" : (isEditing ? "编辑规则" : "添加规则"), comment: ""))
                    .font(.headline)
                Spacer()
            }
            .padding()

            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(NSLocalizedString("匹配条件", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)

                        VStack(spacing: 10) {
                            HStack {
                                Text(NSLocalizedString("测试网址:", comment: ""))
                                    .frame(width: 72, alignment: .trailing)
                                TextField("https://example.com/path", text: $testURL)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                            }
                            HStack {
                                Text(NSLocalizedString("类型:", comment: ""))
                                    .frame(width: 72, alignment: .trailing)
                                Picker("", selection: $type) {
                                    ForEach(WebRuleType.allCases, id: \.self) { t in
                                        Text(t.displayName).tag(t)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            HStack {
                                Text(NSLocalizedString(type == .urlRegex ? "正则:" : "域名:", comment: ""))
                                    .frame(width: 72, alignment: .trailing)
                                TextField(type == .urlRegex ? "^https://.*" : "example.com", text: $pattern)
                                    .textFieldStyle(RoundedBorderTextFieldStyle())
                                if !testURL.isEmpty && !pattern.isEmpty {
                                    Image(systemName: isMatched ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .foregroundColor(isMatched ? .green : .red)
                                }
                            }
                        }
                        .padding()
                        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .cornerRadius(10)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(NSLocalizedString("分类与效率等级", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)

                        VStack(spacing: 10) {
                            HStack {
                                Text(NSLocalizedString("类别:", comment: ""))
                                    .frame(width: 72, alignment: .trailing)
                                Picker("", selection: $category) {
                                    ForEach(AppCategory.assignable) { cat in
                                        Text(cat.displayName).tag(cat)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                            HStack {
                                Text(NSLocalizedString("效率等级:", comment: ""))
                                    .frame(width: 72, alignment: .trailing)
                                Picker("", selection: $levelOverride) {
                                    Text(String(format: NSLocalizedString("跟随类别默认 (%@)", comment: ""), category.defaultLevel.shortName))
                                        .tag(Optional<ProductivityLevel>.none)
                                    ForEach(ProductivityLevel.allCases.reversed()) { lv in
                                        Text("\(lv.shortName) \(lv.displayName)").tag(Optional(lv))
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding()
                        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .cornerRadius(10)
                    }
                }
                .padding()
            }

            Divider()

            HStack(spacing: 12) {
                if isEditing && !isEditingDefault {
                    Button(NSLocalizedString("删除", comment: "")) {
                        webCategorizer.removeUserRule(id: existingRule!.id)
                        isPresented = false
                    }
                    .buttonStyle(BorderedButtonStyle())
                    .foregroundColor(.red)
                }

                Spacer()

                Button(NSLocalizedString("取消", comment: "")) {
                    isPresented = false
                }
                .buttonStyle(BorderedButtonStyle())
                .keyboardShortcut(.cancelAction)

                Button(NSLocalizedString("保存", comment: "")) {
                    if let existing = existingRule, !existing.isDefault {
                        var updatedRule = existing
                        updatedRule.pattern = pattern
                        updatedRule.type = type
                        updatedRule.category = category
                        updatedRule.level = levelOverride
                        webCategorizer.updateRule(updatedRule)
                    } else {
                        // 新建或覆盖默认规则
                        webCategorizer.addUserRule(pattern: pattern, type: type, category: category, level: levelOverride)
                    }
                    isPresented = false
                }
                .buttonStyle(BorderedProminentButtonStyle())
                .disabled(pattern.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460, height: 470)
    }
}
