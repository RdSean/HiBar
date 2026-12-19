import Foundation
import Combine

/// 云效服务错误
enum YunxiaoError: Error, LocalizedError {
    case notConfigured
    case invalidResponse
    case httpError(Int, String)
    case networkError(Error)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let msg):
            return msg
        case .notConfigured:
            return NSLocalizedString("Yunxiao token not configured", comment: "未配置令牌")
        case .invalidResponse:
            return NSLocalizedString("Invalid response", comment: "无效响应")
        case .httpError(let code, let msg):
            // 云效错误体一般是 {"errorCode": "...", "errorMessage": "..."}，优先展示 errorMessage
            if let data = msg.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let text = (obj["errorMessage"] ?? obj["message"]) as? String, !text.isEmpty {
                return "HTTP \(code): \(text)"
            }
            return "HTTP \(code): \(msg)"
        case .networkError(let error):
            return "\(NSLocalizedString("Network error", comment: "网络错误")): \(error.localizedDescription)"
        }
    }
}

/// 云效「我负责的工作项」数据服务。
/// 仿 GoldPriceService：单例 ObservableObject + 定时刷新 + @Published 状态。
@MainActor
class YunxiaoService: ObservableObject {
    static let shared = YunxiaoService()

    // MARK: - 配置（持久化）

    private let keychainAccount = "yunxiao-pat"
    /// 令牌走 Keychain，不落 UserDefaults 明文。
    var token: String? {
        get { KeychainHelper.read(account: keychainAccount) }
        set {
            if let v = newValue, !v.isEmpty {
                KeychainHelper.save(v, account: keychainAccount)
            } else {
                KeychainHelper.delete(account: keychainAccount)
            }
        }
    }

    /// 验证令牌后写入，免去每次刷新都查 user/org。
    @Published var userId: String = UserDefaults.standard.string(forKey: "yunxiaoUserId") ?? "" {
        didSet { UserDefaults.standard.set(userId, forKey: "yunxiaoUserId") }
    }
    @Published var userName: String = UserDefaults.standard.string(forKey: "yunxiaoUserName") ?? "" {
        didSet { UserDefaults.standard.set(userName, forKey: "yunxiaoUserName") }
    }
    @Published var orgId: String = UserDefaults.standard.string(forKey: "yunxiaoOrgId") ?? "" {
        didSet { UserDefaults.standard.set(orgId, forKey: "yunxiaoOrgId") }
    }
    @Published var orgName: String = UserDefaults.standard.string(forKey: "yunxiaoOrgName") ?? "" {
        didSet { UserDefaults.standard.set(orgName, forKey: "yunxiaoOrgName") }
    }

    /// 要追踪的项目 id 列表（JSON 编码存 UserDefaults）。
    @Published var trackedProjectIds: [String] = {
        guard let data = UserDefaults.standard.data(forKey: "yunxiaoTrackedProjectIds"),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return ids
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(trackedProjectIds) {
                UserDefaults.standard.set(data, forKey: "yunxiaoTrackedProjectIds")
            }
        }
    }

    /// 刷新间隔（秒），默认 5 分钟。
    @Published var refreshInterval: TimeInterval = {
        let v = UserDefaults.standard.double(forKey: "yunxiaoRefreshInterval")
        return v > 0 ? v : 5 * 60
    }() {
        didSet { UserDefaults.standard.set(refreshInterval, forKey: "yunxiaoRefreshInterval") }
    }

    /// 是否隐藏已完成/已关闭项（默认隐藏，和云效首页一致）。
    @Published var hideClosed: Bool = UserDefaults.standard.bool(forKey: "yunxiaoHideClosed") {
        didSet { UserDefaults.standard.set(hideClosed, forKey: "yunxiaoHideClosed") }
    }

    @Published var showOnlyAssignedToMe: Bool = {
        let hasStoredValue = UserDefaults.standard.object(forKey: "yunxiaoShowOnlyAssignedToMe") != nil
        return hasStoredValue ? UserDefaults.standard.bool(forKey: "yunxiaoShowOnlyAssignedToMe") : true
    }() {
        didSet { UserDefaults.standard.set(showOnlyAssignedToMe, forKey: "yunxiaoShowOnlyAssignedToMe") }
    }

    // MARK: - 运行时状态

    @Published var workItems: [YunxiaoWorkItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastFetchTime: Date?

    var isConfigured: Bool {
        (token?.isEmpty == false) && !userId.isEmpty && !orgId.isEmpty
    }

    /// 过滤后用于展示的工作项
    var visibleWorkItems: [YunxiaoWorkItem] {
        hideClosed ? workItems.filter { !$0.isClosed } : workItems
    }

    private let baseURL = "https://openapi-rdc.aliyuncs.com"
    private let categories: [YunxiaoCategory] = [.req, .bug]
    private var refreshTimer: Timer?

    private init() {}

    // MARK: - HTTP 基础

    private func makeRequest(path: String, method: String, body: Data? = nil) throws -> URLRequest {
        guard let token = token, !token.isEmpty else { throw YunxiaoError.notConfigured }
        guard let url = URL(string: baseURL + path) else { throw YunxiaoError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(token, forHTTPHeaderField: "x-yunxiao-token")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        req.timeoutInterval = 20
        return req
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw YunxiaoError.invalidResponse }
            guard (200...299).contains(http.statusCode) else {
                let msg = String(data: data, encoding: .utf8) ?? ""
                throw YunxiaoError.httpError(http.statusCode, msg)
            }
            return data
        } catch let e as YunxiaoError {
            throw e
        } catch {
            throw YunxiaoError.networkError(error)
        }
    }

    // MARK: - 验证令牌

    /// 验证令牌：拉当前用户 + 组织，写入 userId/orgId。
    func verifyToken(_ newToken: String) async -> Bool {
        let trimmed = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        token = trimmed
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            // 用户
            let userReq = try makeRequest(path: "/oapi/v1/platform/user", method: "GET")
            let userData = try await perform(userReq)
            let user = try JSONDecoder().decode(YunxiaoUser.self, from: userData)
            userId = user.id
            userName = user.name

            // 组织（取 lastOrganization，否则取第一个）
            let orgReq = try makeRequest(path: "/oapi/v1/platform/organizations", method: "GET")
            let orgData = try await perform(orgReq)
            let orgs = try JSONDecoder().decode([YunxiaoOrganization].self, from: orgData)
            if let last = user.lastOrganization, let match = orgs.first(where: { $0.id == last }) {
                orgId = match.id
                orgName = match.name
            } else if let first = orgs.first {
                orgId = first.id
                orgName = first.name
            }
            return true
        } catch {
            errorMessage = (error as? YunxiaoError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    // MARK: - 按名搜项目

    /// 按名字模糊搜索项目（设置页用）。
    func searchProjects(name: String) async -> [YunxiaoProject] {
        guard isConfigured else { return [] }
        do {
            let cond = name.isEmpty ? nil : conditionsJSON(
                className: "string", fieldIdentifier: "name",
                format: "input", op: "BETWEEN", values: [name]
            )
            var bodyDict: [String: Any] = ["page": 1, "perPage": 200]
            if let cond = cond { bodyDict["conditions"] = cond }
            let body = try JSONSerialization.data(withJSONObject: bodyDict)
            let req = try makeRequest(
                path: "/oapi/v1/projex/organizations/\(orgId)/projects:search",
                method: "POST", body: body
            )
            let data = try await perform(req)
            return try JSONDecoder().decode([YunxiaoProject].self, from: data)
        } catch {
            errorMessage = (error as? YunxiaoError)?.errorDescription ?? error.localizedDescription
            return []
        }
    }

    // MARK: - 刷新工作项

    /// 拉取所有追踪项目里「我负责的」工作项。
    func refresh() async {
        for cat in [YunxiaoCategory.req, .task, .bug] {
            await refresh(category: cat)
        }
    }

    /// 按指定类目刷新。只替换该类目的已有数据，保留其他类目。
    func refresh(category: YunxiaoCategory) async {
        guard isConfigured, !trackedProjectIds.isEmpty else {
            replaceItems(for: category, with: [])
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        var collected: [YunxiaoWorkItem] = []
        for projectId in trackedProjectIds {
            if let items = try? await fetchWorkItems(projectId: projectId, category: category) {
                collected.append(contentsOf: items)
            }
        }

        replaceItems(for: category, with: collected)
        lastFetchTime = Date()
    }

    func debugReplaceCategoryItems(category: YunxiaoCategory, newItems: [YunxiaoWorkItem]) {
        replaceItems(for: category, with: newItems)
    }

    private func replaceItems(for category: YunxiaoCategory, with newItems: [YunxiaoWorkItem]) {
        let retained = workItems.filter { $0.categoryId != category.rawValue }
        var merged = retained + newItems
        var seen = Set<String>()
        merged = merged.filter { seen.insert($0.id).inserted }
        workItems = merged
    }

    func debugBuildWorkItemSearchBody(projectId: String, category: YunxiaoCategory) -> [String: Any] {
        buildWorkItemSearchBody(projectId: projectId, category: category)
    }

    private func buildWorkItemSearchBody(projectId: String, category: YunxiaoCategory) -> [String: Any] {
        var bodyDict: [String: Any] = [
            "category": category.rawValue,
            "spaceType": "Project",
            "spaceId": projectId,
            "page": 1,
            "perPage": 100
        ]

        if showOnlyAssignedToMe {
            let cond = conditionsJSON(
                className: "user", fieldIdentifier: "assignedTo",
                format: "list", op: "CONTAINS", values: [userId]
            )
            bodyDict["conditions"] = cond
        }

        return bodyDict
    }

    private func fetchWorkItems(projectId: String, category: YunxiaoCategory) async throws -> [YunxiaoWorkItem] {
        let bodyDict = buildWorkItemSearchBody(projectId: projectId, category: category)
        let body = try JSONSerialization.data(withJSONObject: bodyDict)
        let req = try makeRequest(
            path: "/oapi/v1/projex/organizations/\(orgId)/workitems:search",
            method: "POST", body: body
        )
        let data = try await perform(req)
        return try JSONDecoder().decode([YunxiaoWorkItem].self, from: data)
    }

    /// 构造 conditions 字段（云效要求是字符串化的 JSON）。
    private func conditionsJSON(className: String, fieldIdentifier: String,
                                format: String, op: String, values: [String]) -> String {
        let group: [String: Any] = [
            "className": className,
            "fieldIdentifier": fieldIdentifier,
            "format": format,
            "operator": op,
            "value": values
        ]
        let payload: [String: Any] = ["conditionGroups": [[group]]]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let str = String(data: data, encoding: .utf8) else { return "" }
        return str
    }

    // MARK: - 修改工作项状态

    /// PUT /workitems/{id}  {"status": statusId}  → 204
    func updateWorkItemStatus(id: String, statusId: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["status": statusId])
        let req = try makeRequest(
            path: "/oapi/v1/projex/organizations/\(orgId)/workitems/\(id)",
            method: "PUT", body: body
        )
        _ = try await perform(req)
        // 本地即时更新，左右两栏都读 workItems，会一起刷新，避免状态不一致
        if let idx = workItems.firstIndex(where: { $0.id == id }) {
            let old = workItems[idx]
            let newStatus = YunxiaoNamedRef(id: statusId, name: nil, displayName: statusDisplayName(statusId, for: old))
            workItems[idx] = YunxiaoWorkItem(
                id: old.id, subject: old.subject, serialNumber: old.serialNumber,
                status: newStatus, space: old.space, workitemType: old.workitemType,
                assignedTo: old.assignedTo,
                categoryId: old.categoryId, customFieldValues: old.customFieldValues,
                description: old.description
            )
        }
    }

    /// 状态 id → 显示名：优先查该工作项工作流全集缓存，否则回退已加载工作项。
    private func statusDisplayName(_ statusId: String, for item: YunxiaoWorkItem) -> String {
        if let wf = workflowCache[workflowKey(for: item)],
           let s = wf.first(where: { $0.id == statusId }) {
            return s.displayName
        }
        return workItems.first(where: { $0.status?.id == statusId })?.statusName ?? statusId
    }

    // MARK: - 工作流状态全集（按 项目+类型 缓存）

    /// 缓存：key = "projectId|workItemTypeId" → 完整状态列表（含官方顺序）
    @Published private(set) var workflowCache: [String: [YunxiaoWorkflowStatus]] = [:]

    private func workflowKey(for item: YunxiaoWorkItem) -> String {
        "\(item.space?.id ?? "")|\(item.workitemType?.id ?? "")"
    }

    /// 返回该工作项可选的完整状态列表；缓存未命中时返回已加载工作项推断的子集。
    func statuses(for item: YunxiaoWorkItem) -> [YunxiaoWorkflowStatus] {
        if let cached = workflowCache[workflowKey(for: item)], !cached.isEmpty {
            return cached.sorted { ($0.order ?? 0) < ($1.order ?? 0) }
        }
        // 回退：从已加载工作项里推断（旧行为）
        var seen = Set<String>()
        return workItems
            .filter { $0.categoryId == item.categoryId }
            .compactMap { $0.status }
            .filter { $0.id != nil && seen.insert($0.id!).inserted }
            .map { YunxiaoWorkflowStatus(id: $0.id, name: $0.displayName ?? $0.name, nameEn: nil, color: nil, order: nil) }
    }

    /// 拉取并缓存某工作项类型的完整工作流状态。
    func fetchWorkflow(for item: YunxiaoWorkItem) async {
        let key = workflowKey(for: item)
        guard workflowCache[key] == nil,
              let pid = item.space?.id, let typeId = item.workitemType?.id,
              !pid.isEmpty, !typeId.isEmpty else { return }
        do {
            let req = try makeRequest(
                path: "/oapi/v1/projex/organizations/\(orgId)/projects/\(pid)/workitemTypes/\(typeId)/workflows",
                method: "GET"
            )
            let data = try await perform(req)
            let wf = try JSONDecoder().decode(YunxiaoWorkflow.self, from: data)
            if let statuses = wf.statuses { workflowCache[key] = statuses }
        } catch {
            // 静默失败，UI 回退到推断子集
        }
    }

    // MARK: - 工作项描述（按 id 缓存）

    @Published private(set) var detailCache: [String: YunxiaoWorkItem] = [:]

    /// 拉取并缓存工作项详情（含 description）。
    func fetchDetail(for id: String) async {
        guard detailCache[id] == nil, isConfigured else { return }
        do {
            let req = try makeRequest(
                path: "/oapi/v1/projex/organizations/\(orgId)/workitems/\(id)",
                method: "GET"
            )
            let data = try await perform(req)
            let item = try JSONDecoder().decode(YunxiaoWorkItem.self, from: data)
            detailCache[id] = item
        } catch {
            // 静默失败
        }
    }

    // MARK: - 项目成员（按项目缓存）

    @Published private(set) var memberCache: [String: [YunxiaoMember]] = [:]

    func members(for item: YunxiaoWorkItem) -> [YunxiaoMember] {
        guard let pid = item.space?.id else { return [] }
        return memberCache[pid] ?? []
    }

    /// 拉取并缓存项目成员。
    func fetchProjectMembers(for item: YunxiaoWorkItem) async {
        guard let pid = item.space?.id, !pid.isEmpty,
              memberCache[pid] == nil, isConfigured else { return }
        do {
            let req = try makeRequest(
                path: "/oapi/v1/projex/organizations/\(orgId)/projects/\(pid)/members",
                method: "GET"
            )
            let data = try await perform(req)
            let list = try JSONDecoder().decode([YunxiaoMember].self, from: data)
            memberCache[pid] = list
        } catch {
            // 静默失败
        }
    }

    // MARK: - 改派责任人

    /// PUT /workitems/{id}  {"assignedTo": userId}  → 204
    func updateWorkItemAssignee(id: String, member: YunxiaoMember) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["assignedTo": member.userId])
        let req = try makeRequest(
            path: "/oapi/v1/projex/organizations/\(orgId)/workitems/\(id)",
            method: "PUT", body: body
        )
        _ = try await perform(req)
        // 本地即时回写，左右两栏同步
        if let idx = workItems.firstIndex(where: { $0.id == id }) {
            let old = workItems[idx]
            let newAssignee = YunxiaoNamedRef(id: member.userId, name: member.displayName, displayName: member.displayName)
            workItems[idx] = YunxiaoWorkItem(
                id: old.id, subject: old.subject, serialNumber: old.serialNumber,
                status: old.status, space: old.space, workitemType: old.workitemType,
                assignedTo: newAssignee,
                categoryId: old.categoryId, customFieldValues: old.customFieldValues,
                description: old.description
            )
        }
    }

    // MARK: - 自动刷新

    // MARK: - 新建工作项

    /// 缓存：key = "projectId|category" → 该项目下该大类的工作项类型
    private var workitemTypeCache: [String: [YunxiaoWorkitemType]] = [:]

    /// 已追踪项目的展示名（设置页添加项目时记在 UserDefaults）
    func projectName(for id: String) -> String {
        UserDefaults.standard.string(forKey: "yunxiaoProjectName_\(id)") ?? id
    }

    /// GET .../projects/{id}/workitemTypes?category=Task
    func workitemTypes(projectId: String, category: YunxiaoCategory) async throws -> [YunxiaoWorkitemType] {
        let key = "\(projectId)|\(category.rawValue)"
        if let cached = workitemTypeCache[key], !cached.isEmpty { return cached }
        let req = try makeRequest(
            path: "/oapi/v1/projex/organizations/\(orgId)/projects/\(projectId)/workitemTypes?category=\(category.rawValue)",
            method: "GET"
        )
        let data = try await perform(req)
        let all = try JSONDecoder().decode([YunxiaoWorkitemType].self, from: data)
        // 服务端若忽略了 category 参数，这里再按大类过滤一次
        let scoped = all.filter { ($0.categoryId ?? category.rawValue) == category.rawValue }
        let result = scoped.isEmpty ? all : scoped
        workitemTypeCache[key] = result
        return result
    }

    /// POST /workitems 新建一条工作项，负责人默认是自己。返回新工作项 id。
    func createWorkItem(subject: String, projectId: String, category: YunxiaoCategory) async throws -> String {
        let title = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isConfigured else { throw YunxiaoError.notConfigured }
        guard !title.isEmpty else { throw YunxiaoError.message(NSLocalizedString("标题不能为空", comment: "")) }

        let types = try await workitemTypes(projectId: projectId, category: category)
        guard let type = types.first(where: { $0.defaultType == true }) ?? types.first(where: { $0.enable != false }) ?? types.first else {
            throw YunxiaoError.message(String(
                format: NSLocalizedString("项目「%@」下没有可用的%@类型", comment: ""),
                projectName(for: projectId), category.chineseName
            ))
        }

        let bodyDict: [String: Any] = [
            "subject": title,
            "spaceId": projectId,
            "workitemTypeId": type.id,
            "assignedTo": userId
        ]
        let req = try makeRequest(
            path: "/oapi/v1/projex/organizations/\(orgId)/workitems",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: bodyDict)
        )
        let data = try await perform(req)
        let newId = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["id"] as? String
        NSLog("[HiBar][Yunxiao] created workitem id=\(newId ?? "?") type=\(type.name ?? type.id)")

        // 拉一次最新数据，让新工作项出现在列表里
        await refresh(category: category)
        return newId ?? ""
    }

    // MARK: - 自动刷新

    func startAutoRefresh() {
        stopAutoRefresh()
        guard isConfigured else { return }
        Task { await refresh() }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { await self.refresh() }
        }
    }

    func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    /// 清空配置（退出登录）。
    func disconnect() {
        stopAutoRefresh()
        token = nil
        userId = ""
        userName = ""
        orgName = ""
        trackedProjectIds = []
        workItems = []
        lastFetchTime = nil
        errorMessage = nil
    }

    deinit {
        refreshTimer?.invalidate()
    }
}
