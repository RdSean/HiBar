import Foundation
import SwiftUI

/// 活动类别（「做什么」）。App 和网站共用同一套类别。
///
/// v2 起从 9 个粗分类扩展为 18 个；旧版本落盘的类别字符串（development / productivity / socialMedia …）
/// 在解码时通过 `init(storedValue:)` 自动映射到新类别，历史数据和用户规则无需手动迁移。
enum AppCategory: String, CaseIterable, Identifiable, Codable {
    // 创造
    case coding                // 编码开发
    case ai                    // AI 助手
    case writing               // 文档写作
    case design                // 设计
    // 协作
    case projectManagement     // 项目管理
    case meeting               // 会议
    case messaging             // 即时通讯
    case email                 // 邮件
    // 学习
    case learning              // 学习 / 技术文档
    case reading               // 阅读资讯
    // 工具
    case remote                // 远程 / 运维
    case utilities             // 系统工具
    case files                 // 文件网盘
    // 分心
    case social                // 社交媒体
    case video                 // 视频
    case music                 // 音乐
    case games                 // 游戏
    case shopping              // 购物
    // 特殊
    case idle                  // 发呆
    case uncategorized         // 未分类

    var id: String { rawValue }

    /// 兼容旧版本的类别字符串（AppCategory v1 / WebCategory v1）
    init?(storedValue: String) {
        if let v = AppCategory(rawValue: storedValue) { self = v; return }
        switch storedValue {
        case "development": self = .coding
        case "productivity": self = .writing
        case "communication": self = .messaging
        case "entertainment": self = .video
        case "education": self = .learning
        case "utility": self = .utilities
        case "socialMedia": self = .social
        case "news": self = .reading
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AppCategory(storedValue: raw) ?? .uncategorized
    }

    /// 可供用户选择的类别（不含「发呆」）
    static var assignable: [AppCategory] { allCases.filter { $0 != .idle } }

    var displayName: String {
        switch self {
        case .coding: return NSLocalizedString("编码开发", comment: "")
        case .ai: return NSLocalizedString("AI 助手", comment: "")
        case .writing: return NSLocalizedString("文档写作", comment: "")
        case .design: return NSLocalizedString("设计", comment: "")
        case .projectManagement: return NSLocalizedString("项目管理", comment: "")
        case .meeting: return NSLocalizedString("会议", comment: "")
        case .messaging: return NSLocalizedString("即时通讯", comment: "")
        case .email: return NSLocalizedString("邮件", comment: "")
        case .learning: return NSLocalizedString("学习文档", comment: "")
        case .reading: return NSLocalizedString("阅读资讯", comment: "")
        case .remote: return NSLocalizedString("远程运维", comment: "")
        case .utilities: return NSLocalizedString("系统工具", comment: "")
        case .files: return NSLocalizedString("文件网盘", comment: "")
        case .social: return NSLocalizedString("社交媒体", comment: "")
        case .video: return NSLocalizedString("视频", comment: "")
        case .music: return NSLocalizedString("音乐", comment: "")
        case .games: return NSLocalizedString("游戏", comment: "")
        case .shopping: return NSLocalizedString("购物", comment: "")
        case .idle: return NSLocalizedString("发呆", comment: "")
        case .uncategorized: return NSLocalizedString("未分类", comment: "")
        }
    }

    /// 类别所属大类，用于分组展示
    var group: String {
        switch self {
        case .coding, .ai, .writing, .design: return NSLocalizedString("创造", comment: "")
        case .projectManagement, .meeting, .messaging, .email: return NSLocalizedString("协作", comment: "")
        case .learning, .reading: return NSLocalizedString("学习", comment: "")
        case .remote, .utilities, .files: return NSLocalizedString("工具", comment: "")
        case .social, .video, .music, .games, .shopping: return NSLocalizedString("分心", comment: "")
        case .idle, .uncategorized: return NSLocalizedString("其他", comment: "")
        }
    }

    /// 类别默认的效率等级（单个 App / 网站可以覆盖）
    var defaultLevel: ProductivityLevel {
        switch self {
        case .coding, .ai, .writing, .design: return .veryProductive
        case .projectManagement, .meeting, .learning: return .productive
        case .messaging, .email, .reading, .remote, .utilities, .files, .music, .idle, .uncategorized: return .neutral
        case .shopping: return .distracting
        case .social, .video, .games: return .veryDistracting
        }
    }

    /// 沟通类（会议 / 即时通讯 / 邮件），用于「沟通占比」
    var isCommunication: Bool {
        self == .meeting || self == .messaging || self == .email
    }

    var color: Color {
        switch self {
        case .coding: return Color(red: 0.20, green: 0.48, blue: 0.95)
        case .ai: return Color(red: 0.55, green: 0.36, blue: 0.96)
        case .writing: return Color(red: 0.13, green: 0.66, blue: 0.53)
        case .design: return Color(red: 0.93, green: 0.36, blue: 0.62)
        case .projectManagement: return Color(red: 0.10, green: 0.62, blue: 0.80)
        case .meeting: return Color(red: 0.98, green: 0.55, blue: 0.18)
        case .messaging: return Color(red: 0.62, green: 0.48, blue: 0.86)
        case .email: return Color(red: 0.45, green: 0.58, blue: 0.80)
        case .learning: return Color(red: 0.32, green: 0.40, blue: 0.86)
        case .reading: return Color(red: 0.55, green: 0.62, blue: 0.38)
        case .remote: return Color(red: 0.25, green: 0.65, blue: 0.70)
        case .utilities: return Color(red: 0.50, green: 0.60, blue: 0.68)
        case .files: return Color(red: 0.62, green: 0.55, blue: 0.45)
        case .social: return Color(red: 0.95, green: 0.45, blue: 0.20)
        case .video: return Color(red: 0.90, green: 0.25, blue: 0.30)
        case .music: return Color(red: 0.85, green: 0.40, blue: 0.75)
        case .games: return Color(red: 0.80, green: 0.20, blue: 0.45)
        case .shopping: return Color(red: 0.92, green: 0.70, blue: 0.15)
        case .idle: return Color.secondary.opacity(0.5)
        case .uncategorized: return Color.secondary
        }
    }

    var iconName: String {
        switch self {
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .ai: return "sparkles"
        case .writing: return "doc.text"
        case .design: return "paintbrush"
        case .projectManagement: return "checklist"
        case .meeting: return "video"
        case .messaging: return "bubble.left.and.bubble.right"
        case .email: return "envelope"
        case .learning: return "book"
        case .reading: return "newspaper"
        case .remote: return "display.2"
        case .utilities: return "wrench.and.screwdriver"
        case .files: return "externaldrive"
        case .social: return "person.2"
        case .video: return "play.rectangle"
        case .music: return "music.note"
        case .games: return "gamecontroller"
        case .shopping: return "cart"
        case .idle: return "zzz"
        case .uncategorized: return "questionmark.circle"
        }
    }

    /// 兼容旧调用：等级 ≥ 高效即视为「高效」
    var isProductive: Bool { defaultLevel.rawValue > 0 }
}

/// 效率等级（「有多高效」），参考 RescueTime 的五档。
enum ProductivityLevel: Int, CaseIterable, Identifiable, Codable, Comparable {
    case veryDistracting = -2
    case distracting = -1
    case neutral = 0
    case productive = 1
    case veryProductive = 2

    var id: Int { rawValue }

    static func < (lhs: ProductivityLevel, rhs: ProductivityLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(Int.self)
        self = ProductivityLevel(rawValue: max(-2, min(2, raw))) ?? .neutral
    }

    var displayName: String {
        switch self {
        case .veryProductive: return NSLocalizedString("非常高效", comment: "")
        case .productive: return NSLocalizedString("高效", comment: "")
        case .neutral: return NSLocalizedString("中性", comment: "")
        case .distracting: return NSLocalizedString("分心", comment: "")
        case .veryDistracting: return NSLocalizedString("非常分心", comment: "")
        }
    }

    var shortName: String {
        switch self {
        case .veryProductive: return "+2"
        case .productive: return "+1"
        case .neutral: return "0"
        case .distracting: return "-1"
        case .veryDistracting: return "-2"
        }
    }

    var color: Color {
        switch self {
        case .veryProductive: return Color(red: 0.11, green: 0.55, blue: 0.95)
        case .productive: return Color(red: 0.40, green: 0.72, blue: 0.98)
        case .neutral: return Color(red: 0.70, green: 0.72, blue: 0.76)
        case .distracting: return Color(red: 0.98, green: 0.58, blue: 0.48)
        case .veryDistracting: return Color(red: 0.90, green: 0.26, blue: 0.24)
        }
    }

    /// RescueTime 得分权重：非常高效 4 … 非常分心 0
    var scoreWeight: Double { Double(rawValue + 2) }
}
