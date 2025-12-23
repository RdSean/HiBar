import Foundation

protocol UsageCategorizer {
    func categorize(appName: String, bundleId: String?) -> AppCategory
}

class RuleBasedCategorizer: UsageCategorizer {
    private let rules: [String: AppCategory] = [
        "Xcode": .development,
        "Cursor": .development,
        "Trae": .development,
        "VS Code": .development,
        "Visual Studio Code": .development,
        "Terminal": .development,
        "iTerm2": .development,
        
        "Safari": .productivity,
        "Google Chrome": .productivity,
        "Arc": .productivity,
        "Microsoft Edge": .productivity,
        "Mail": .productivity,
        "Calendar": .productivity,
        "Notes": .productivity,
        "Finder": .productivity,
        
        "WeChat": .social,
        "微信": .social,
        "Telegram": .social,
        "Discord": .social,
        "Slack": .social,
        
        "Music": .entertainment,
        "Spotify": .entertainment,
        "NetEaseMusic": .entertainment,
        "Steam": .entertainment,
        
        "System Settings": .utility,
        "Activity Monitor": .utility
    ]
    
    func categorize(appName: String, bundleId: String?) -> AppCategory {
        if appName == "Idle" || appName == NSLocalizedString("Idle", comment: "") {
            return .idle
        }

        // 1. Try exact match by name
        if let category = rules[appName] {
            return category
        }
        
        // 2. Try partial match (case insensitive)
        let lowerName = appName.lowercased()
        if lowerName.contains("code") || lowerName.contains("studio") || lowerName.contains("term") {
            return .development
        }
        
        if lowerName.contains("browser") || lowerName.contains("mail") {
            return .productivity
        }
        
        return .uncategorized
    }
}
