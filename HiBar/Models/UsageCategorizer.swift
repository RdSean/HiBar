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
    
    init() {
        loadDefaultRules()
        loadUserRules()
    }
    
    func categorize(appName: String, bundleId: String?) -> AppCategory {
        if appName == "Idle" || appName == NSLocalizedString("Idle", comment: "") {
            return .idle
        }
        
        // 1. Check User Rules (Highest Priority)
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
    
    func addUserRule(appName: String, category: AppCategory) {
        userRules[appName] = category
        saveUserRules()
    }
    
    func removeUserRule(appName: String) {
        userRules.removeValue(forKey: appName)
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
    
    private func loadUserRules() {
        if let data = UserDefaults.standard.data(forKey: "UserAppRules"),
           let decoded = try? JSONDecoder().decode([String: AppCategory].self, from: data) {
            self.userRules = decoded
        }
    }
    
    private func saveUserRules() {
        if let encoded = try? JSONEncoder().encode(userRules) {
            UserDefaults.standard.set(encoded, forKey: "UserAppRules")
        }
    }
}

