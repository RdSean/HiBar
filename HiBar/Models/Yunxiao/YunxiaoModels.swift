import Foundation
import SwiftUI

// MARK: - 用户 / 组织

/// `GET /oapi/v1/platform/user` 响应
struct YunxiaoUser: Codable {
    let id: String
    let name: String
    let email: String?
    let lastOrganization: String?
}

/// `GET /oapi/v1/platform/organizations` 数组元素
struct YunxiaoOrganization: Codable {
    let id: String
    let name: String
}

// MARK: - 项目

/// `projects:search` 数组元素（只取用得到的字段）
struct YunxiaoProject: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let customCode: String?

    static func == (lhs: YunxiaoProject, rhs: YunxiaoProject) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - 工作项

/// 工作项类别：与云效首页 tab 对应（需求 / 缺陷 / 任务）
enum YunxiaoCategory: String, CaseIterable, Identifiable {
    case req = "Req"
    case bug = "Bug"
    case task = "Task"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .req: return NSLocalizedString("Requirement", comment: "需求")
        case .bug: return NSLocalizedString("Defect", comment: "缺陷")
        case .task: return NSLocalizedString("Task", comment: "任务")
        }
    }

    /// 面板里用的中文名（与子 Tab 一致）
    var chineseName: String {
        switch self {
        case .req: return NSLocalizedString("需求", comment: "需求")
        case .bug: return NSLocalizedString("缺陷", comment: "缺陷")
        case .task: return NSLocalizedString("任务", comment: "任务")
        }
    }
}

/// `GET .../projects/{id}/workitemTypes` 数组元素（新建工作项时需要类型 id）
struct YunxiaoWorkitemType: Codable, Hashable {
    let id: String
    let name: String?
    let categoryId: String?
    let defaultType: Bool?
    let enable: Bool?
}

/// 嵌套的用户/状态/空间/类型对象
struct YunxiaoNamedRef: Codable, Hashable {
    let id: String?
    let name: String?
    let displayName: String?
}

/// `workitems:search` 数组元素
struct YunxiaoWorkItem: Codable, Identifiable, Hashable {
    let id: String
    let subject: String?
    let serialNumber: String?
    let status: YunxiaoNamedRef?
    let space: YunxiaoNamedRef?
    let workitemType: YunxiaoNamedRef?
    let assignedTo: YunxiaoNamedRef?
    let categoryId: String?
    let customFieldValues: [YunxiaoCustomField]?
    /// 描述（仅 GetWorkItem 详情接口返回；列表搜索不含此字段）。
    /// 是一段 JSON 字符串，含 htmlValue / jsonMLValue。
    let description: String?

    /// 标题，缺省占位
    var title: String { subject?.isEmpty == false ? subject! : NSLocalizedString("(Untitled)", comment: "无标题") }

    /// 状态显示名（待处理 / 测试中 / 已完成 …）
    var statusName: String { status?.displayName ?? status?.name ?? "" }

    /// 所属项目名
    var projectName: String { space?.name ?? "" }

    /// 责任人名
    var assigneeName: String { assignedTo?.displayName ?? assignedTo?.name ?? "" }

    /// 云效控制台原始链接（用 serialNumber，回退 id）
    var webURL: URL? {
        let key = (serialNumber?.isEmpty == false) ? serialNumber! : id
        return URL(string: "https://devops.aliyun.com/projex/workitem/\(key)")
    }

    /// 优先级（从自定义字段里解析）
    var priority: String? {
        customFieldValues?.first(where: { $0.fieldId == "priority" })?.values?.first?.displayValue
    }

    /// 是否处于"已完成/已关闭"这类终态（用于默认过滤）
    var isClosed: Bool {
        let s = statusName
        return s.contains("完成") || s.contains("关闭") || s.contains("Done") || s.contains("Closed")
    }

    static func == (lhs: YunxiaoWorkItem, rhs: YunxiaoWorkItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 自定义字段（优先级等）
struct YunxiaoCustomField: Codable, Hashable {
    let fieldId: String?
    let fieldName: String?
    let values: [YunxiaoCustomFieldValue]?
}

struct YunxiaoCustomFieldValue: Codable, Hashable {
    let identifier: String?
    let displayValue: String?
}

// MARK: - 项目成员

/// `GET .../projects/{pid}/members` 数组元素
struct YunxiaoMember: Codable, Hashable, Identifiable {
    let userId: String
    let userName: String?
    let userAvatar: String?
    let roleName: String?

    var id: String { userId }
    var displayName: String { userName ?? userId }
}

// MARK: - 工作流状态全集

/// `.../workitemTypes/{typeId}/workflows` 里 statuses 数组元素
struct YunxiaoWorkflowStatus: Codable, Hashable {
    let id: String?
    let name: String?
    let nameEn: String?
    let color: String?
    let order: Int?

    var displayName: String { name ?? nameEn ?? id ?? "" }
}

/// workflows 接口响应
struct YunxiaoWorkflow: Codable {
    let statuses: [YunxiaoWorkflowStatus]?
    let defaultStatusId: String?
}

// MARK: - 描述解析

extension YunxiaoWorkItem {
    /// 把 description（JSON 字符串，含 htmlValue）解析为纯文本。
    var descriptionPlainText: String? {
        guard let raw = description, !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let html = obj["htmlValue"] as? String, !html.isEmpty {
            return YunxiaoWorkItem.stripHTML(html)
        }
        return nil
    }

    /// 极简 HTML → 纯文本：去标签、还原常见实体、压缩空行。
    static func stripHTML(_ html: String) -> String {
        var s = html
        // 块级标签转换行
        for tag in ["</p>", "</div>", "<br>", "<br/>", "<br />", "</li>"] {
            s = s.replacingOccurrences(of: tag, with: "\n")
        }
        // 去掉其余标签
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // 常见实体
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        // 压缩多余空行
        s = s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 状态配色

extension YunxiaoWorkItem {
    /// 根据状态名给出彩色 pill 颜色，未知状态用灰色
    var statusColor: Color {
        let s = statusName
        if s.contains("完成") || s.contains("Done") { return .green }
        if s.contains("测试") || s.contains("Test") { return .orange }
        if s.contains("进行") || s.contains("处理中") || s.contains("Progress") { return .blue }
        if s.contains("待") || s.contains("To Do") || s.contains("Todo") { return .secondary }
        if s.contains("关闭") || s.contains("Closed") { return .gray }
        return .secondary
    }
}
