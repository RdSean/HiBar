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
    /// v1 存的是 WebCategory 字符串（coding / socialMedia …），解码时自动映射到 AppCategory
    var category: WebCategory
    var isDefault: Bool = false
    /// 效率等级覆盖；nil 表示使用类别默认等级
    var level: ProductivityLevel? = nil

    static func == (lhs: WebRule, rhs: WebRule) -> Bool {
        return lhs.pattern == rhs.pattern && lhs.type == rhs.type && lhs.category == rhs.category
            && lhs.isDefault == rhs.isDefault && lhs.level == rhs.level
    }

    private static var regexCache: [String: NSRegularExpression] = [:]
    private static let regexLock = NSLock()

    private static func regex(for pattern: String) -> NSRegularExpression? {
        regexLock.lock(); defer { regexLock.unlock() }
        if let cached = regexCache[pattern] { return cached }
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        regexCache[pattern] = re
        return re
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
            guard let regex = Self.regex(for: pattern) else { return false }
            let range = NSRange(location: 0, length: urlString.utf16.count)
            return regex.firstMatch(in: urlString, options: [], range: range) != nil
        }
    }
}
