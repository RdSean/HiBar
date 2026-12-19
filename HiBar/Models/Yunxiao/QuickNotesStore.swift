import AppKit
import Foundation

/// 一条快捷记事（类 To-Do）。
struct QuickNote: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var detail: String = ""
    var isDone: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var completedAt: Date?
    /// 自动识别（或手动添加）的日程
    var schedule: QuickNoteSchedule?
    /// 用户点了「忽略」后不再自动识别
    var scheduleDismissed: Bool = false
}

extension QuickNote {
    /// 兼容旧版本落盘数据（没有 schedule 相关字段）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        schedule = try c.decodeIfPresent(QuickNoteSchedule.self, forKey: .schedule)
        scheduleDismissed = try c.decodeIfPresent(Bool.self, forKey: .scheduleDismissed) ?? false
    }
}

/// 记事上挂的日程，可保存到 Mac 日历。
struct QuickNoteSchedule: Codable, Equatable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    /// 识别命中的原文片段（手动添加时为空）
    var matchedText: String = ""
    /// 提前多少分钟提醒，nil = 不提醒
    var alarmMinutes: Int?
    /// 用户手动改过后，编辑标题不再覆盖日程
    var isUserEdited: Bool = false
    var calendarEventId: String?
    var savedAt: Date?
    /// 要写入的日历（nil = 上次用的/系统默认）
    var calendarId: String?
    /// 保存时所在日历的名称，用于展示
    var calendarTitle: String?

    var isSaved: Bool { savedAt != nil }

    init(draft: QuickNoteScheduleDraft) {
        title = draft.title
        start = draft.start
        end = draft.end
        isAllDay = draft.isAllDay
        location = draft.location
        matchedText = draft.matchedText
        alarmMinutes = draft.isAllDay ? nil : 10
    }

    init(title: String, start: Date, end: Date, isAllDay: Bool) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        alarmMinutes = isAllDay ? nil : 10
    }
}

/// 记事列表筛选
enum QuickNoteFilter: String, CaseIterable, Identifiable {
    case todo
    case done
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .todo: return NSLocalizedString("待办", comment: "未完成的记事")
        case .done: return NSLocalizedString("已完成", comment: "已完成的记事")
        case .all: return NSLocalizedString("全部", comment: "全部记事")
        }
    }
}

/// 快捷记事本地存储：JSON 文件落在 Application Support/HiBar/quick-notes.json（沙盒下位于容器内）。
@MainActor
final class QuickNotesStore: ObservableObject {
    static let shared = QuickNotesStore()

    @Published private(set) var notes: [QuickNote] = []

    private let fileURL: URL
    private var pendingSave: DispatchWorkItem?
    private var terminateObserver: NSObjectProtocol?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("HiBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("quick-notes.json")
        load()

        // 退出前把未落盘的修改写掉
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.flush() }
        }
    }

    // MARK: - Query

    var todoCount: Int { notes.filter { !$0.isDone }.count }
    var doneCount: Int { notes.filter { $0.isDone }.count }

    /// 未完成按创建时间倒序在前；已完成按完成时间倒序在后。
    func notes(for filter: QuickNoteFilter, query: String = "") -> [QuickNote] {
        let todo = notes.filter { !$0.isDone }.sorted { $0.createdAt > $1.createdAt }
        let done = notes.filter { $0.isDone }.sorted {
            ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt)
        }
        let scoped: [QuickNote]
        switch filter {
        case .todo: scoped = todo
        case .done: scoped = done
        case .all: scoped = todo + done
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return scoped }
        return scoped.filter {
            $0.title.lowercased().contains(q) || $0.detail.lowercased().contains(q)
        }
    }

    func note(id: UUID?) -> QuickNote? {
        guard let id else { return nil }
        return notes.first { $0.id == id }
    }

    // MARK: - Mutations

    @discardableResult
    func add(title: String) -> QuickNote? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var note = QuickNote(title: trimmed)
        if let draft = QuickNoteScheduleParser.parse(trimmed) {
            note.schedule = QuickNoteSchedule(draft: draft)
        }
        notes.append(note)
        scheduleSave()
        return note
    }

    func toggleDone(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isDone.toggle()
        notes[idx].completedAt = notes[idx].isDone ? Date() : nil
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    func update(id: UUID, title: String? = nil, detail: String? = nil) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        var changed = false
        if let title, title != notes[idx].title {
            notes[idx].title = title
            changed = true
            reparseScheduleIfNeeded(at: idx)
        }
        if let detail, detail != notes[idx].detail { notes[idx].detail = detail; changed = true }
        guard changed else { return }
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    func delete(id: UUID) {
        notes.removeAll { $0.id == id }
        scheduleSave()
    }

    func clearCompleted() {
        notes.removeAll { $0.isDone }
        scheduleSave()
    }

    // MARK: - Schedule

    /// 标题变化时重新识别：已保存到日历、用户手动改过或点过「忽略」的不动
    private func reparseScheduleIfNeeded(at idx: Int) {
        let note = notes[idx]
        guard !note.scheduleDismissed,
              !(note.schedule?.isSaved ?? false),
              !(note.schedule?.isUserEdited ?? false) else { return }
        if let draft = QuickNoteScheduleParser.parse(note.title) {
            var s = QuickNoteSchedule(draft: draft)
            // 保留用户选过的提醒
            if let old = note.schedule, old.isAllDay == s.isAllDay { s.alarmMinutes = old.alarmMinutes }
            notes[idx].schedule = s
        } else {
            notes[idx].schedule = nil
        }
    }

    func updateSchedule(id: UUID, _ schedule: QuickNoteSchedule) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[idx].schedule != schedule else { return }
        notes[idx].schedule = schedule
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    func dismissSchedule(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].schedule = nil
        notes[idx].scheduleDismissed = true
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    /// 没识别到时手动加一个：默认下一个整点，时长 1 小时
    func addManualSchedule(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let cal = Calendar.current
        let now = Date()
        let nextHour = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(3600)
        var s = QuickNoteSchedule(title: notes[idx].title, start: nextHour, end: nextHour.addingTimeInterval(3600), isAllDay: false)
        s.isUserEdited = true
        notes[idx].schedule = s
        notes[idx].scheduleDismissed = false
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    func markScheduleSaved(id: UUID, eventId: String, calendarId: String?, calendarTitle: String?) {
        guard let idx = notes.firstIndex(where: { $0.id == id }), notes[idx].schedule != nil else { return }
        notes[idx].schedule?.calendarEventId = eventId
        notes[idx].schedule?.savedAt = Date()
        if let calendarId { notes[idx].schedule?.calendarId = calendarId }
        notes[idx].schedule?.calendarTitle = calendarTitle
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    /// 解除与日历事件的关联（日历里的事件不会被删除），之后可重新编辑再添加
    func unlinkSchedule(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }), notes[idx].schedule != nil else { return }
        notes[idx].schedule?.calendarEventId = nil
        notes[idx].schedule?.savedAt = nil
        notes[idx].schedule?.calendarTitle = nil
        notes[idx].schedule?.isUserEdited = true
        notes[idx].updatedAt = Date()
        scheduleSave()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            notes = try decoder.decode([QuickNote].self, from: data)
        } catch {
            NSLog("[HiBar][QuickNotes] load failed: \(error)")
        }
    }

    /// 编辑详情时每次按键都会触发更新，这里做 0.4s 防抖再写盘。
    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(notes)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("[HiBar][QuickNotes] save failed: \(error)")
        }
    }
}
