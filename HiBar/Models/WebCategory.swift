import Foundation
import SwiftUI

// 扩展 AppCategory，通过映射逻辑支持 WebCategory
// 注意：WebCategory 本身不是顶层分类，它只是一种“来源分类”，最终需要映射到 AppCategory

enum WebCategory: String, Codable, CaseIterable, Identifiable {
    case coding         // 代码托管、文档
    case learning       // 学习、课程
    case socialMedia    // 社交媒体
    case video          // 视频
    case music          // 音乐
    case news           // 新闻阅读
    case shopping       // 购物
    case design         // 设计
    case communication  // 邮件、聊天
    case utility        // 搜索、工具
    case uncategorized  // 未分类
    
    var id: String { self.rawValue }
    
    var displayName: String {
        let raw = self.rawValue
        // 专门处理 socialMedia 这种驼峰命名的情况，将其转为首字母大写的 WebCategory_SocialMedia
        let capitalized: String
        if raw == "socialMedia" {
            capitalized = "SocialMedia"
        } else {
            capitalized = raw.prefix(1).uppercased() + raw.dropFirst()
        }
        let key = "WebCategory_\(capitalized)"
        return NSLocalizedString(key, comment: "Web Category Name")
    }
    
    // 映射到顶层 AppCategory
    var appCategory: AppCategory {
        switch self {
        case .coding: return .development
        case .learning: return .productivity
        case .socialMedia: return .social
        case .video, .music: return .entertainment
        case .news: return .productivity // 归为生产力或休闲看个人定义，暂归生产力/阅读
        case .shopping: return .utility
        case .design: return .productivity
        case .communication: return .productivity // 或 social，视具体情况，邮件通常算生产力
        case .utility: return .utility
        case .uncategorized: return .uncategorized
        }
    }
}
