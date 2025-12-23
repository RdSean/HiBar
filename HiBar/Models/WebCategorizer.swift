import Foundation

class WebCategorizer: ObservableObject {
    // 预设规则：Domain -> WebCategory
    @Published var domainRules: [String: WebCategory] = [:]
    
    // 用户自定义规则（持久化在 UserDefaults）
    @Published var userRules: [String: WebCategory] = [:]
    
    // 黑名单/忽略列表（持久化）
    @Published var ignoredDomains: Set<String> = []
    
    init() {
        loadDefaultRules()
        loadUserRules()
    }
    
    // 核心分类方法
    func categorize(url: String) -> (category: WebCategory, domain: String?) {
        // ... (unchanged logic) ...
        // 1. 提取 Domain (eTLD+1)
        guard let domain = URLProcessor.extractDomain(from: url) else {
            return (.uncategorized, nil)
        }
        
        // 2. 检查忽略列表
        if ignoredDomains.contains(domain) {
            return (.uncategorized, nil) // 或者返回特定的 .ignored 类型
        }
        
        // 3. 检查用户自定义规则 (优先)
        if let userCat = userRules[domain] {
            return (userCat, domain)
        }
        
        // 4. 检查预设规则
        if let preCat = domainRules[domain] {
            return (preCat, domain)
        }
        
        // 5. 简单的关键词启发式兜底 (Regex / Contains)
        if domain.contains("edu") || domain.contains("learn") { return (.learning, domain) }
        if domain.contains("shop") || domain.contains("store") { return (.shopping, domain) }
        if domain.contains("news") { return (.news, domain) }
        
        return (.uncategorized, domain)
    }
    
    private func loadDefaultRules() {
        guard let url = Bundle.main.url(forResource: "DefaultWebRules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rulesMap = json["rules"] as? [String: [String]] else {
            print("Failed to load DefaultWebRules.json")
            return
        }
        
        var loadedRules: [String: WebCategory] = [:]
        for (categoryString, domains) in rulesMap {
            // 注意：这里需要处理 socialMedia 这种特殊命名，或者依赖 WebCategory(rawValue:) 的准确性
            // JSON 中的 key 应该是 "coding", "socialMedia" 等，必须与 enum rawValue 匹配
            if let category = WebCategory(rawValue: categoryString) {
                for domain in domains {
                    loadedRules[domain] = category
                }
            }
        }
        self.domainRules = loadedRules
    }
    
    // ... (rest of the file: addUserRule, removeUserRule, ignoreDomain, unignoreDomain, persistence) ...
    
    // MARK: - Rule Management
    
    func addUserRule(domain: String, category: WebCategory) {
        userRules[domain] = category
        saveUserRules()
    }
    
    func removeUserRule(domain: String) {
        userRules.removeValue(forKey: domain)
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
        if let data = UserDefaults.standard.data(forKey: "UserWebRules"),
           let decoded = try? JSONDecoder().decode([String: WebCategory].self, from: data) {
            self.userRules = decoded
        }
        if let data = UserDefaults.standard.data(forKey: "IgnoredWebDomains"),
           let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) {
            self.ignoredDomains = decoded
        }
    }
    
    private func saveUserRules() {
        if let encoded = try? JSONEncoder().encode(userRules) {
            UserDefaults.standard.set(encoded, forKey: "UserWebRules")
        }
    }
    
    private func saveIgnoredDomains() {
        if let encoded = try? JSONEncoder().encode(ignoredDomains) {
            UserDefaults.standard.set(encoded, forKey: "IgnoredWebDomains")
        }
    }
}
