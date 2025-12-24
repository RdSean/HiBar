import Foundation

import Foundation

protocol UsageCategorizer {
    func categorize(appName: String, bundleId: String?) -> AppCategory
}

class AppCategorizer: ObservableObject, UsageCategorizer {
    // 默认规则：AppName -> AppCategory
    @Published var defaultRules: [String: AppCategory] = [:]
    
    // 用户自定义规则：AppName -> AppCategory (持久化)
    @Published var userRules: [String: AppCategory] = [:]
    
    // 新增：用户自定义 BundleId 规则：BundleId -> AppCategory (持久化)
    // 这是为了支持“按应用选择”并解决同名应用问题
    @Published var bundleIdRules: [String: AppCategory] = [:]
    
    // 记录 AppName 到 BundleId 的映射，用于 UI 显示图标
    @Published var nameToBundleId: [String: String] = [:]
    
    init() {
        loadDefaultRules()
        loadUserRules()
    }
    
    func categorize(appName: String, bundleId: String?) -> AppCategory {
        if appName == "Idle" || appName == NSLocalizedString("Idle", comment: "") {
            return .idle
        }
        
        // 0. Check Bundle Rules (Highest Priority for specific apps)
        if let bid = bundleId, let bundleCat = bundleIdRules[bid] {
            return bundleCat
        }
        
        // 1. Check User Rules (Legacy / Name-based)
        if let userCat = userRules[appName] {
            return userCat
        }
        
        // 2. Check Default Rules (Exact Match)
        if let defaultCat = defaultRules[appName] {
            return defaultCat
        }
        
        // 3. Heuristics / Keyword Matching (Fallback)
        let lowerName = appName.lowercased()
        
        // Development
        if lowerName.contains("code") || lowerName.contains("studio") || lowerName.contains("term") || lowerName.contains("git") {
            return .development
        }
        
        // Productivity / Office
        if lowerName.contains("office") || lowerName.contains("doc") || lowerName.contains("sheet") || lowerName.contains("note") {
            return .productivity
        }
        
        // Browsers (usually mapped in default rules, but fallback here)
        if lowerName.contains("browser") || lowerName.contains("chrome") || lowerName.contains("safari") || lowerName.contains("edge") {
            return .utility // Or productivity? Let's stick to utility for browsers as tools
        }
        
        // Design
        if lowerName.contains("adobe") || lowerName.contains("design") || lowerName.contains("photo") || lowerName.contains("sketch") {
            return .design
        }
        
        // Communication
        if lowerName.contains("mail") || lowerName.contains("chat") || lowerName.contains("talk") || lowerName.contains("meet") {
            return .communication
        }
        
        return .uncategorized
    }
    
    // MARK: - Rule Management
    
    func addUserRule(appName: String, bundleId: String?, category: AppCategory) {
        // 总是保存一份 name 规则以兼容旧逻辑和无 bundleId 的情况
        userRules[appName] = category
        
        // 如果有 bundleId，额外保存一份精确规则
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
        saveUserRules()
    }
    
    // MARK: - Persistence & Loading
    
    private func loadDefaultRules() {
        guard let url = Bundle.main.url(forResource: "DefaultAppRules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rulesMap = json["rules"] as? [String: [String]] else {
            print("Failed to load DefaultAppRules.json")
            return
        }
        
        var loaded: [String: AppCategory] = [:]
        for (catString, apps) in rulesMap {
            if let category = AppCategory(rawValue: catString) {
                for app in apps {
                    loaded[app] = category
                }
            }
        }
        self.defaultRules = loaded
    }
    
    private func saveUserRules() {
        let rules = userRules.mapValues { $0.rawValue }
        UserDefaults.standard.set(rules, forKey: "UserRules")
        
        let bRules = bundleIdRules.mapValues { $0.rawValue }
        UserDefaults.standard.set(bRules, forKey: "UserBundleRules")
        
        UserDefaults.standard.set(nameToBundleId, forKey: "UserNameToBundleId")
    }
    
    private func loadUserRules() {
        if let savedRules = UserDefaults.standard.dictionary(forKey: "UserRules") as? [String: String] {
            userRules = savedRules.compactMapValues { AppCategory(rawValue: $0) }
        }
        
        if let savedBRules = UserDefaults.standard.dictionary(forKey: "UserBundleRules") as? [String: String] {
            bundleIdRules = savedBRules.compactMapValues { AppCategory(rawValue: $0) }
        }
        
        if let savedMapping = UserDefaults.standard.dictionary(forKey: "UserNameToBundleId") as? [String: String] {
            nameToBundleId = savedMapping
        }
    }
}

