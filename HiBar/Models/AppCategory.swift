import Foundation
import SwiftUI

enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case development          // 开发
    case productivity         // 生产力
    case social               // 社交
    case communication        // 通讯
    case entertainment        // 娱乐
    case design               // 设计
    case education            // 教育
    case shopping             // 购物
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
        case .communication: return .purple // 更改为紫色
        case .entertainment: return .red // 更改为红色
        case .design: return .pink
        case .education: return .indigo
        case .shopping: return .yellow
        case .utility: return .cyan // 更改为青色
        case .idle: return Color.secondary.opacity(0.5)
        case .uncategorized: return .secondary
        }
    }
    
    var iconName: String {
        switch self {
        case .development: return "chevron.left.forwardslash.chevron.right"
        case .productivity: return "checkmark.circle"
        case .social: return "message"
        case .communication: return "bubble.left.and.bubble.right"
        case .entertainment: return "gamecontroller"
        case .design: return "paintbrush"
        case .education: return "book"
        case .shopping: return "cart"
        case .utility: return "wrench.and.screwdriver"
        case .idle: return "zzz"
        case .uncategorized: return "questionmark.circle"
        }
    }
    
    var isProductive: Bool {
        switch self {
        case .development, .productivity, .design, .education, .communication:
            return true
        default:
            return false
        }
    }
}
