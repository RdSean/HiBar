import SwiftUI

struct YunxiaoPanelView: View {
    /// 顶层 Tab（云效 / 记事），由 HiPanelRootView 持有
    @Binding var selectedTab: HiPanelTab
    @ObservedObject var service = YunxiaoService.shared
    @State private var query = ""
    @State private var selectedId: String?
    @State private var updatingId: String?
    @State private var assigningId: String?
    /// 子 Tab（需求/任务/缺陷）持久化，切到「记事」再切回来时保持原分类
    @AppStorage("yunxiao.selectedCategory") private var selectedCategoryRaw: String = YunxiaoCategory.req.rawValue
    @FocusState private var searchFocused: Bool
    /// 新建工作项状态
    @State private var isCreating = false
    @State private var createError: String?
    /// 新建时使用的项目（记住上次选择）
    @AppStorage("yunxiao.createProjectId") private var createProjectId: String = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 新建目标项目：上次选的（仍在追踪列表里），否则第一个追踪项目
    private var createTargetProjectId: String? {
        service.trackedProjectIds.contains(createProjectId) ? createProjectId : service.trackedProjectIds.first
    }

    private var selectedCategory: YunxiaoCategory {
        YunxiaoCategory(rawValue: selectedCategoryRaw) ?? .req
    }

    private var categoryBinding: Binding<YunxiaoCategory> {
        Binding(
            get: { selectedCategory },
            set: { selectedCategoryRaw = $0.rawValue }
        )
    }

    // 左右列宽比例（可按需调整）
    private let listRatio: CGFloat = 0.45

    var filtered: [YunxiaoWorkItem] {
        let source = service.hideClosed ? service.workItems.filter { !$0.isClosed } : service.workItems
        let categoryScoped = source.filter { $0.categoryId == selectedCategory.rawValue }
        guard !query.isEmpty else { return categoryScoped }
        let q = query.lowercased()
        return categoryScoped.filter {
            $0.title.lowercased().contains(q) ||
            $0.statusName.lowercased().contains(q) ||
            $0.assigneeName.lowercased().contains(q)
        }
    }

    var selectedItem: YunxiaoWorkItem? {
        filtered.first { $0.id == selectedId }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            GeometryReader { geo in
                HStack(spacing: 0) {
                    listColumn(width: geo.size.width * listRatio)
                    Divider()
                    detailColumn(width: geo.size.width * (1 - listRatio))
                }
            }
        }
        .background(.clear)
        .onAppear {
            searchFocused = true
            Task { await service.refresh(category: selectedCategory) }
        }
        .onChange(of: selectedCategoryRaw) { _ in
            selectedId = nil
            Task { await service.refresh(category: selectedCategory) }
        }
        .onChange(of: selectedId) { _ in
            guard let item = selectedItem else { return }
            Task {
                await service.fetchDetail(for: item.id)
                await service.fetchWorkflow(for: item)
                await service.fetchProjectMembers(for: item)
            }
        }
        .onChange(of: query) { _ in
            createError = nil
            normalizeSelection()
        }
        .onChange(of: service.workItems.count) { _ in normalizeSelection() }
    }

    private func normalizeSelection() {
        if let selectedId, filtered.contains(where: { $0.id == selectedId }) {
            return
        }
        selectedId = filtered.first?.id
    }

    // MARK: - Search bar (height 64)

    private var searchBar: some View {
        HStack(spacing: 12) {
            HiPanelTabSwitcher(selection: $selectedTab)

            TextField(NSLocalizedString("搜索工作项（↩ 搜索，⇧↩ 新建）", comment: "搜索工作项"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($searchFocused)
                .onSubmit {
                    // ↩ 搜索；⇧↩ 新建。中文输入法组字时的回车只上屏，不会走到这里
                    if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                        createFromQuery()
                    } else {
                        submitSearch()
                    }
                }
            if service.isLoading {
                ProgressView().scaleEffect(0.65).frame(width: 18, height: 18)
            } else if !query.isEmpty {
                Button(action: { query = "" }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }.buttonStyle(.plain)
            } else {
                HiPanelTabShortcutHint(selection: $selectedTab)
            }
            // 手动从云效拉一次最新数据
            Button(action: { Task { await service.refresh() } }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .disabled(service.isLoading)
            .help(NSLocalizedString("Refresh from Yunxiao", comment: "从云效刷新"))
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    // MARK: - Left: list column

    private func listColumn(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            categoryBar
            Divider()
            if !trimmedQuery.isEmpty {
                createRow
                Divider()
            }
            if filtered.isEmpty {
                emptyState.frame(width: width)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { item in
                            listRow(item, width: width)
                                .onTapGesture { selectedId = item.id }
                            Divider().padding(.leading, 46)
                        }
                    }
                }
                .frame(width: width)
            }
        }
        .frame(width: width)
    }

    // MARK: - 搜索 / 新建

    /// ↩：从云效拉一次最新数据再按关键字过滤（本地过滤是边输边生效的），并选中第一条
    private func submitSearch() {
        Task { @MainActor in
            await service.refresh(category: selectedCategory)
            selectedId = filtered.first?.id
        }
    }

    /// ⇧↩：用输入框内容在当前子 Tab（需求/任务/缺陷）下新建一条，负责人是自己
    private func createFromQuery() {
        let title = trimmedQuery
        guard !isCreating, !title.isEmpty else { return }
        guard service.isConfigured else {
            createError = NSLocalizedString("Configure Yunxiao in Settings first", comment: "")
            return
        }
        guard let projectId = createTargetProjectId else {
            createError = NSLocalizedString("Add a project in Settings → Yunxiao", comment: "")
            return
        }
        isCreating = true
        createError = nil
        let category = selectedCategory
        Task { @MainActor in
            do {
                let newId = try await service.createWorkItem(subject: title, projectId: projectId, category: category)
                query = ""
                if !newId.isEmpty { selectedId = newId }
            } catch {
                createError = (error as? YunxiaoError)?.errorDescription ?? error.localizedDescription
            }
            isCreating = false
        }
    }

    private var createRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button(action: createFromQuery) {
                    HStack(spacing: 8) {
                        if isCreating {
                            ProgressView().scaleEffect(0.5).frame(width: 16, height: 16)
                        } else {
                            Image(systemName: "plus.square.dashed")
                                .font(.system(size: 14))
                                .foregroundColor(.accentColor)
                                .frame(width: 16)
                        }
                        Text(String(format: NSLocalizedString("新建%@：%@", comment: "新建工作项"),
                                    selectedCategory.chineseName, trimmedQuery))
                            .font(.system(size: 13))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .shift)
                .disabled(isCreating)

                Spacer(minLength: 4)

                createProjectPicker

                Text("⇧↩")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            if let err = createError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// 多个追踪项目时可选新建到哪个项目
    @ViewBuilder
    private var createProjectPicker: some View {
        let ids = service.trackedProjectIds
        if ids.count > 1, let current = createTargetProjectId {
            Menu {
                ForEach(ids, id: \.self) { id in
                    let name = service.projectName(for: id)
                    Button(action: { createProjectId = id }) {
                        Text(id == current ? "\(name)    ✓" : name)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "folder")
                    Text(service.projectName(for: current)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(NSLocalizedString("新建到哪个项目", comment: ""))
        } else if let only = ids.first {
            Text(service.projectName(for: only))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(maxWidth: 110)
        }
    }

    /// 子容器：云效原来的 需求 / 任务 / 缺陷 三个分类
    private var categoryBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: categoryBinding) {
                Text(NSLocalizedString("需求", comment: "需求")).tag(YunxiaoCategory.req)
                Text(NSLocalizedString("任务", comment: "任务")).tag(YunxiaoCategory.task)
                Text(NSLocalizedString("缺陷", comment: "缺陷")).tag(YunxiaoCategory.bug)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            Spacer()
            Text(String(format: NSLocalizedString("%d 项", comment: "工作项数量"), filtered.count))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func listRow(_ item: YunxiaoWorkItem, width: CGFloat) -> some View {
        let isSelected = item.id == selectedId
        // 左侧标题区域边界：总宽 - padding - icon - status badge - spacings
        // 这里明文保留，后续可以按 UI 感觉微调。
        let statusWidth: CGFloat = 78
        let titleWidth = max(120, width - 24 - 28 - 10 - statusWidth - 18)
        

        return HStack(spacing: 10) {
            // 类别图标
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(categoryColor(item.categoryId).opacity(isSelected ? 0.2 : 0.1))
                    .frame(width: 28, height: 28)
                Image(systemName: categoryIcon(item.categoryId))
                    .font(.system(size: 12))
                    .foregroundColor(categoryColor(item.categoryId))
            }

            VStack(alignment: .leading, spacing: 2) {
                // 默认显示标题开头；仅选中行才在固定区域内滚动
                if isSelected {
                    MarqueeText(item.title, isActive: true)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: titleWidth, height: 18, alignment: .leading)
                        .clipped()
                } else {
                    Text(item.title)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: titleWidth, height: 18, alignment: .leading)
                        .clipped()
                }
                if let sn = item.serialNumber {
                    Text(sn)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: titleWidth, alignment: .leading)

            Spacer(minLength: 0)

            // 左侧只读状态标签，不提供编辑
            statusBadge(item, showChevron: false)
                .frame(width: statusWidth, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        .contentShape(Rectangle())
    }

    // MARK: - Right: detail column

    private func detailColumn(width: CGFloat) -> some View {
        Group {
            if let item = selectedItem {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 标题
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(categoryColor(item.categoryId).opacity(0.12))
                                    .frame(width: 36, height: 36)
                                Image(systemName: categoryIcon(item.categoryId))
                                    .font(.system(size: 16))
                                    .foregroundColor(categoryColor(item.categoryId))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                if !item.projectName.isEmpty {
                                    Text(item.projectName)
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        Divider()

                        // 字段明细
                        detailField(label: NSLocalizedString("Status", comment: "状态")) {
                            editableStatusMenu(item)
                        }
                        detailField(label: NSLocalizedString("Assignee", comment: "责任人")) {
                            assigneeMenu(item)
                        }
                        if let sn = item.serialNumber {
                            detailField(label: NSLocalizedString("ID", comment: "编号")) {
                                Text(sn).font(.system(size: 12, design: .monospaced)).foregroundColor(.secondary)
                            }
                        }
                        if let type = item.workitemType?.name {
                            detailField(label: NSLocalizedString("Type", comment: "类型")) {
                                Text(type).font(.system(size: 12)).foregroundColor(.secondary)
                            }
                        }
                        if let pri = item.priority {
                            detailField(label: NSLocalizedString("Priority", comment: "优先级")) {
                                Text(pri).font(.system(size: 12)).foregroundColor(.secondary)
                            }
                        }

                        // 内容（描述）：详情接口按需拉取
                        Divider()
                        Text(NSLocalizedString("Content", comment: "内容"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                        descriptionBody(for: item)

                        // 云效原始链接
                        if let url = item.webURL {
                            Divider()
                            Link(destination: url) {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 12))
                                    Text(NSLocalizedString("Open in Yunxiao", comment: "在云效中打开"))
                                        .font(.system(size: 12))
                                }
                                .foregroundColor(.accentColor)
                            }
                            .buttonStyle(.plain)
                            .help(url.absoluteString)
                        }
                    }
                    .padding(16)
                }
                .frame(width: width)
                .id(item.id)
            } else {
                VStack {
                    Spacer()
                    Image(systemName: "sidebar.right").font(.system(size: 32)).foregroundColor(.secondary.opacity(0.4))
                    Text(NSLocalizedString("Select an item", comment: "选择一个工作项"))
                        .font(.system(size: 13)).foregroundColor(.secondary)
                    Spacer()
                }
                .frame(width: width)
            }
        }
    }

    private func detailField<V: View>(label: String, @ViewBuilder value: () -> V) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 60, alignment: .leading)
            value()
        }
    }

    /// 描述正文：优先用详情缓存里的 description，未拉到则提示。
    @ViewBuilder
    private func descriptionBody(for item: YunxiaoWorkItem) -> some View {
        let detail = service.detailCache[item.id]
        if let text = detail?.descriptionPlainText, !text.isEmpty {
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if detail == nil {
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.6)
                Text(NSLocalizedString("Loading content…", comment: "加载内容中"))
                    .font(.system(size: 12)).foregroundColor(.secondary)
            }
        } else {
            Text(NSLocalizedString("No content", comment: "暂无内容"))
                .font(.system(size: 12)).foregroundColor(.secondary)
        }
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            if !service.isConfigured {
                Image(systemName: "key.horizontal").font(.system(size: 28)).foregroundColor(.secondary)
                Text(NSLocalizedString("Configure Yunxiao in Settings first", comment: ""))
                    .foregroundColor(.secondary)
            } else if service.trackedProjectIds.isEmpty {
                Image(systemName: "folder.badge.plus").font(.system(size: 28)).foregroundColor(.secondary)
                Text(NSLocalizedString("Add a project in Settings → Yunxiao", comment: ""))
                    .foregroundColor(.secondary)
            } else {
                Image(systemName: "checkmark.circle").font(.system(size: 28)).foregroundColor(.green)
                Text(NSLocalizedString("Nothing assigned to you", comment: ""))
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Status pill（马卡龙半透明色）

    @ViewBuilder
    private func editableStatusMenu(_ item: YunxiaoWorkItem) -> some View {
        let statuses = service.statuses(for: item)
        if statuses.count > 1 {
            Menu {
                ForEach(statuses, id: \.self) { s in
                    let selected = s.id == item.status?.id
                    Button(action: { updateStatus(item: item, statusId: s.id ?? "") }) {
                        // 原生菜单会把 Image 勾选锁在左侧 gutter，这里用文本把勾标放到行尾
                        Text(selected ? "\(s.displayName)    ✓" : s.displayName)
                    }
                }
            } label: {
                statusBadge(item, showChevron: true)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        } else {
            statusBadge(item, showChevron: false)
        }
    }

    // MARK: - Assignee 选择

    @ViewBuilder
    private func assigneeMenu(_ item: YunxiaoWorkItem) -> some View {
        let members = service.members(for: item)
        if members.isEmpty {
            HStack(spacing: 4) {
                Text(item.assigneeName.isEmpty ? "—" : item.assigneeName)
                    .font(.system(size: 12)).foregroundColor(.secondary)
            }
        } else {
            Menu {
                ForEach(members) { m in
                    let selected = m.userId == item.assignedTo?.id
                    let base = m.roleName.map { "\(m.displayName)  ·  \($0)" } ?? m.displayName
                    Button(action: { updateAssignee(item: item, member: m) }) {
                        Text(selected ? "\(base)    ✓" : base)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    if assigningId == item.id {
                        ProgressView().scaleEffect(0.5).frame(width: 10, height: 10)
                    }
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Text(item.assigneeName.isEmpty ? NSLocalizedString("Unassigned", comment: "未分配") : item.assigneeName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundColor(.secondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func updateAssignee(item: YunxiaoWorkItem, member: YunxiaoMember) {
        guard member.userId != item.assignedTo?.id else { return }
        assigningId = item.id
        Task {
            try? await service.updateWorkItemAssignee(id: item.id, member: member)
            await MainActor.run { assigningId = nil }
        }
    }

    private func statusBadge(_ item: YunxiaoWorkItem, showChevron: Bool) -> some View {
        let palette = statusPalette(for: item)
        return HStack(spacing: 4) {
            if updatingId == item.id {
                ProgressView().scaleEffect(0.5).frame(width: 10, height: 10)
            }
            Text(item.statusName.isEmpty ? "—" : item.statusName)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(palette.fill)
        .foregroundColor(palette.text)
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(palette.stroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func statusPalette(for item: YunxiaoWorkItem) -> (fill: Color, stroke: Color, text: Color) {
        let s = item.statusName.lowercased()
        // Macaron / semi-transparent palette：更明亮的浅色糖果感，不再使用偏灰莫兰迪。
        // Backlog / 待处理 / 已取消：浅灰
        if s.contains("待") || s.contains("backlog") || s.contains("todo") || s.contains("to do") ||
            s.contains("取消") || s.contains("cancel") {
            return (Color(red: 0.86, green: 0.87, blue: 0.90).opacity(0.82),
                    Color(red: 0.72, green: 0.74, blue: 0.78).opacity(0.85),
                    Color(red: 0.28, green: 0.29, blue: 0.32))
        }
        // Design / 设计中：浅紫
        if s.contains("设计") || s.contains("design") {
            return (Color(red: 0.86, green: 0.62, blue: 0.96).opacity(0.72),
                    Color(red: 0.74, green: 0.42, blue: 0.90).opacity(0.80),
                    Color(red: 0.36, green: 0.16, blue: 0.50))
        }
        // Ready for dev / 开发中 / 进行中：浅蓝
        if s.contains("开发") || s.contains("进行") || s.contains("处理中") ||
            s.contains("ready") || s.contains("progress") || s.contains("dev") {
            return (Color(red: 0.62, green: 0.78, blue: 0.98).opacity(0.76),
                    Color(red: 0.39, green: 0.62, blue: 0.90).opacity(0.82),
                    Color(red: 0.12, green: 0.32, blue: 0.56))
        }
        // Shipped / 已关闭 / 已完成：草绿
        if s.contains("关闭") || s.contains("完成") || s.contains("closed") || s.contains("done") || s.contains("shipped") {
            return (Color(red: 0.74, green: 0.93, blue: 0.55).opacity(0.78),
                    Color(red: 0.55, green: 0.78, blue: 0.32).opacity(0.82),
                    Color(red: 0.22, green: 0.42, blue: 0.13))
        }
        // Code review / 其他：浅灰，接近参考图里的 CODE REVIEW
        return (Color(red: 0.86, green: 0.87, blue: 0.90).opacity(0.82),
                Color(red: 0.72, green: 0.74, blue: 0.78).opacity(0.85),
                Color(red: 0.28, green: 0.29, blue: 0.32))
    }

    // MARK: - Helpers

    private func updateStatus(item: YunxiaoWorkItem, statusId: String) {
        guard !statusId.isEmpty, statusId != item.status?.id else { return }
        updatingId = item.id
        Task {
            try? await service.updateWorkItemStatus(id: item.id, statusId: statusId)
            await MainActor.run { updatingId = nil }
        }
    }

    private func categoryIcon(_ id: String?) -> String {
        switch id {
        case "Bug": return "ant"
        case "Task": return "checkmark.square"
        default: return "text.rectangle.page"
        }
    }

    private func categoryColor(_ id: String?) -> Color {
        // 工作项图标统一使用同一套蓝色，不再按类型使用多色系。
        Color(red: 0.06, green: 0.50, blue: 1.00)
    }
}

// MARK: - Marquee text（标题过长时水平滚动）

private struct MarqueeText: View {
    let text: String
    let isActive: Bool

    @State private var offset: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var didStart = false

    init(_ text: String, isActive: Bool) {
        self.text = text
        self.isActive = isActive
    }

    var body: some View {
        GeometryReader { geo in
            let cw = geo.size.width
            ZStack(alignment: .leading) {
                Text(text)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .offset(x: offset)
                    .background(
                        GeometryReader { inner in
                            Color.clear
                                .onAppear {
                                    textWidth = inner.size.width
                                    containerWidth = cw
                                    resetAndMaybeStart(cw: cw)
                                }
                                .onChange(of: inner.size.width) { w in
                                    textWidth = w
                                    resetAndMaybeStart(cw: cw)
                                }
                        }
                    )
            }
            .frame(width: cw, alignment: .leading)
            .clipped()
            .onAppear {
                containerWidth = cw
                resetAndMaybeStart(cw: cw)
            }
            .onChange(of: isActive) { _ in resetAndMaybeStart(cw: cw) }
            .onChange(of: cw) { w in
                containerWidth = w
                resetAndMaybeStart(cw: w)
            }
        }
        .frame(height: 18)
        .clipped()
    }

    private func resetAndMaybeStart(cw: CGFloat) {
        // 默认永远先显示标题头部，不显示尾部
        offset = 0
        didStart = false

        guard isActive, textWidth > cw + 4 else { return }
        let travel = textWidth - cw
        let duration = max(2.0, Double(travel) / 28.0)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard isActive, !didStart else { return }
            didStart = true
            withAnimation(.linear(duration: duration).repeatForever(autoreverses: true)) {
                offset = -travel
            }
        }
    }
}
