import Foundation

/// 网站分类结果
struct WebClassification {
    let category: AppCategory
    let level: ProductivityLevel
    let domain: String?
}

class WebCategorizer: ObservableObject {
    /// 内置规则：域名后缀规则 + 正则规则（DefaultWebRules.json v2）
    @Published var defaultRules: [WebRule] = []
    @Published var userRules: [WebRule] = []

    // 黑名单/忽略列表（持久化）
    @Published var ignoredDomains: Set<String> = []

    /// 域名后缀 → 类别，用于「最长后缀优先」的快速查找
    private var defaultSuffixMap: [String: AppCategory] = [:]
    private var defaultRegexRules: [WebRule] = []
    private var defaultLevelOverrides: [String: ProductivityLevel] = [:]

    /// 分类结果缓存（按 URL），规则变化时清空
    private var cache: [String: WebClassification] = [:]
    private let cacheLock = NSLock()

    init() {
        loadDefaultRules()
        loadUserRules()
    }

    // MARK: - Classify

    /// 兼容旧调用
    func categorize(url: String) -> (category: WebCategory, domain: String?) {
        let c = classify(url: url)
        return (c.category, c.domain)
    }

    /// 匹配顺序：忽略列表 → 用户规则（按顺序，先命中先得）→ 内置正则 → 内置域名（最长后缀优先）→ 关键词兜底
    func classify(url: String) -> WebClassification {
        cacheLock.lock()
        if let hit = cache[url] { cacheLock.unlock(); return hit }
        cacheLock.unlock()

        let result = computeClassification(url: url)

        cacheLock.lock()
        if cache.count > 5000 { cache.removeAll(keepingCapacity: true) }
        cache[url] = result
        cacheLock.unlock()
        return result
    }

    private func computeClassification(url: String) -> WebClassification {
        let baseDomain = URLProcessor.extractDomain(from: url)
        let host = URL(string: url)?.host?.lowercased()
        /// 统计用的「站点」：默认是主域名（aliyun.com），若命中了更具体的子域名规则（devops.aliyun.com）则用子域名
        func site(_ matchedSuffix: String?) -> String? {
            guard let m = matchedSuffix, m.count > (baseDomain?.count ?? 0) else { return baseDomain }
            return m
        }
        let domain = baseDomain

        if let d = domain, ignoredDomains.contains(d) {
            return WebClassification(category: .uncategorized, level: .neutral, domain: d)
        }

        for rule in userRules where rule.matches(url: url) {
            let matched = rule.type == .urlRegex ? nil : rule.pattern.lowercased()
            return WebClassification(category: rule.category, level: rule.level ?? defaultLevel(host: host, category: rule.category), domain: site(matched))
        }

        for rule in defaultRegexRules where rule.matches(url: url) {
            return WebClassification(category: rule.category, level: rule.level ?? defaultLevel(host: host, category: rule.category), domain: domain)
        }

        if let host, let (cat, matched) = longestSuffixMatch(host: host, in: defaultSuffixMap) {
            return WebClassification(category: cat, level: defaultLevel(host: host, category: cat), domain: site(matched))
        }

        if let d = domain {
            let fallback: AppCategory? = {
                if d.contains("edu") || d.contains("learn") || d.contains("course") { return .learning }
                if d.contains("shop") || d.contains("store") || d.contains("mall") { return .shopping }
                if d.contains("news") { return .reading }
                if d.contains("docs") || d.contains("wiki") { return .learning }
                return nil
            }()
            if let fallback {
                return WebClassification(category: fallback, level: fallback.defaultLevel, domain: d)
            }
        }
        return WebClassification(category: .uncategorized, level: .neutral, domain: domain)
    }

    private func defaultLevel(host: String?, category: AppCategory) -> ProductivityLevel {
        if let host, let (lv, _) = longestSuffixMatch(host: host, in: defaultLevelOverrides) { return lv }
        return category.defaultLevel
    }

    /// host = "a.b.example.com" 依次尝试 a.b.example.com → b.example.com → example.com
    private func longestSuffixMatch<V>(host: String, in map: [String: V]) -> (V, String)? {
        var candidate = Substring(host)
        while true {
            if let v = map[String(candidate)] { return (v, String(candidate)) }
            guard let dot = candidate.firstIndex(of: ".") else { return nil }
            candidate = candidate[candidate.index(after: dot)...]
            if !candidate.contains(".") { return nil } // 不匹配裸 TLD
        }
    }

    /// 某个域名是否命中了规则（用户或内置），用于「待分类」队列
    func isKnown(domain: String) -> Bool {
        classify(url: "https://\(domain)/").category != .uncategorized
    }

    // 测试单条规则是否命中
    func testMatch(url: String, pattern: String, type: WebRuleType) -> Bool {
        let tempRule = WebRule(pattern: pattern, type: type, category: .uncategorized)
        return tempRule.matches(url: url)
    }

    private func invalidateCache() {
        cacheLock.lock(); cache.removeAll(); cacheLock.unlock()
    }

    // MARK: - Loading

    private func loadDefaultRules() {
        guard let url = Bundle.main.url(forResource: "DefaultWebRules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            print("Failed to load DefaultWebRules.json")
            return
        }

        var suffixRules: [WebRule] = []
        let domainKey = json["version"] as? Int == 2 ? "domains" : "rules"
        if let map = json[domainKey] as? [String: [String]] {
            for (catString, domains) in map {
                guard let category = AppCategory(storedValue: catString) else { continue }
                for d in domains {
                    let lower = d.lowercased()
                    defaultSuffixMap[lower] = category
                    suffixRules.append(WebRule(pattern: lower, type: .domainSuffix, category: category, isDefault: true))
                }
            }
        }
        if let regexList = json["regex"] as? [[String: Any]] {
            for item in regexList {
                guard let pattern = item["pattern"] as? String,
                      let catString = item["category"] as? String,
                      let category = AppCategory(storedValue: catString),
                      (try? NSRegularExpression(pattern: pattern)) != nil else { continue }
                let level = (item["level"] as? Int).flatMap { ProductivityLevel(rawValue: max(-2, min(2, $0))) }
                defaultRegexRules.append(WebRule(pattern: pattern, type: .urlRegex, category: category, isDefault: true, level: level))
            }
        }
        if let overrides = json["levelOverrides"] as? [String: Int] {
            for (d, v) in overrides {
                if let lv = ProductivityLevel(rawValue: max(-2, min(2, v))) { defaultLevelOverrides[d.lowercased()] = lv }
            }
        }
        self.defaultRules = defaultRegexRules + suffixRules
    }

    // MARK: - Rule Management

    func addUserRule(pattern: String, type: WebRuleType, category: WebCategory, level: ProductivityLevel? = nil) {
        if let index = userRules.firstIndex(where: { $0.pattern == pattern && $0.type == type }) {
            userRules[index].category = category
            userRules[index].level = level
        } else {
            let newRule = WebRule(pattern: pattern, type: type, category: category, level: level)
            userRules.insert(newRule, at: 0) // 新规则放在最前面
        }
        saveUserRules()
    }

    /// 仪表盘快捷操作：给某个域名设置类别 / 等级（以域名后缀规则保存）。
    /// level 传 `.some(nil)` 表示恢复为类别默认等级；不传则保持原样。
    func setDomain(_ domain: String, category: AppCategory? = nil, level: ProductivityLevel?? = nil) {
        setDomains([domain], category: category, level: level)
    }

    /// 批量设置多个域名的类别 / 等级，只触发一次缓存清理与落盘。
    func setDomains(_ domains: [String], category: AppCategory? = nil, level: ProductivityLevel?? = nil) {
        guard !domains.isEmpty else { return }
        for domain in domains {
            let existing = userRules.first(where: { $0.pattern == domain && $0.type == .domainSuffix })
            let newCategory = category ?? existing?.category ?? classify(url: "https://\(domain)/").category
            let newLevel: ProductivityLevel? = level ?? existing?.level
            if let index = userRules.firstIndex(where: { $0.pattern == domain && $0.type == .domainSuffix }) {
                userRules[index].category = newCategory
                userRules[index].level = newLevel
            } else {
                userRules.insert(WebRule(pattern: domain, type: .domainSuffix, category: newCategory, level: newLevel), at: 0)
            }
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

    func ignoreDomains(_ domains: [String]) {
        guard !domains.isEmpty else { return }
        ignoredDomains.formUnion(domains)
        saveIgnoredDomains()
    }

    func unignoreDomain(_ domain: String) {
        ignoredDomains.remove(domain)
        saveIgnoredDomains()
    }

    // MARK: - Persistence

    private func loadUserRules() {
        if let data = UserDefaults.standard.data(forKey: "UserWebRules_V2"),
           let decoded = try? JSONDecoder().decode([WebRule].self, from: data) {
            self.userRules = decoded
        } else if let data = UserDefaults.standard.data(forKey: "UserWebRules"),
                  let oldRules = try? JSONDecoder().decode([String: WebCategory].self, from: data) {
            self.userRules = oldRules.map { WebRule(pattern: $0.key, type: .domainSuffix, category: $0.value) }
            saveUserRules()
        }

        if let data = UserDefaults.standard.data(forKey: "IgnoredWebDomains"),
           let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) {
            self.ignoredDomains = decoded
        }
    }

    private func saveUserRules() {
        invalidateCache()
        if let encoded = try? JSONEncoder().encode(userRules) {
            UserDefaults.standard.set(encoded, forKey: "UserWebRules_V2")
        }
    }

    private func saveIgnoredDomains() {
        invalidateCache()
        if let encoded = try? JSONEncoder().encode(ignoredDomains) {
            UserDefaults.standard.set(encoded, forKey: "IgnoredWebDomains")
        }
    }
}
