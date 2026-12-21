import SwiftUI

/// 快捷记事 Tab：顶部输入框边输边过滤，↩ 搜索、⇧↩ 新建（与云效 Tab 一致），左侧列表 / 右侧详情。
struct QuickNotesView: View {
    @Binding var selectedTab: HiPanelTab
    @ObservedObject var store = QuickNotesStore.shared
    @ObservedObject var calendarService = QuickNoteCalendarService.shared

    @State private var input = ""
    @State private var filter: QuickNoteFilter = .todo
    @State private var selectedId: UUID?
    @State private var hoveredId: UUID?
    /// 备注框当前是否有内容（含输入法组字中），仅用于即时显隐占位提示
    @State private var detailHasText: Bool = false
    /// 正在写入日历的记事
    @State private var savingId: UUID?
    /// 日历写入失败信息（按记事区分）
    @State private var calendarError: (id: UUID, message: String, denied: Bool)?
    @FocusState private var inputFocused: Bool
    /// 只在第一次打开「记事」时主动申请一次日历完整访问，之后只在卡片里提示
    @AppStorage("quickNotes.askedFullCalendarAccess") private var askedCalendarAccess = false

    private let listRatio: CGFloat = 0.45

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [QuickNote] {
        store.notes(for: filter, query: input)
    }

    private var selectedNote: QuickNote? {
        store.note(id: selectedId)
    }

    /// 输入框里实时识别出的日程
    private var inputDraft: QuickNoteScheduleDraft? {
        trimmedInput.isEmpty ? nil : QuickNoteScheduleParser.parse(trimmedInput)
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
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
            inputFocused = true
            normalizeSelection()
            requestCalendarAccessOnce()
        }
        .onChange(of: filter) { _ in normalizeSelection() }
        .onChange(of: input) { _ in normalizeSelection() }
        .onChange(of: store.notes) { _ in normalizeSelection() }
    }

    private func normalizeSelection() {
        if let selectedId, filtered.contains(where: { $0.id == selectedId }) { return }
        selectedId = filtered.first?.id
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            HiPanelTabSwitcher(selection: $selectedTab)

            TextField(NSLocalizedString("搜索或记一笔…（↩ 搜索，⇧↩ 新建）", comment: "快捷记事输入框"), text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($inputFocused)
                .onSubmit {
                    // ↩ 搜索；⇧↩ 新建。中文输入法组字时的回车只上屏，不会走到这里
                    let flags = NSApp.currentEvent?.modifierFlags ?? []
                    if flags.contains(.shift) || flags.contains(.command) {
                        addFromInput()
                    } else {
                        submitSearch()
                    }
                }
                .onKeyPress(.downArrow) { moveSelection(by: 1); return .handled }
                .onKeyPress(.upArrow) { moveSelection(by: -1); return .handled }

            if !input.isEmpty {
                Button(action: { input = "" }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                HiPanelTabShortcutHint(selection: $selectedTab)
            }

            Button(action: { addFromInput() }) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(trimmedInput.isEmpty ? .secondary.opacity(0.5) : .accentColor)
            }
            .buttonStyle(.plain)
            .disabled(trimmedInput.isEmpty)
            .help(NSLocalizedString("添加记事 (⇧↩)", comment: "添加记事"))
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    private func addFromInput(saveToCalendar: Bool = false) {
        guard let note = store.add(title: input) else { return }
        input = ""
        if filter == .done { filter = .todo }
        selectedId = note.id
        inputFocused = true
        if saveToCalendar, note.schedule != nil {
            saveSchedule(noteId: note.id)
        }
    }

    /// ↩：在记事里搜索。当前筛选（待办/已完成）下没有结果但全部里有时，自动切到「全部」，并选中第一条
    private func submitSearch() {
        guard !trimmedInput.isEmpty else { return }
        if filtered.isEmpty, !store.notes(for: .all, query: input).isEmpty {
            filter = .all
        }
        selectedId = store.notes(for: filter, query: input).first?.id
    }

    private func moveSelection(by delta: Int) {
        let items = filtered
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedId } ?? -1
        let next = min(max(current + delta, 0), items.count - 1)
        selectedId = items[next].id
    }

    // MARK: - Left: list

    private func listColumn(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            // 子筛选：待办 / 已完成 / 全部
            HStack {
                Picker("", selection: $filter) {
                    ForEach(QuickNoteFilter.allCases) { f in
                        Text(filterLabel(f)).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 230)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if !trimmedInput.isEmpty {
                addHintRow
                Divider()
            }

            if filtered.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { note in
                                listRow(note)
                                    .id(note.id)
                                    .onTapGesture { selectedId = note.id }
                                Divider().padding(.leading, 46)
                            }
                        }
                    }
                    .onChange(of: selectedId) { id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
                    }
                }
            }

            Spacer(minLength: 0)
            Divider()
            footer
        }
        .frame(width: width)
    }

    private func filterLabel(_ f: QuickNoteFilter) -> String {
        switch f {
        case .todo: return store.todoCount > 0 ? "\(f.title) \(store.todoCount)" : f.title
        case .done: return store.doneCount > 0 ? "\(f.title) \(store.doneCount)" : f.title
        case .all: return f.title
        }
    }

    private var addHintRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: { addFromInput() }) {
                HStack(spacing: 10) {
                    Image(systemName: "plus.square.dashed")
                        .font(.system(size: 15))
                        .foregroundColor(.accentColor)
                        .frame(width: 22)
                    Text(String(format: NSLocalizedString("新建记事：%@", comment: "新建记事提示"), trimmedInput))
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text("⇧↩").font(.system(size: 12, weight: .medium)).foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .shift)

            // 识别到日程：提示 + 「添加并存入日历」
            if let draft = inputDraft {
                Button(action: { addFromInput(saveToCalendar: true) }) {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 14))
                            .foregroundColor(.orange)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.scheduleSummary(start: draft.start, end: draft.end, isAllDay: draft.isAllDay))
                                .font(.system(size: 12, weight: .medium))
                            Text(draft.location.map { "\(draft.title) · @\($0)" } ?? draft.title)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(NSLocalizedString("⌘↩ 新建并存入日历", comment: ""))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }

    private func listRow(_ note: QuickNote) -> some View {
        let isSelected = note.id == selectedId
        let isHovered = note.id == hoveredId
        return HStack(spacing: 10) {
            checkButton(note, size: 16)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .strikethrough(note.isDone, color: .secondary)
                    .foregroundColor(note.isDone ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    Text(Self.relativeString(note.isDone ? (note.completedAt ?? note.updatedAt) : note.createdAt))
                    if !note.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Image(systemName: "text.alignleft")
                    }
                    if let s = note.schedule {
                        HStack(spacing: 2) {
                            Image(systemName: s.isSaved ? "calendar.badge.checkmark" : "calendar")
                            Text(Self.shortScheduleString(s))
                        }
                        .foregroundColor(s.isSaved ? .green : .orange)
                        .padding(.leading, 2)
                    }
                }
                .font(.system(size: 10))
                .foregroundColor(.secondary)
            }

            Spacer(minLength: 4)

            if isHovered || isSelected {
                Button(action: { delete(note) }) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("删除", comment: "删除"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(isSelected ? Color.accentColor.opacity(0.15) : (isHovered ? Color.primary.opacity(0.04) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { hoveredId = note.id } else if hoveredId == note.id { hoveredId = nil }
        }
        .contextMenu {
            Button(note.isDone ? NSLocalizedString("标记为未完成", comment: "") : NSLocalizedString("标记为已完成", comment: "")) {
                store.toggleDone(id: note.id)
            }
            Button(NSLocalizedString("复制内容", comment: "")) {
                let text = note.detail.isEmpty ? note.title : "\(note.title)\n\n\(note.detail)"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            if let s = note.schedule, !s.isSaved {
                Button(NSLocalizedString("添加到 Mac 日历", comment: "")) { saveSchedule(noteId: note.id) }
            }
            Divider()
            Button(NSLocalizedString("删除", comment: ""), role: .destructive) { delete(note) }
        }
    }

    private func checkButton(_ note: QuickNote, size: CGFloat) -> some View {
        Button(action: { withAnimation(.easeOut(duration: 0.15)) { store.toggleDone(id: note.id) } }) {
            Image(systemName: note.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: size))
                .foregroundColor(note.isDone ? .green : .secondary)
        }
        .buttonStyle(.plain)
        .help(note.isDone ? NSLocalizedString("标记为未完成", comment: "") : NSLocalizedString("标记为已完成", comment: ""))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(String(format: NSLocalizedString("待办 %d · 已完成 %d", comment: "记事统计"), store.todoCount, store.doneCount))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
            if store.doneCount > 0 {
                Button(NSLocalizedString("清除已完成", comment: "")) {
                    withAnimation { store.clearCompleted() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.accentColor)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 30)
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            if !trimmedInput.isEmpty {
                Image(systemName: "magnifyingglass").font(.system(size: 26)).foregroundColor(.secondary)
                Text(NSLocalizedString("没有匹配的记事，⇧↩ 新建", comment: ""))
                    .foregroundColor(.secondary)
            } else if filter == .done {
                Image(systemName: "tray").font(.system(size: 26)).foregroundColor(.secondary)
                Text(NSLocalizedString("还没有已完成的记事", comment: ""))
                    .foregroundColor(.secondary)
            } else {
                Image(systemName: "checkmark.circle").font(.system(size: 28)).foregroundColor(.green)
                Text(NSLocalizedString("暂无待办，在上方输入框记一笔吧", comment: ""))
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity)
    }

    // MARK: - Right: detail

    @ViewBuilder
    private func detailColumn(width: CGFloat) -> some View {
        if let note = selectedNote {
            VStack(spacing: 0) {
            ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 10) {
                    checkButton(note, size: 20)
                        .padding(.top, 1)
                    TextField(NSLocalizedString("标题", comment: ""), text: titleBinding(for: note), axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .strikethrough(note.isDone, color: .secondary)
                        .lineLimit(1...4)
                }

                Divider()

                detailField(label: NSLocalizedString("状态", comment: "")) {
                    Text(note.isDone ? NSLocalizedString("已完成", comment: "") : NSLocalizedString("待办", comment: ""))
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((note.isDone ? Color.green : Color.blue).opacity(0.15))
                        .foregroundColor(note.isDone ? .green : .blue)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                detailField(label: NSLocalizedString("创建", comment: "")) {
                    Text(Self.absoluteString(note.createdAt)).font(.system(size: 12)).foregroundColor(.secondary)
                }
                if let completed = note.completedAt, note.isDone {
                    detailField(label: NSLocalizedString("完成", comment: "")) {
                        Text(Self.absoluteString(completed)).font(.system(size: 12)).foregroundColor(.secondary)
                    }
                }

                scheduleSection(note)

                Divider()

                Text(NSLocalizedString("备注", comment: ""))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)

                ZStack(alignment: .topLeading) {
                    NoteDetailTextView(
                        noteId: note.id,
                        text: note.detail,
                        onTextChange: { newText in
                            store.update(id: note.id, detail: newText)
                        },
                        onHasContentChange: { hasContent in
                            if detailHasText != hasContent { detailHasText = hasContent }
                        }
                    )
                    if !detailHasText {
                        Text(NSLocalizedString("补充更多细节…", comment: ""))
                            .font(.system(size: 13))
                            .foregroundColor(.secondary.opacity(0.7))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
                .frame(height: 140)
                .onAppear { detailHasText = !note.detail.isEmpty }
                .onChange(of: note.id) { _ in detailHasText = !note.detail.isEmpty }
            }
            .padding(16)
            }

                Divider()

                HStack {
                    Text(String(format: NSLocalizedString("更新于 %@", comment: ""), Self.relativeString(note.updatedAt)))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(role: .destructive, action: { delete(note) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "trash")
                            Text(NSLocalizedString("删除", comment: ""))
                        }
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .frame(height: 34)
            }
            .frame(width: width)
            .id(note.id)
        } else {
            VStack(spacing: 6) {
                Spacer()
                Image(systemName: "note.text").font(.system(size: 32)).foregroundColor(.secondary.opacity(0.4))
                Text(NSLocalizedString("选择一条记事查看详情", comment: ""))
                    .font(.system(size: 13)).foregroundColor(.secondary)
                Spacer()
            }
            .frame(width: width)
        }
    }

    // MARK: - Schedule card

    @ViewBuilder
    private func scheduleSection(_ note: QuickNote) -> some View {
        if let s = note.schedule {
            scheduleCard(note, s)
        } else {
            Button(action: { store.addManualSchedule(id: note.id) }) {
                HStack(spacing: 5) {
                    Image(systemName: "calendar.badge.plus")
                    Text(NSLocalizedString("添加日程", comment: ""))
                }
                .font(.system(size: 12))
                .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .help(NSLocalizedString("未识别到时间，手动添加一个日程", comment: ""))
        }
    }

    private func scheduleCard(_ note: QuickNote, _ s: QuickNoteSchedule) -> some View {
        let tint: Color = s.isSaved ? .green : .orange
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: s.isSaved ? "calendar.badge.checkmark" : "calendar.badge.plus")
                    .foregroundColor(tint)
                Text(s.isSaved
                     ? NSLocalizedString("已添加到日历", comment: "")
                     : (s.matchedText.isEmpty || s.isUserEdited
                        ? NSLocalizedString("日程", comment: "")
                        : NSLocalizedString("识别到日程", comment: "")))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                if !s.isSaved {
                    Button(action: { store.dismissSchedule(id: note.id) }) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(NSLocalizedString("忽略这个日程", comment: ""))
                }
            }

            if s.isSaved {
                Text(s.title).font(.system(size: 13, weight: .medium))
                Text(Self.scheduleSummary(start: s.start, end: s.end, isAllDay: s.isAllDay))
                    .font(.system(size: 12)).foregroundColor(.secondary)
                if let loc = s.location, !loc.isEmpty {
                    Label(loc, systemImage: "mappin.and.ellipse").font(.system(size: 12)).foregroundColor(.secondary)
                }
                if let calTitle = s.calendarTitle {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(calendarColor(id: s.calendarId))
                            .frame(width: 8, height: 8)
                        Text(calTitle)
                    }
                    .font(.system(size: 12)).foregroundColor(.secondary)
                }
                // 完整访问时可以检测用户是否在日历里把它删了
                let removed = calendarService.eventExists(s.calendarEventId) == false
                if removed {
                    Label(NSLocalizedString("该事件已在日历中被删除", comment: ""), systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                }
                HStack(spacing: 14) {
                    if removed {
                        Button(NSLocalizedString("重新编辑", comment: "")) { store.unlinkSchedule(id: note.id) }
                    } else {
                        Button(NSLocalizedString("在日历中查看", comment: "")) {
                            YunxiaoPanel.shared.close()
                            calendarService.openEvent(s.calendarEventId)
                        }
                        if calendarService.hasFullAccess, let eventId = s.calendarEventId {
                            Button(NSLocalizedString("从日历删除", comment: "")) {
                                deleteFromCalendar(noteId: note.id, eventId: eventId)
                            }
                            .foregroundColor(.red)
                        }
                        Button(NSLocalizedString("解除关联", comment: "")) { store.unlinkSchedule(id: note.id) }
                            .help(NSLocalizedString("日历里的事件不会被删除，解除后可重新编辑并再次添加", comment: ""))
                    }
                    Spacer()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(.accentColor)
                calendarErrorView(note)
            } else {
                calendarAccessRow
                scheduleRow(NSLocalizedString("标题", comment: "")) {
                    TextField(NSLocalizedString("日程标题", comment: ""), text: scheduleBinding(note, \.title))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                }
                scheduleRow(NSLocalizedString("全天", comment: "")) {
                    Toggle("", isOn: scheduleBinding(note, \.isAllDay))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                    Spacer()
                }
                scheduleRow(NSLocalizedString("开始", comment: "")) {
                    DatePicker("", selection: scheduleStartBinding(note),
                               displayedComponents: s.isAllDay ? [.date] : [.date, .hourAndMinute])
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .controlSize(.small)
                    Spacer()
                }
                scheduleRow(NSLocalizedString("结束", comment: "")) {
                    DatePicker("", selection: scheduleBinding(note, \.end), in: s.start...,
                               displayedComponents: s.isAllDay ? [.date] : [.date, .hourAndMinute])
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .controlSize(.small)
                    Spacer()
                }
                scheduleRow(NSLocalizedString("提醒", comment: "")) {
                    Picker("", selection: scheduleBinding(note, \.alarmMinutes)) {
                        Text(NSLocalizedString("不提醒", comment: "")).tag(Int?.none)
                        Text(NSLocalizedString("日程开始时", comment: "")).tag(Int?.some(0))
                        ForEach([5, 10, 15, 30, 60], id: \.self) { m in
                            Text(m == 60 ? NSLocalizedString("提前 1 小时", comment: "")
                                 : String(format: NSLocalizedString("提前 %d 分钟", comment: ""), m))
                                .tag(Int?.some(m))
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    Spacer()
                }
                scheduleRow(NSLocalizedString("地点", comment: "")) {
                    TextField(NSLocalizedString("可选", comment: ""), text: scheduleLocationBinding(note))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                }
                if calendarService.hasFullAccess, !calendarService.calendars.isEmpty {
                    scheduleRow(NSLocalizedString("日历", comment: "")) {
                        calendarPicker(note, s)
                        Spacer()
                    }
                }

                conflictHint(s)

                if !s.matchedText.isEmpty && !s.isUserEdited {
                    Text(String(format: NSLocalizedString("识别自：「%@」", comment: ""), s.matchedText))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                calendarErrorView(note)

                Button(action: { saveSchedule(noteId: note.id) }) {
                    HStack(spacing: 6) {
                        if savingId == note.id {
                            ProgressView().scaleEffect(0.5).frame(width: 12, height: 12)
                        } else {
                            Image(systemName: "calendar.badge.plus")
                        }
                        Text(NSLocalizedString("添加到 Mac 日历", comment: ""))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(savingId != nil)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.25), lineWidth: 1))
    }

    private func scheduleRow<V: View>(_ label: String, @ViewBuilder content: () -> V) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 32, alignment: .leading)
            content()
        }
    }

    /// 没有完整访问时提示授权（用于选择日历 + 冲突检测）
    @ViewBuilder
    private var calendarAccessRow: some View {
        if !calendarService.hasFullAccess {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield")
                    .foregroundColor(.secondary)
                Text(calendarService.isDenied
                     ? NSLocalizedString("日历权限已被拒绝", comment: "")
                     : NSLocalizedString("授权读取日历后可选择日历、检查时间冲突", comment: ""))
                    .foregroundColor(.secondary)
                Spacer(minLength: 4)
                Button(calendarService.isDenied
                       ? NSLocalizedString("打开系统设置", comment: "")
                       : NSLocalizedString("授权", comment: "")) {
                    if calendarService.isDenied {
                        calendarService.openPrivacySettings()
                    } else {
                        Task { @MainActor in
                            let ok = await calendarService.requestFullAccess()
                            // 用户在系统弹窗里拒绝升级时，引导去系统设置
                            if !ok { calendarService.openPrivacySettings() }
                        }
                    }
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
            }
            .font(.system(size: 11))
        }
    }

    private func calendarPicker(_ note: QuickNote, _ s: QuickNoteSchedule) -> some View {
        let selected = calendarService.resolveCalendar(id: s.calendarId)?.calendarIdentifier ?? ""
        let grouped = Dictionary(grouping: calendarService.calendars, by: { $0.source.title })
        let sources = grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return Picker("", selection: Binding(
            get: { selected },
            set: { newId in
                guard var cur = store.note(id: note.id)?.schedule else { return }
                cur.calendarId = newId
                store.updateSchedule(id: note.id, cur)
                calendarService.preferredCalendarId = newId
            }
        )) {
            ForEach(sources, id: \.self) { source in
                Section(source) {
                    ForEach(grouped[source] ?? [], id: \.calendarIdentifier) { cal in
                        Label {
                            Text(cal.title)
                        } icon: {
                            Image(nsImage: Self.colorDot(cal.color))
                        }
                        .tag(cal.calendarIdentifier)
                    }
                }
            }
        }
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }

    /// 与已有日程时间重叠时提示
    @ViewBuilder
    private func conflictHint(_ s: QuickNoteSchedule) -> some View {
        let conflicts = calendarService.conflicts(for: s)
        if !conflicts.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Label(String(format: NSLocalizedString("该时段已有 %d 个日程", comment: ""), conflicts.count),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.orange)
                ForEach(Array(conflicts.prefix(3).enumerated()), id: \.offset) { _, ev in
                    HStack(spacing: 5) {
                        Circle().fill(Color(nsColor: ev.calendar.color)).frame(width: 6, height: 6)
                        Text(ev.isAllDay
                             ? NSLocalizedString("全天", comment: "")
                             : "\(Self.timeFormatter.string(from: ev.startDate))–\(Self.timeFormatter.string(from: ev.endDate))")
                            .monospacedDigit()
                        Text(ev.title ?? "").lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                }
                if conflicts.count > 3 {
                    Text("…").font(.system(size: 11)).foregroundColor(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func calendarErrorView(_ note: QuickNote) -> some View {
        if let err = calendarError, err.id == note.id {
            VStack(alignment: .leading, spacing: 4) {
                Text(err.message)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if err.denied {
                    Button(NSLocalizedString("打开系统设置", comment: "")) {
                        calendarService.openPrivacySettings()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.accentColor)
                }
            }
        }
    }

    private func calendarColor(id: String?) -> Color {
        guard let c = calendarService.calendar(id: id) else { return .secondary }
        return Color(nsColor: c.color)
    }

    /// 菜单里 SwiftUI 形状不会被渲染，用 NSImage 画一个彩色圆点
    private static func colorDot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    private func deleteFromCalendar(noteId: UUID, eventId: String) {
        calendarError = nil
        do {
            try calendarService.deleteEvent(eventId)
            store.unlinkSchedule(id: noteId)
        } catch {
            let denied = (error as? QuickNoteCalendarService.CalendarError) == .denied
            calendarError = (noteId, error.localizedDescription, denied)
        }
    }

    /// 日程字段的通用绑定：任何手动修改都标记为 isUserEdited，之后改标题不会再覆盖
    private func scheduleBinding<T>(_ note: QuickNote, _ keyPath: WritableKeyPath<QuickNoteSchedule, T>) -> Binding<T> {
        Binding(
            get: {
                (store.note(id: note.id)?.schedule ?? note.schedule)![keyPath: keyPath]
            },
            set: { newValue in
                guard var s = store.note(id: note.id)?.schedule else { return }
                s[keyPath: keyPath] = newValue
                s.isUserEdited = true
                if s.end < s.start { s.end = s.start }
                store.updateSchedule(id: note.id, s)
            }
        )
    }

    /// 改开始时间时保持原有时长
    private func scheduleStartBinding(_ note: QuickNote) -> Binding<Date> {
        Binding(
            get: { store.note(id: note.id)?.schedule?.start ?? Date() },
            set: { newStart in
                guard var s = store.note(id: note.id)?.schedule else { return }
                let duration = max(0, s.end.timeIntervalSince(s.start))
                s.start = newStart
                s.end = newStart.addingTimeInterval(duration)
                s.isUserEdited = true
                store.updateSchedule(id: note.id, s)
            }
        )
    }

    private func scheduleLocationBinding(_ note: QuickNote) -> Binding<String> {
        Binding(
            get: { store.note(id: note.id)?.schedule?.location ?? "" },
            set: { newValue in
                guard var s = store.note(id: note.id)?.schedule else { return }
                s.location = newValue.isEmpty ? nil : newValue
                s.isUserEdited = true
                store.updateSchedule(id: note.id, s)
            }
        )
    }

    private func requestCalendarAccessOnce() {
        calendarService.refreshAuthorization()
        guard !askedCalendarAccess, !calendarService.hasFullAccess, !calendarService.isDenied else { return }
        askedCalendarAccess = true
        Task { @MainActor in await calendarService.requestFullAccess() }
    }

    private func saveSchedule(noteId: UUID) {
        guard let note = store.note(id: noteId), let s = note.schedule, !s.isSaved else { return }
        savingId = noteId
        calendarError = nil
        Task { @MainActor in
            do {
                let result = try await QuickNoteCalendarService.shared.save(s, notes: note.detail)
                store.markScheduleSaved(id: noteId, eventId: result.eventId,
                                        calendarId: result.calendarId, calendarTitle: result.calendarTitle)
            } catch {
                let denied = (error as? QuickNoteCalendarService.CalendarError) == .denied
                calendarError = (noteId, error.localizedDescription, denied)
                selectedId = noteId
            }
            savingId = nil
        }
    }

    private func detailField<V: View>(label: String, @ViewBuilder value: () -> V) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 60, alignment: .leading)
            value()
        }
    }

    private func titleBinding(for note: QuickNote) -> Binding<String> {
        Binding(
            get: { store.note(id: note.id)?.title ?? "" },
            set: { store.update(id: note.id, title: $0) }
        )
    }

    private func detailBinding(for note: QuickNote) -> Binding<String> {
        Binding(
            get: { store.note(id: note.id)?.detail ?? "" },
            set: { store.update(id: note.id, detail: $0) }
        )
    }

    // MARK: - Actions

    private func delete(_ note: QuickNote) {
        // 删除后选中相邻的一条，方便连续操作
        let items = filtered
        if note.id == selectedId, let idx = items.firstIndex(where: { $0.id == note.id }) {
            let neighbor = idx + 1 < items.count ? items[idx + 1] : (idx > 0 ? items[idx - 1] : nil)
            selectedId = neighbor?.id
        }
        withAnimation(.easeOut(duration: 0.15)) { store.delete(id: note.id) }
    }

    // MARK: - Formatting

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    private static let absoluteFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func relativeString(_ date: Date) -> String {
        if abs(date.timeIntervalSinceNow) < 60 { return NSLocalizedString("刚刚", comment: "") }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func absoluteString(_ date: Date) -> String {
        absoluteFormatter.string(from: date)
    }

    private static let scheduleDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("Md")
        return f
    }()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    /// 例：12月20日 周日 15:00–16:00 / 12月25日 周五 全天
    static func scheduleSummary(start: Date, end: Date, isAllDay: Bool) -> String {
        let cal = Calendar.current
        let sameDay = cal.isDate(start, inSameDayAs: end)
        let startDay = scheduleDateFormatter.string(from: start)
        if isAllDay {
            let allDay = NSLocalizedString("全天", comment: "")
            return sameDay ? "\(startDay) \(allDay)" : "\(startDay) – \(scheduleDateFormatter.string(from: end)) \(allDay)"
        }
        let s = timeFormatter.string(from: start)
        let e = timeFormatter.string(from: end)
        return sameDay ? "\(startDay) \(s)–\(e)" : "\(startDay) \(s) – \(scheduleDateFormatter.string(from: end)) \(e)"
    }

    /// 列表行里的紧凑展示：今天 15:00 / 12/20 15:00 / 12/25 全天
    static func shortScheduleString(_ s: QuickNoteSchedule) -> String {
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(s.start) {
            day = NSLocalizedString("今天", comment: "")
        } else if cal.isDateInTomorrow(s.start) {
            day = NSLocalizedString("明天", comment: "")
        } else {
            day = shortDateFormatter.string(from: s.start)
        }
        return s.isAllDay ? "\(day) \(NSLocalizedString("全天", comment: ""))" : "\(day) \(timeFormatter.string(from: s.start))"
    }
}

/// 原生 AppKit 多行输入框：解决 SwiftUI `TextEditor` 在中文输入法组字期间被 `@Published` 重绘打断的问题。
/// 核心做法：
/// 1) `hasMarkedText()` 为 true 时绝不向外部 Store 回写（避免触发视图重绘打断拼音）；
/// 2) `updateNSView` 在 `hasMarkedText()` 为 true 或内容未变化时绝不覆盖 `textView.string`。
private struct NoteDetailTextView: NSViewRepresentable {
    let noteId: UUID
    let text: String
    let onTextChange: (String) -> Void
    let onHasContentChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.loadedNoteId = noteId
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }

        // 输入法正在组字时绝对不要覆盖 textView 内容，否则会直接取消输入法候选
        if textView.hasMarkedText() { return }

        let noteChanged = context.coordinator.loadedNoteId != noteId
        if noteChanged {
            context.coordinator.loadedNoteId = noteId
            if textView.string != text {
                textView.string = text
            }
            return
        }

        // 同一条记事仅在外部内容确实不同于编辑器且不在编辑态时同步
        if textView.window?.firstResponder !== textView && textView.string != text {
            textView.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteDetailTextView
        var loadedNoteId: UUID?

        init(_ parent: NoteDetailTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            let hasContent = !textView.string.isEmpty || textView.hasMarkedText()
            parent.onHasContentChange(hasContent)

            // 组字期间跳过 Store 更新，避免触发 SwiftUI 重绘打断输入法；候选上屏后会再次回调并落盘
            guard !textView.hasMarkedText() else { return }
            parent.onTextChange(textView.string)
        }
    }
}
