import AppKit
import Combine
import EventKit
import Foundation

/// 记事日程 ↔ macOS「日历」。
///
/// 申请「完整访问」权限：可列出所有可写日历供选择、检查时间冲突、
/// 在日历中定位/删除已添加的事件。用户只给了「仅添加」时仍可兜底写入默认日历。
@MainActor
final class QuickNoteCalendarService: ObservableObject {
    static let shared = QuickNoteCalendarService()

    enum CalendarError: LocalizedError, Equatable {
        case denied
        case noWritableCalendar
        case saveFailed(String)
        case deleteFailed(String)

        var errorDescription: String? {
            switch self {
            case .denied:
                return NSLocalizedString("没有日历权限，请在「系统设置 → 隐私与安全性 → 日历」中允许 HiBar 访问", comment: "")
            case .noWritableCalendar:
                return NSLocalizedString("没有可写入的日历：请授予「完整访问」权限后在上方选择一个日历", comment: "")
            case .saveFailed(let msg):
                return String(format: NSLocalizedString("保存到日历失败：%@", comment: ""), msg)
            case .deleteFailed(let msg):
                return String(format: NSLocalizedString("从日历删除失败：%@", comment: ""), msg)
            }
        }
    }

    @Published private(set) var status: EKAuthorizationStatus
    /// 可写入的事件日历（完整访问时才有）
    @Published private(set) var calendars: [EKCalendar] = []
    /// 日历数据库变化时自增，驱动冲突/存在性等派生信息刷新
    @Published private(set) var changeToken = 0

    private static let preferredCalendarKey = "quickNotes.preferredCalendarId"

    private var store = EKEventStore()
    private var changeObserver: NSObjectProtocol?

    private var activeObserver: NSObjectProtocol?

    private init() {
        status = EKEventStore.authorizationStatus(for: .event)
        observeStoreChanges()
        if status == .fullAccess { reloadCalendars() }
        // 用户可能在「系统设置」里改了权限再切回来，每次激活都重新读一次授权状态
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAuthorization() }
        }
    }

    /// 重新读取授权状态；状态变化时换新的 store 并刷新日历列表
    func refreshAuthorization() {
        let latest = EKEventStore.authorizationStatus(for: .event)
        guard latest != status else { return }
        NSLog("[HiBar][Calendar] authorization changed \(status.rawValue) -> \(latest.rawValue)")
        status = latest
        store = EKEventStore()
        observeStoreChanges()
        reloadCalendars()
        changeToken += 1
    }

    // MARK: - Authorization

    var hasFullAccess: Bool { status == .fullAccess }
    var isDenied: Bool { status == .denied || status == .restricted }

    /// 申请完整访问（已是「仅添加」时会弹出升级授权）。返回是否拿到完整访问。
    @discardableResult
    func requestFullAccess() async -> Bool {
        status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            reloadCalendars()
            return true
        case .notDetermined, .writeOnly:
            do {
                let granted = try await store.requestFullAccessToEvents()
                NSLog("[HiBar][Calendar] requestFullAccess granted=\(granted)")
            } catch {
                NSLog("[HiBar][Calendar] requestFullAccess error: \(error)")
            }
            // 授权变化后换一个新的 store 实例，确保拿到最新的日历源
            store = EKEventStore()
            observeStoreChanges()
            status = EKEventStore.authorizationStatus(for: .event)
            if status == .fullAccess { reloadCalendars() }
            return status == .fullAccess
        default:
            return false
        }
    }

    private func observeStoreChanges() {
        if let o = changeObserver { NotificationCenter.default.removeObserver(o) }
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadCalendars()
                self?.changeToken += 1
            }
        }
    }

    // MARK: - Calendars

    func reloadCalendars() {
        guard hasFullAccess else { calendars = []; return }
        calendars = store.calendars(for: .event)
            .filter { $0.allowsContentModifications }
            .sorted { a, b in
                if a.source.title != b.source.title {
                    return a.source.title.localizedStandardCompare(b.source.title) == .orderedAscending
                }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }

    /// 上次选的日历
    var preferredCalendarId: String? {
        get { UserDefaults.standard.string(forKey: Self.preferredCalendarKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.preferredCalendarKey)
            objectWillChange.send()
        }
    }

    /// 选择顺序：指定的 → 上次用的 → 系统默认日历 → 第一个可写日历
    func resolveCalendar(id: String?) -> EKCalendar? {
        for candidate in [id, preferredCalendarId].compactMap({ $0 }) {
            if let c = store.calendar(withIdentifier: candidate), c.allowsContentModifications { return c }
        }
        if let d = store.defaultCalendarForNewEvents, d.allowsContentModifications { return d }
        return calendars.first
    }

    func calendar(id: String?) -> EKCalendar? {
        guard let id else { return nil }
        return store.calendar(withIdentifier: id)
    }

    // MARK: - Read

    /// 与日程时间段重叠的已有事件（仅完整访问可用）
    func conflicts(for s: QuickNoteSchedule) -> [EKEvent] {
        guard hasFullAccess else { return [] }
        let cal = Calendar.current
        let start = s.isAllDay ? cal.startOfDay(for: s.start) : s.start
        let rawEnd = s.isAllDay ? (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: s.end)) ?? s.end) : s.end
        let end = rawEnd > start ? rawEnd : start.addingTimeInterval(60)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { $0.eventIdentifier != s.calendarEventId }
            // 定时日程只和定时事件比较，全天事件（节假日、生日）不算冲突
            .filter { s.isAllDay || !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
    }

    /// 已添加的事件是否还在日历里；无完整访问时无法判断，返回 nil
    func eventExists(_ eventId: String?) -> Bool? {
        guard hasFullAccess, let eventId else { return nil }
        return store.event(withIdentifier: eventId) != nil
    }

    // MARK: - Write

    struct SaveResult {
        let eventId: String
        let calendarId: String?
        let calendarTitle: String?
    }

    func save(_ schedule: QuickNoteSchedule, notes: String?) async throws -> SaveResult {
        // 优先拿完整访问；用户只给「仅添加」也能继续写默认日历
        if !hasFullAccess {
            await requestFullAccess()
            if status == .notDetermined {
                _ = try? await store.requestWriteOnlyAccessToEvents()
                store = EKEventStore()
                status = EKEventStore.authorizationStatus(for: .event)
            }
        }
        guard status == .fullAccess || status == .writeOnly else { throw CalendarError.denied }
        guard let calendar = resolveCalendar(id: schedule.calendarId) else { throw CalendarError.noWritableCalendar }

        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = schedule.title.isEmpty ? NSLocalizedString("记事日程", comment: "") : schedule.title
        event.isAllDay = schedule.isAllDay
        if schedule.isAllDay {
            let cal = Calendar.current
            event.startDate = cal.startOfDay(for: schedule.start)
            event.endDate = cal.startOfDay(for: max(schedule.end, schedule.start))
        } else {
            event.startDate = schedule.start
            event.endDate = schedule.end > schedule.start ? schedule.end : schedule.start.addingTimeInterval(3600)
        }
        if let loc = schedule.location?.trimmingCharacters(in: .whitespaces), !loc.isEmpty {
            event.location = loc
        }
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            event.notes = notes
        }
        if let minutes = schedule.alarmMinutes {
            event.addAlarm(EKAlarm(relativeOffset: -TimeInterval(minutes * 60)))
        }

        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            throw CalendarError.saveFailed(error.localizedDescription)
        }
        if hasFullAccess { preferredCalendarId = calendar.calendarIdentifier }
        return SaveResult(
            eventId: event.eventIdentifier ?? event.calendarItemIdentifier,
            calendarId: hasFullAccess ? calendar.calendarIdentifier : nil,
            calendarTitle: hasFullAccess ? calendar.title : nil
        )
    }

    func deleteEvent(_ eventId: String) throws {
        guard hasFullAccess else { throw CalendarError.denied }
        guard let event = store.event(withIdentifier: eventId) else { return } // 已经不在了
        do {
            try store.remove(event, span: .thisEvent, commit: true)
        } catch {
            throw CalendarError.deleteFailed(error.localizedDescription)
        }
    }

    // MARK: - Open

    /// 在「日历」里定位到该事件；拿不到事件时退化为打开日历 App
    func openEvent(_ eventId: String?) {
        if hasFullAccess, let eventId, store.event(withIdentifier: eventId) != nil,
           let url = URL(string: "ical://ekevent/\(eventId)?method=show&options=more") {
            NSWorkspace.shared.open(url)
        } else {
            openCalendarApp()
        }
    }

    func openCalendarApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}
