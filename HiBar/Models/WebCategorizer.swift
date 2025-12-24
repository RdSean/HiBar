import Foundation

class WebCategorizer: ObservableObject {
    // 新版规则列表：按顺序匹配
    @Published var defaultRules: [WebRule] = []
    @Published var userRules: [WebRule] = []
    
    // 黑名单/忽略列表（持久化）
    @Published var ignoredDomains: Set<String> = []
    
    init() {
        loadDefaultRules()
        loadUserRules()
    }
    
    // 核心分类方法
    func categorize(url: String) -> (category: WebCategory, domain: String?) {
        // 1. 提取 Domain 用于辅助显示和忽略检查
        let domain = URLProcessor.extractDomain(from: url)
        
        // 2. 检查忽略列表
        if let d = domain, ignoredDomains.contains(d) {
            return (.uncategorized, d)
        }
        
        // 3. 检查用户自定义规则 (优先，First Match Wins)
        for rule in userRules {
            if rule.matches(url: url) {
                return (rule.category, domain)
            }
        }
        
        // 4. 检查预设规则
        for rule in defaultRules {
            if rule.matches(url: url) {
                return (rule.category, domain)
            }
        }
        
        // 5. 简单的关键词启发式兜底 (Regex / Contains)
        if let d = domain {
            if d.contains("edu") || d.contains("learn") { return (.learning, d) }
            if d.contains("shop") || d.contains("store") { return (.shopping, d) }
            if d.contains("news") { return (.news, d) }
        }
        
        return (.uncategorized, domain)
    }
    
    // 测试单条规则是否命中
    func testMatch(url: String, pattern: String, type: WebRuleType) -> Bool {
        let tempRule = WebRule(pattern: pattern, type: type, category: .uncategorized)
        return tempRule.matches(url: url)
    }
    
    private func loadDefaultRules() {
        guard let url = Bundle.main.url(forResource: "DefaultWebRules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rulesMap = json["rules"] as? [String: [String]] else {
            print("Failed to load DefaultWebRules.json")
            return
        }
        
        var loadedRules: [WebRule] = []
        for (categoryString, domains) in rulesMap {
            if let category = WebCategory(rawValue: categoryString) {
                for domain in domains {
                    // 默认规则统一视为 DOMAIN-SUFFIX
                    loadedRules.append(WebRule(pattern: domain, type: .domainSuffix, category: category, isDefault: true))
                }
            }
        }
        self.defaultRules = loadedRules
    }
    
    // MARK: - Rule Management
    
    func addUserRule(pattern: String, type: WebRuleType, category: WebCategory) {
        // 如果已存在相同的 pattern 和 type，则更新 category
        if let index = userRules.firstIndex(where: { $0.pattern == pattern && $0.type == type }) {
            userRules[index].category = category
        } else {
            let newRule = WebRule(pattern: pattern, type: type, category: category)
            userRules.insert(newRule, at: 0) // 新规则放在最前面
        }
        saveUserRules()
    }
    
    func updateRule(_ rule: WebRule) {
        if let index = userRules.firstIndex(where: { $0.id == rule.id }) {
            userRules[index] = rule
            saveUserRules()
        }
    }
    
    func removeUserRule(id: UUID) {
        userRules.removeAll(where: { $0.id == id })
        saveUserRules()
    }
    
    func ignoreDomain(_ domain: String) {
        ignoredDomains.insert(domain)
        saveIgnoredDomains()
    }
    
    func unignoreDomain(_ domain: String) {
        ignoredDomains.remove(domain)
        saveIgnoredDomains()
    }
    
    // MARK: - Persistence
    
    private func loadUserRules() {
        // 尝试加载新格式
        if let data = UserDefaults.standard.data(forKey: "UserWebRules_V2"),
           let decoded = try? JSONDecoder().decode([WebRule].self, from: data) {
            self.userRules = decoded
        } else {
            // 兼容旧格式迁移
            if let data = UserDefaults.standard.data(forKey: "UserWebRules"),
               let oldRules = try? JSONDecoder().decode([String: WebCategory].self, from: data) {
                self.userRules = oldRules.map { WebRule(pattern: $0.key, type: .domainSuffix, category: $0.value) }
                saveUserRules() // 立即保存为新格式
            }
        }
        
        if let data = UserDefaults.standard.data(forKey: "IgnoredWebDomains"),
           let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) {
            self.ignoredDomains = decoded
        }
    }
    
    private func saveUserRules() {
        if let encoded = try? JSONEncoder().encode(userRules) {
            UserDefaults.standard.set(encoded, forKey: "UserWebRules_V2")
        }
    }
    
    private func saveIgnoredDomains() {
        if let encoded = try? JSONEncoder().encode(ignoredDomains) {
            UserDefaults.standard.set(encoded, forKey: "IgnoredWebDomains")
        }
    }
}
