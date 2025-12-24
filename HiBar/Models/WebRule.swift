import Foundation

enum WebRuleType: String, Codable, CaseIterable {
    case domainSuffix = "DOMAIN-SUFFIX"
    case domain = "DOMAIN"
    case urlRegex = "URL-REGEX"
    
    var displayName: String {
        return self.rawValue
    }
}

struct WebRule: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var pattern: String
    var type: WebRuleType
    var category: WebCategory
    var isDefault: Bool = false
    
    static func == (lhs: WebRule, rhs: WebRule) -> Bool {
        return lhs.pattern == rhs.pattern && lhs.type == rhs.type && lhs.category == rhs.category && lhs.isDefault == rhs.isDefault
    }
    
    func matches(url urlString: String) -> Bool {
        guard let url = URL(string: urlString), let host = url.host?.lowercased() else {
            return false
        }
        
        switch type {
        case .domain:
            return host == pattern.lowercased()
            
        case .domainSuffix:
            let lowerPattern = pattern.lowercased()
            return host == lowerPattern || host.hasSuffix("." + lowerPattern)
            
        case .urlRegex:
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return false
            }
            let range = NSRange(location: 0, length: urlString.utf16.count)
            return regex.firstMatch(in: urlString, options: [], range: range) != nil
        }
    }
}
