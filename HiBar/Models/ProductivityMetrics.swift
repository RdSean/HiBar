import Foundation

/// 时间线可视化块（合并了相邻同效率等级的短片段，便于画横条）
struct TimelineBlock: Identifiable, Equatable {
    let id: Int
    let start: Date
    let end: Date
    let app: String
    let bundleId: String?
    let domain: String?
    let title: String?
    let category: AppCategory
    let level: ProductivityLevel
    let isIdle: Bool

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

/// 单个 App 的聚合指标
struct AppMetricItem: Identifiable {
    let id: String // bundleId ?? name
    let appName: String
    let bundleId: String?
    let category: AppCategory
    let level: ProductivityLevel
    let duration: TimeInterval
    let switches: Int
    let isKnown: Bool
}

/// 单个网站的聚合指标
struct SiteMetricItem: Identifiable {
    let id: String // domain
    let domain: String
    let category: AppCategory
    let level: ProductivityLevel
    let duration: TimeInterval
    let visits: Int
    let isKnown: Bool
}

/// 分心来源（App 或网站）
struct DistractionItem: Identifiable {
    let id: String
    let name: String
    let isSite: Bool
    let bundleId: String?
    let category: AppCategory
    let level: ProductivityLevel
    let duration: TimeInterval
}

/// 某一天的完整效率指标（由时间线片段实时计算；旧日期没有时间线时从 `DailySummary` 退化计算）
struct DayProductivityMetrics {
    let date: String
    let hasTimeline: Bool

    // 时长
    let activeDuration: TimeInterval       // 不含发呆
    let idleDuration: TimeInterval
    let totalTracked: TimeInterval         // active + idle

    // 效率得分 0~100（RescueTime 加权：+2→4, +1→3, 0→2, -1→1, -2→0，归一化）
    let productivityScore: Int?            // activeDuration == 0 时为 nil
    let levelBreakdown: [ProductivityLevel: TimeInterval]
    let categoryBreakdown: [AppCategory: TimeInterval]

    // 专注 / 深度工作（连续在高效等级 ≥ 1 的时段，允许中间 ≤ 90s 短暂切换/查资料）
    let focusDuration: TimeInterval
    let focusSessionCount: Int
    let longestFocusSession: TimeInterval

    // 碎片化
    let switches: Int
    let switchesPerHour: Double
    let averageStayDuration: TimeInterval

    // 节奏
    let firstActiveAt: Date?
    let lastActiveAt: Date?
    let workSpan: TimeInterval             // last - first

    // 沟通占比（会议 + 即时通讯 + 邮件）
    let communicationDuration: TimeInterval
    let communicationRatio: Double

    // 小时分布（每小时按等级拆分的秒数）
    let hourlyByLevel: [Int: [ProductivityLevel: TimeInterval]]

    // 排行与待分类
    let topApps: [AppMetricItem]
    let topSites: [SiteMetricItem]
    let topDistractions: [DistractionItem]
    let uncategorizedApps: [AppMetricItem]
    let uncategorizedSites: [SiteMetricItem]

    // 时间线（仅 hasTimeline == true 时有数据）
    let timelineBlocks: [TimelineBlock]

    var productiveDuration: TimeInterval {
        (levelBreakdown[.veryProductive] ?? 0) + (levelBreakdown[.productive] ?? 0)
    }

    var distractingDuration: TimeInterval {
        (levelBreakdown[.distracting] ?? 0) + (levelBreakdown[.veryDistracting] ?? 0)
    }

    static func empty(date: String) -> DayProductivityMetrics {
        DayProductivityMetrics(
            date: date, hasTimeline: false,
            activeDuration: 0, idleDuration: 0, totalTracked: 0,
            productivityScore: nil, levelBreakdown: [:], categoryBreakdown: [:],
            focusDuration: 0, focusSessionCount: 0, longestFocusSession: 0,
            switches: 0, switchesPerHour: 0, averageStayDuration: 0,
            firstActiveAt: nil, lastActiveAt: nil, workSpan: 0,
            communicationDuration: 0, communicationRatio: 0,
            hourlyByLevel: [:],
            topApps: [], topSites: [], topDistractions: [],
            uncategorizedApps: [], uncategorizedSites: [],
            timelineBlocks: []
        )
    }
}

/// 周趋势 / 对比用
struct DailyTrendPoint: Identifiable {
    let id: String // date
    let date: String
    let label: String
    let activeDuration: TimeInterval
    let productiveDuration: TimeInterval
    let distractingDuration: TimeInterval
    let score: Int?
}

enum ProductivityMetricsCalculator {
    /// 专注时段阈值：默认 25 分钟，允许中间 ≤ 90 秒的非高效切换（例如快速回消息/查一下文档）
    static let focusMinDuration: TimeInterval = 25 * 60
    static let focusGraceGap: TimeInterval = 90

    /// 从时间线计算当天指标（推荐路径）
    static func compute(
        day: ActivityDay,
        appCategorizer: AppCategorizer?,
        webCategorizer: WebCategorizer
    ) -> DayProductivityMetrics {
        let segments = day.segments.sorted { $0.start < $1.start }
        guard !segments.isEmpty else { return .empty(date: day.date) }

        var activeDuration: TimeInterval = 0
        var idleDuration: TimeInterval = 0
        var levelBreakdown: [ProductivityLevel: TimeInterval] = [:]
        var categoryBreakdown: [AppCategory: TimeInterval] = [:]
        var hourlyByLevel: [Int: [ProductivityLevel: TimeInterval]] = [:]

        struct AppAcc {
            var name: String
            var bundleId: String?
            var duration: TimeInterval = 0
            var switches: Int = 0
            var category: AppCategory
            var level: ProductivityLevel
            var isKnown: Bool
        }
        struct SiteAcc {
            var domain: String
            var duration: TimeInterval = 0
            var visits: Int = 0
            var category: AppCategory
            var level: ProductivityLevel
            var isKnown: Bool
        }

        var appAccs: [String: AppAcc] = [:]
        var siteAccs: [String: SiteAcc] = [:]
        var lastAppKey: String?
        var lastSiteKey: String?
        var firstActive: Date?
        var lastActive: Date?
        var stayCount = 0
        var stayTotal: TimeInterval = 0
        var timeline: [TimelineBlock] = []
        let cal = Calendar.current

        // 专注段累计
        var focusStart: Date?
        var focusEnd: Date?
        var focusProductiveSum: TimeInterval = 0
        var pendingGapStart: Date?
        var pendingGapDuration: TimeInterval = 0
        var focusSessions: [TimeInterval] = []

        func flushFocus() {
            if focusProductiveSum >= focusMinDuration {
                focusSessions.append(focusProductiveSum)
            }
            focusStart = nil
            focusEnd = nil
            focusProductiveSum = 0
            pendingGapStart = nil
            pendingGapDuration = 0
        }

        for seg in segments {
            let dur = seg.duration
            guard dur > 0 else { continue }

            if seg.idle {
                idleDuration += dur
                if let prev = timeline.last, prev.isIdle, seg.start.timeIntervalSince(prev.end) <= 5 {
                    timeline[timeline.count - 1] = TimelineBlock(
                        id: prev.id, start: prev.start, end: seg.end,
                        app: NSLocalizedString("发呆", comment: ""), bundleId: nil,
                        domain: nil, title: nil, category: .idle, level: .neutral, isIdle: true
                    )
                } else {
                    timeline.append(TimelineBlock(
                        id: timeline.count, start: seg.start, end: seg.end,
                        app: NSLocalizedString("发呆", comment: ""), bundleId: nil,
                        domain: nil, title: nil, category: .idle, level: .neutral, isIdle: true
                    ))
                }
                // 发呆中断专注
                if dur > 60 { flushFocus() }
                continue
            }

            // 有效活动
            activeDuration += dur
            if firstActive == nil { firstActive = seg.start }
            lastActive = seg.end

            // 分类与效率等级
            let isBrowser = seg.bundleId.map { AppCategorizer.browserBundleIds.contains($0) } ?? false
            let category: AppCategory
            let level: ProductivityLevel
            var siteDomain: String?
            var siteKnown = true

            if isBrowser, let url = seg.url, !url.isEmpty {
                let webClass = webCategorizer.classify(url: url)
                category = webClass.category
                level = webClass.level
                siteDomain = webClass.domain
                siteKnown = (category != .uncategorized)

                if let dom = siteDomain {
                    var s = siteAccs[dom] ?? SiteAcc(
                        domain: dom, category: category, level: level, isKnown: siteKnown
                    )
                    s.duration += dur
                    if lastSiteKey != dom { s.visits += 1 }
                    // 如果某个域名既有正则命中也有默认规则，取最后一次占比大的（这里保持首次并更新时长）
                    siteAccs[dom] = s
                    lastSiteKey = dom
                }
            } else {
                category = appCategorizer?.categorize(appName: seg.app, bundleId: seg.bundleId) ?? .uncategorized
                level = appCategorizer?.level(appName: seg.app, bundleId: seg.bundleId, category: category) ?? category.defaultLevel
                lastSiteKey = nil
            }

            levelBreakdown[level, default: 0] += dur
            categoryBreakdown[category, default: 0] += dur

            // 按小时拆分（处理跨整点的片段）
            distributeHourly(start: seg.start, end: seg.end, level: level, calendar: cal, into: &hourlyByLevel)

            // App 统计（浏览器按其默认 category 归档，但效率显示以占比为主；这里记录 App 本体）
            let appKey = seg.bundleId ?? "name:\(seg.app)"
            let appCat = isBrowser
                ? (appCategorizer?.categorize(appName: seg.app, bundleId: seg.bundleId) ?? .utilities)
                : category
            let appLv = isBrowser
                ? (appCategorizer?.level(appName: seg.app, bundleId: seg.bundleId, category: appCat) ?? appCat.defaultLevel)
                : level
            let appKnown = isBrowser || (appCat != .uncategorized)
            var a = appAccs[appKey] ?? AppAcc(
                name: seg.app, bundleId: seg.bundleId, category: appCat, level: appLv, isKnown: appKnown
            )
            a.duration += dur
            if lastAppKey != appKey {
                a.switches += 1
                stayCount += 1
            }
            stayTotal += dur
            appAccs[appKey] = a
            lastAppKey = appKey

            // 时间线合并：同一 App/域名 且间隔 ≤ 10s
            if let prev = timeline.last,
               !prev.isIdle,
               prev.bundleId == seg.bundleId,
               prev.domain == siteDomain,
               prev.category == category,
               prev.level == level,
               seg.start.timeIntervalSince(prev.end) <= 10 {
                timeline[timeline.count - 1] = TimelineBlock(
                    id: prev.id, start: prev.start, end: seg.end,
                    app: prev.app, bundleId: prev.bundleId, domain: prev.domain,
                    title: prev.title ?? seg.title, category: prev.category, level: prev.level, isIdle: false
                )
            } else {
                timeline.append(TimelineBlock(
                    id: timeline.count, start: seg.start, end: seg.end,
                    app: seg.app, bundleId: seg.bundleId, domain: siteDomain,
                    title: seg.title, category: category, level: level, isIdle: false
                ))
            }

            // 专注检测
            let isGapTooLong: Bool = {
                guard let end = focusEnd else { return false }
                return seg.start.timeIntervalSince(end) > focusGraceGap
            }()
            if isGapTooLong { flushFocus() }

            if level.rawValue >= ProductivityLevel.productive.rawValue {
                if focusStart == nil { focusStart = seg.start }
                focusEnd = seg.end
                focusProductiveSum += dur
                pendingGapStart = nil
                pendingGapDuration = 0
            } else if focusStart != nil {
                if pendingGapStart == nil { pendingGapStart = seg.start }
                pendingGapDuration += dur
                if pendingGapDuration > focusGraceGap {
                    flushFocus()
                }
            }
        }
        flushFocus()

        let score = computeScore(levelBreakdown: levelBreakdown, activeDuration: activeDuration)
        let commDuration = categoryBreakdown.reduce(0) { $0 + ($1.key.isCommunication ? $1.value : 0) }
        let switches = day.switches
        let hours = activeDuration / 3600.0
        let switchesPerHour = hours >= 0.05 ? Double(switches) / hours : 0
        let avgStay = stayCount > 0 ? stayTotal / Double(stayCount) : 0
        let span = (firstActive != nil && lastActive != nil) ? max(0, lastActive!.timeIntervalSince(firstActive!)) : 0

        let topApps = appAccs.values
            .map { AppMetricItem(id: $0.bundleId ?? "name:\($0.name)", appName: $0.name, bundleId: $0.bundleId, category: $0.category, level: $0.level, duration: $0.duration, switches: $0.switches, isKnown: $0.isKnown) }
            .sorted { $0.duration > $1.duration }

        let topSites = siteAccs.values
            .map { SiteMetricItem(id: $0.domain, domain: $0.domain, category: $0.category, level: $0.level, duration: $0.duration, visits: $0.visits, isKnown: $0.isKnown) }
            .sorted { $0.duration > $1.duration }

        // 分心来源：把分心网站 + 非浏览器的分心 App 合并排行
        var distractions: [DistractionItem] = []
        for s in topSites where s.level.rawValue < 0 {
            distractions.append(DistractionItem(id: "site:\(s.domain)", name: s.domain, isSite: true, bundleId: nil, category: s.category, level: s.level, duration: s.duration))
        }
        for a in topApps where a.level.rawValue < 0 {
            let isBrowser = a.bundleId.map { AppCategorizer.browserBundleIds.contains($0) } ?? false
            if !isBrowser {
                distractions.append(DistractionItem(id: "app:\(a.id)", name: a.appName, isSite: false, bundleId: a.bundleId, category: a.category, level: a.level, duration: a.duration))
            }
        }
        distractions.sort { $0.duration > $1.duration }

        return DayProductivityMetrics(
            date: day.date,
            hasTimeline: true,
            activeDuration: activeDuration,
            idleDuration: idleDuration,
            totalTracked: activeDuration + idleDuration,
            productivityScore: score,
            levelBreakdown: levelBreakdown,
            categoryBreakdown: categoryBreakdown,
            focusDuration: focusSessions.reduce(0, +),
            focusSessionCount: focusSessions.count,
            longestFocusSession: focusSessions.max() ?? 0,
            switches: switches,
            switchesPerHour: switchesPerHour,
            averageStayDuration: avgStay,
            firstActiveAt: firstActive,
            lastActiveAt: lastActive,
            workSpan: span,
            communicationDuration: commDuration,
            communicationRatio: activeDuration > 0 ? commDuration / activeDuration : 0,
            hourlyByLevel: hourlyByLevel,
            topApps: topApps,
            topSites: topSites,
            topDistractions: Array(distractions.prefix(10)),
            uncategorizedApps: topApps.filter { !$0.isKnown },
            uncategorizedSites: topSites.filter { !$0.isKnown },
            timelineBlocks: timeline
        )
    }

    /// 退化路径：旧历史日期没有时间线文件时，从 `DailySummary` 计算基础指标
    static func compute(
        summary: DailySummary,
        appCategorizer: AppCategorizer?,
        webCategorizer: WebCategorizer
    ) -> DayProductivityMetrics {
        var activeDuration: TimeInterval = 0
        var idleDuration: TimeInterval = 0
        var levelBreakdown: [ProductivityLevel: TimeInterval] = [:]
        var categoryBreakdown: [AppCategory: TimeInterval] = [:]
        var topApps: [AppMetricItem] = []
        var siteAccs: [String: SiteMetricItem] = [:]

        if !summary.appStats.isEmpty {
            for (name, stats) in summary.appStats {
                let dur = stats.durationInSeconds
                guard dur > 0 else { continue }
                let cat = appCategorizer?.categorize(appName: name, bundleId: stats.bundleId) ?? stats.category
                if cat == .idle {
                    idleDuration += dur
                    continue
                }
                let lv = appCategorizer?.level(appName: name, bundleId: stats.bundleId, category: cat) ?? cat.defaultLevel
                activeDuration += dur

                if !stats.webStats.isEmpty {
                    let webTotal = stats.webStats.values.reduce(0) { $0 + $1.duration }
                    for (dom, w) in stats.webStats where w.duration > 0 {
                        let wc = webCategorizer.classify(url: "https://\(dom)/")
                        let wCat = wc.category != .uncategorized ? wc.category : w.category
                        let wLv = wc.category != .uncategorized ? wc.level : wCat.defaultLevel
                        levelBreakdown[wLv, default: 0] += w.duration
                        categoryBreakdown[wCat, default: 0] += w.duration
                        if let existing = siteAccs[dom] {
                            siteAccs[dom] = SiteMetricItem(id: dom, domain: dom, category: wCat, level: wLv, duration: existing.duration + w.duration, visits: existing.visits + w.visitCount, isKnown: wCat != .uncategorized)
                        } else {
                            siteAccs[dom] = SiteMetricItem(id: dom, domain: dom, category: wCat, level: wLv, duration: w.duration, visits: w.visitCount, isKnown: wCat != .uncategorized)
                        }
                    }
                    let rem = max(0, dur - webTotal)
                    if rem > 0 {
                        levelBreakdown[lv, default: 0] += rem
                        categoryBreakdown[cat, default: 0] += rem
                    }
                } else {
                    levelBreakdown[lv, default: 0] += dur
                    categoryBreakdown[cat, default: 0] += dur
                }

                topApps.append(AppMetricItem(
                    id: stats.bundleId ?? "name:\(name)", appName: name, bundleId: stats.bundleId,
                    category: cat, level: lv, duration: dur, switches: stats.switchCount, isKnown: cat != .uncategorized
                ))
            }
        } else {
            for (rawCat, dur) in summary.categoryBreakdown where dur > 0 {
                let cat = AppCategory(storedValue: rawCat) ?? .uncategorized
                if cat == .idle {
                    idleDuration += dur
                } else {
                    activeDuration += dur
                    categoryBreakdown[cat, default: 0] += dur
                    levelBreakdown[cat.defaultLevel, default: 0] += dur
                }
            }
            if activeDuration == 0, summary.totalDuration > 0 {
                activeDuration = summary.totalDuration
            }
        }

        topApps.sort { $0.duration > $1.duration }
        let topSites = siteAccs.values.sorted { $0.duration > $1.duration }
        let score = computeScore(levelBreakdown: levelBreakdown, activeDuration: activeDuration)
        let commDuration = categoryBreakdown.reduce(0) { $0 + ($1.key.isCommunication ? $1.value : 0) }
        let hours = activeDuration / 3600.0
        let switchesPerHour = hours >= 0.05 ? Double(summary.totalSwitches) / hours : 0
        let avgStay = summary.totalSwitches > 0 ? activeDuration / Double(summary.totalSwitches) : 0

        var distractions: [DistractionItem] = []
        for s in topSites where s.level.rawValue < 0 {
            distractions.append(DistractionItem(id: "site:\(s.domain)", name: s.domain, isSite: true, bundleId: nil, category: s.category, level: s.level, duration: s.duration))
        }
        for a in topApps where a.level.rawValue < 0 {
            distractions.append(DistractionItem(id: "app:\(a.id)", name: a.appName, isSite: false, bundleId: a.bundleId, category: a.category, level: a.level, duration: a.duration))
        }
        distractions.sort { $0.duration > $1.duration }

        var hourlyByLevel: [Int: [ProductivityLevel: TimeInterval]] = [:]
        for (h, dur) in summary.hourlyActivity {
            let idle = summary.hourlyIdleDuration[h] ?? 0
            let eff = max(0, dur - idle)
            if eff > 0 { hourlyByLevel[h] = [.neutral: eff] }
        }

        return DayProductivityMetrics(
            date: summary.date,
            hasTimeline: false,
            activeDuration: activeDuration,
            idleDuration: idleDuration,
            totalTracked: activeDuration + idleDuration,
            productivityScore: score,
            levelBreakdown: levelBreakdown,
            categoryBreakdown: categoryBreakdown,
            focusDuration: 0,
            focusSessionCount: 0,
            longestFocusSession: 0,
            switches: summary.totalSwitches,
            switchesPerHour: switchesPerHour,
            averageStayDuration: avgStay,
            firstActiveAt: nil,
            lastActiveAt: nil,
            workSpan: 0,
            communicationDuration: commDuration,
            communicationRatio: activeDuration > 0 ? commDuration / activeDuration : 0,
            hourlyByLevel: hourlyByLevel,
            topApps: topApps,
            topSites: topSites,
            topDistractions: Array(distractions.prefix(10)),
            uncategorizedApps: topApps.filter { !$0.isKnown },
            uncategorizedSites: topSites.filter { !$0.isKnown },
            timelineBlocks: []
        )
    }

    /// 0~100 效率得分：sum(weight_i * dur_i) / (4 * active) * 100
    static func computeScore(levelBreakdown: [ProductivityLevel: TimeInterval], activeDuration: TimeInterval) -> Int? {
        guard activeDuration > 0 else { return nil }
        let weighted = levelBreakdown.reduce(0.0) { $0 + $1.key.scoreWeight * $1.value }
        let score = (weighted / (4.0 * activeDuration)) * 100.0
        return Int(max(0, min(100, score.rounded())))
    }

    private static func distributeHourly(
        start: Date,
        end: Date,
        level: ProductivityLevel,
        calendar: Calendar,
        into map: inout [Int: [ProductivityLevel: TimeInterval]]
    ) {
        var cursor = start
        while cursor < end {
            let hour = calendar.component(.hour, from: cursor)
            guard let nextHour = calendar.date(byAdding: .hour, value: 1, to: calendar.date(from: calendar.dateComponents([.year, .month, .day, .hour], from: cursor)) ?? cursor) else { break }
            let sliceEnd = min(end, nextHour)
            let dur = sliceEnd.timeIntervalSince(cursor)
            if dur > 0 { map[hour, default: [:]][level, default: 0] += dur }
            cursor = sliceEnd
        }
    }

    /// 时长格式化：1h 23m / 45m / <1m
    static func formatDuration(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return seconds > 0 ? "<1m" : "0m" }
        let h = Int(seconds) / 3600
        let m = (Int(seconds) % 3600) / 60
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return "\(m)m"
    }

    static func formatTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
