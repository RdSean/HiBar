import Foundation

protocol UsageCategorizer {
    func categorize(appName: String, bundleId: String?) -> AppCategory
}

/// App 分类器。
///
/// 匹配顺序：用户 bundleId 规则 → 用户名称规则 → 内置 bundleId → 内置 bundleId 前缀 → 内置名称 → 关键词兜底。
/// v1 只按「显示名」匹配，中文系统下「Safari浏览器」「日历」「微信」都对不上；v2 以 bundleId 为主。
class AppCategorizer: ObservableObject, UsageCategorizer {
    // 内置规则（DefaultAppRules.json v2）
    private(set) var defaultBundleRules: [String: AppCategory] = [:]
    private(set) var defaultPrefixRules: [(prefix: String, category: AppCategory)] = []
    @Published var defaultRules: [String: AppCategory] = [:]          // 名称 → 类别（兼容旧属性名）
    private(set) var defaultLevelOverrides: [String: ProductivityLevel] = [:]

    // 用户规则（持久化）
    @Published var userRules: [String: AppCategory] = [:]             // AppName → 类别
    @Published var bundleIdRules: [String: AppCategory] = [:]         // BundleId → 类别
    @Published var nameToBundleId: [String: String] = [:]
    /// 用户效率等级覆盖：key = bundleId，无 bundleId 时为 "name:<AppName>"
    @Published var levelRules: [String: ProductivityLevel] = [:]

    /// 浏览器不按 App 分类，而是按网站分类；拿不到网址时归为「系统工具」
    static let browserBundleIds: Set<String> = BrowserType.allBundleIds

    init() {
        loadDefaultRules()
        loadUserRules()
    }

    // MARK: - Classify

    func categorize(appName: String, bundleId: String?) -> AppCategory {
        if appName == "Idle" || appName == NSLocalizedString("Idle", comment: "") {
            return .idle
        }
        if let bid = bundleId, let cat = bundleIdRules[bid] { return cat }
        if let cat = userRules[appName] { return cat }
        if let bid = bundleId {
            if let cat = defaultBundleRules[bid] { return cat }
            if Self.browserBundleIds.contains(bid) { return .utilities }
            if let hit = defaultPrefixRules.first(where: { bid.hasPrefix($0.prefix) }) { return hit.category }
        }
        if let cat = defaultRules[appName] { return cat }
        return heuristicCategory(appName: appName, bundleId: bundleId)
    }

    /// 效率等级：用户覆盖 → 内置覆盖 → 类别默认
    func level(appName: String, bundleId: String?, category: AppCategory? = nil) -> ProductivityLevel {
        let cat = category ?? categorize(appName: appName, bundleId: bundleId)
        if cat == .idle { return .neutral }
        if let key = Self.levelKey(appName: appName, bundleId: bundleId), let lv = levelRules[key] { return lv }
        if let bid = bundleId, let lv = defaultLevelOverrides[bid] { return lv }
        return cat.defaultLevel
    }

    /// 是否命中了任何规则（内置 / 用户），用于「待分类」队列
    func isKnown(appName: String, bundleId: String?) -> Bool {
        categorize(appName: appName, bundleId: bundleId) != .uncategorized
    }

    private func heuristicCategory(appName: String, bundleId: String?) -> AppCategory {
        let name = appName.lowercased()
        let bid = (bundleId ?? "").lowercased()
        func any(_ words: [String]) -> Bool { words.contains { name.contains($0) || bid.contains($0) } }

        if any(["xcode", "code", "studio", "term", "git", "ide", "intellij", "jetbrains", "docker", "sql", "postman"]) { return .coding }
        if any(["chatgpt", "claude", "gemini", "copilot", "kimi", "deepseek", "doubao", "豆包", "通义", "openai"]) { return .ai }
        if any(["word", "excel", "powerpoint", "office", "wps", "pages", "numbers", "keynote", "notion", "obsidian", "note", "pdf", "文档", "笔记"]) { return .writing }
        if any(["figma", "sketch", "adobe", "photoshop", "design", "pixelmator", "设计"]) { return .design }
        if any(["meeting", "zoom", "会议", "teams", "webex"]) { return .meeting }
        if any(["mail", "邮件", "outlook", "foxmail"]) { return .email }
        if any(["chat", "talk", "wechat", "微信", "qq", "slack", "discord", "telegram", "钉钉", "飞书", "lark"]) { return .messaging }
        if any(["music", "音乐", "spotify"]) { return .music }
        if any(["video", "player", "视频", "影音"]) { return .video }
        if any(["remote", "vnc", "desk", "远程", "向日葵"]) { return .remote }
        if any(["网盘", "drive", "cloud", "nas"]) { return .files }
        return .uncategorized
    }

    // MARK: - Rule Management

    func addUserRule(appName: String, bundleId: String?, category: AppCategory) {
        userRules[appName] = category
        if let bid = bundleId {
            bundleIdRules[bid] = category
            nameToBundleId[appName] = bid
        }
        saveUserRules()
    }

    func removeUserRule(appName: String, bundleId: String?) {
        userRules.removeValue(forKey: appName)
        nameToBundleId.removeValue(forKey: appName)
        if let bid = bundleId {
            bundleIdRules.removeValue(forKey: bid)
        }
        if let key = Self.levelKey(appName: appName, bundleId: bundleId) {
            levelRules.removeValue(forKey: key)
        }
        saveUserRules()
    }

    /// 设置单个 App 的效率等级；传 nil 恢复为类别默认
    func setLevel(_ level: ProductivityLevel?, appName: String, bundleId: String?) {
        guard let key = Self.levelKey(appName: appName, bundleId: bundleId) else { return }
        if let level { levelRules[key] = level } else { levelRules.removeValue(forKey: key) }
        if let bid = bundleId { nameToBundleId[appName] = bid }
        saveUserRules()
    }

    func hasUserRule(appName: String, bundleId: String?) -> Bool {
        if let bid = bundleId, bundleIdRules[bid] != nil { return true }
        if userRules[appName] != nil { return true }
        if let key = Self.levelKey(appName: appName, bundleId: bundleId), levelRules[key] != nil { return true }
        return false
    }

    static func levelKey(appName: String, bundleId: String?) -> String? {
        if let bid = bundleId, !bid.isEmpty { return bid }
        return appName.isEmpty ? nil : "name:\(appName)"
    }

    // MARK: - Persistence & Loading

    private func loadDefaultRules() {
        guard let url = Bundle.main.url(forResource: "DefaultAppRules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            print("Failed to load DefaultAppRules.json")
            return
        }

        func categoryMap(_ key: String) -> [String: AppCategory] {
            guard let map = json[key] as? [String: [String]] else { return [:] }
            var result: [String: AppCategory] = [:]
            for (catString, items) in map {
                guard let category = AppCategory(storedValue: catString) else { continue }
                for item in items { result[item] = category }
            }
            return result
        }

        if json["version"] as? Int == 2 {
            defaultBundleRules = categoryMap("bundleIds")
            defaultPrefixRules = categoryMap("bundlePrefixes")
                .map { (prefix: $0.key, category: $0.value) }
                .sorted { $0.prefix.count > $1.prefix.count } // 长前缀优先
            defaultRules = categoryMap("names")
            if let overrides = json["levelOverrides"] as? [String: Int] {
                defaultLevelOverrides = overrides.compactMapValues { ProductivityLevel(rawValue: max(-2, min(2, $0))) }
            }
        } else {
            // v1：{"rules": {"category": [AppName]}}
            defaultRules = categoryMap("rules")
        }
    }

    private func saveUserRules() {
        UserDefaults.standard.set(userRules.mapValues { $0.rawValue }, forKey: "UserRules")
        UserDefaults.standard.set(bundleIdRules.mapValues { $0.rawValue }, forKey: "UserBundleRules")
        UserDefaults.standard.set(nameToBundleId, forKey: "UserNameToBundleId")
        UserDefaults.standard.set(levelRules.mapValues { $0.rawValue }, forKey: "UserAppLevelRules")
    }

    private func loadUserRules() {
        // AppCategory(storedValue:) 兼容 v1 的类别字符串（development / productivity …）
        if let saved = UserDefaults.standard.dictionary(forKey: "UserRules") as? [String: String] {
            userRules = saved.compactMapValues { AppCategory(storedValue: $0) }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "UserBundleRules") as? [String: String] {
            bundleIdRules = saved.compactMapValues { AppCategory(storedValue: $0) }
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "UserNameToBundleId") as? [String: String] {
            nameToBundleId = saved
        }
        if let saved = UserDefaults.standard.dictionary(forKey: "UserAppLevelRules") as? [String: Int] {
            levelRules = saved.compactMapValues { ProductivityLevel(rawValue: $0) }
        }
    }
}
