import AppKit
import Foundation

/// 一段连续的活动：同一个 App（浏览器时同一个网址、记录标题时同一个窗口）或发呆。
/// 只存原始信息（App / bundleId / 网址 / 标题），类别和效率等级在统计时按当前规则计算，
/// 所以改了规则，历史时间线会自动按新规则重新归类。
struct ActivitySegment: Codable, Equatable {
    var start: Date
    var end: Date
    var app: String
    var bundleId: String?
    /// 浏览器网址（已去掉 query / fragment）
    var url: String?
    /// 窗口标题（需在设置中开启）
    var title: String?
    var idle: Bool

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }

    enum CodingKeys: String, CodingKey {
        case start = "s", end = "e", app = "a", bundleId = "b", url = "u", title = "t", idle = "i"
    }

    init(start: Date, end: Date, app: String, bundleId: String?, url: String?, title: String?, idle: Bool) {
        self.start = start
        self.end = end
        self.app = app
        self.bundleId = bundleId
        self.url = url
        self.title = title
        self.idle = idle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? ""
        bundleId = try c.decodeIfPresent(String.self, forKey: .bundleId)
        url = try c.decodeIfPresent(String.self, forKey: .url)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        idle = try c.decodeIfPresent(Bool.self, forKey: .idle) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(start, forKey: .start)
        try c.encode(end, forKey: .end)
        try c.encode(app, forKey: .app)
        try c.encodeIfPresent(bundleId, forKey: .bundleId)
        try c.encodeIfPresent(url, forKey: .url)
        try c.encodeIfPresent(title, forKey: .title)
        if idle { try c.encode(true, forKey: .idle) }
    }

    /// 能否与下一次采样合并为同一段
    fileprivate func sameActivity(as s: ActivitySample) -> Bool {
        idle == s.idle && bundleId == s.bundleId && app == s.app && url == s.url && title == s.title
    }
}

/// 一天的时间线
struct ActivityDay: Codable {
    var version: Int = 1
    var date: String
    var segments: [ActivitySegment] = []
    var switches: Int = 0
}

/// 每次采样（每秒一次）的前台活动
struct ActivitySample {
    let app: String
    let bundleId: String?
    let url: String?
    let title: String?
    let idle: Bool
}

/// 时间线存储：内存中维护今天，按天落盘到 Application Support/HiBar/activity/YYYY-MM-DD.json。
final class ActivityStore: ObservableObject {
    static let shared = ActivityStore()

    /// 每 5 秒自增一次（有新数据时），驱动界面刷新；避免每秒触发重绘
    @Published private(set) var revision = 0

    private(set) var today: ActivityDay
    private var dirty = false
    private var pendingRevision = false
    private var lastBundleId: String?
    private var cache: [String: ActivityDay] = [:]
    private var timers: [Timer] = []

    let directory: URL

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        directory = base.appendingPathComponent("HiBar/activity", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let todayString = Self.dateFormatter.string(from: Date())
        today = ActivityDay(date: todayString)
        if let loaded = Self.read(url: directory.appendingPathComponent("\(todayString).json")) {
            today = loaded
        }
        lastBundleId = today.segments.last(where: { !$0.idle })?.bundleId

        timers.append(Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.saveIfNeeded() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.pendingRevision else { return }
            self.pendingRevision = false
            self.revision += 1
        })
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.saveIfNeeded()
        }
    }

    // MARK: - Recording

    /// 每次统计 tick 调用。sample 为 nil 表示锁屏 / 睡眠 / 不计入的 App，当前段在此结束。
    func record(_ sample: ActivitySample?, at now: Date = Date(), interval: TimeInterval = 1.0) {
        let dateString = Self.dateFormatter.string(from: now)
        if dateString != today.date {
            rollover(to: dateString)
        }
        guard let sample else { return }

        if var last = today.segments.last,
           last.sameActivity(as: sample),
           now.timeIntervalSince(last.end) <= interval * 2.5 {
            last.end = now
            today.segments[today.segments.count - 1] = last
        } else {
            let seg = ActivitySegment(
                start: now.addingTimeInterval(-interval), end: now,
                app: sample.app, bundleId: sample.bundleId, url: sample.url,
                title: sample.title, idle: sample.idle
            )
            today.segments.append(seg)
            if !sample.idle {
                if let prev = lastBundleId, prev != sample.bundleId { today.switches += 1 }
                lastBundleId = sample.bundleId
            }
        }
        dirty = true
        pendingRevision = true
    }

    private func rollover(to newDate: String) {
        save(today)
        cache[today.date] = today
        today = ActivityDay(date: newDate)
        lastBundleId = nil
        dirty = false
        revision += 1
    }

    // MARK: - Reading

    func day(for date: String) -> ActivityDay? {
        if date == today.date { return today }
        if let cached = cache[date] { return cached }
        guard let loaded = Self.read(url: directory.appendingPathComponent("\(date).json")) else { return nil }
        if cache.count > 40 { cache.removeAll() }
        cache[date] = loaded
        return loaded
    }

    func hasDay(_ date: String) -> Bool {
        date == today.date || cache[date] != nil
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(date).json").path)
    }

    // MARK: - Persistence

    func saveIfNeeded() {
        guard dirty else { return }
        save(today)
        dirty = false
    }

    private func save(_ day: ActivityDay) {
        guard !day.segments.isEmpty else { return }
        let url = directory.appendingPathComponent("\(day.date).json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try encoder.encode(day).write(to: url, options: .atomic)
        } catch {
            NSLog("[HiBar][Activity] save failed: \(error)")
        }
    }

    private static func read(url: URL) -> ActivityDay? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(ActivityDay.self, from: data)
    }
}

/// 前台窗口标题采集（可选，默认关闭）。需要「屏幕录制」权限才能读到其他 App 的窗口标题。
final class WindowTitleSampler {
    static let shared = WindowTitleSampler()
    static let enabledKey = "activity.recordWindowTitles"

    private var cached: (pid: pid_t, title: String?, at: Date)?

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// 前台 App 最上层窗口的标题；2 秒内复用缓存
    func title(for pid: pid_t) -> String? {
        guard isEnabled, CGPreflightScreenCaptureAccess() else { return nil }
        if let c = cached, c.pid == pid, Date().timeIntervalSince(c.at) < 2 { return c.title }
        let title = Self.readTitle(pid: pid)
        cached = (pid, title, Date())
        return title
    }

    private static func readTitle(pid: pid_t) -> String? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        for info in list {
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let name = info[kCGWindowName as String] as? String else { continue }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            return trimmed.count > 140 ? String(trimmed.prefix(140)) : trimmed
        }
        return nil
    }
}
