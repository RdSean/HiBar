import Foundation
import SwiftUI

enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case development          // 开发
    case productivity         // 生产力
    case social               // 社交
    case entertainment        // 娱乐
    case utility              // 工具
    case idle                 // 空闲/发呆
    case uncategorized        // 未分类
    
    var id: String { self.rawValue }
    
    var displayName: String {
        let key = "category_\(self.rawValue.capitalized)"
        return NSLocalizedString(key, comment: "App Category Name")
    }
    
    var color: Color {
        switch self {
        case .development: return .blue
        case .productivity: return .green
        case .social: return .orange
        case .entertainment: return .purple
        case .utility: return .gray
        case .idle: return Color(white: 0.8) // 浅灰色表示发呆
        case .uncategorized: return .secondary
        }
    }
    
    var iconName: String {
        switch self {
        case .development: return "chevron.left.forwardslash.chevron.right"
        case .productivity: return "checkmark.circle"
        case .social: return "message"
        case .entertainment: return "gamecontroller"
        case .utility: return "wrench.and.screwdriver"
        case .idle: return "moon.zzz"
        case .uncategorized: return "questionmark.circle"
        }
    }
}
