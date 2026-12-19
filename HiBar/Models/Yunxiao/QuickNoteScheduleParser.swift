import Foundation

/// 从一段记事文本里识别出的「可能的日程」。
struct QuickNoteScheduleDraft: Equatable {
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    /// 命中的原文片段，用于 UI 上提示「识别自：…」
    var matchedText: String
}

/// 基于正则的中文日程识别（英文等其他语言兜底用 NSDataDetector）。
///
/// 支持的写法（可组合）：
/// - 日期：今天/明天/后天/大后天、今晚/明早/明晚、3天后、周五/下周三/本周日/星期六、
///         12月20日、十二月二十号、2026-12-20、2026年12月20日、12/20、20号
/// - 时间：下午3点、晚上8点半、9点一刻、15:30、上午十点二十分；
///         时间段：3点到5点、14:00-15:30；时长：开会1小时、半小时
/// - 地点：@会议室A、地点：3楼
/// - 没写上午/下午且是 1~7 点（"3点开会"）按下午处理。
enum QuickNoteScheduleParser {

    // MARK: - Patterns

    private static let cn = "零〇一二两三四五六七八九十"
    private static let numCN = "[零〇一二两三四五六七八九十]{1,3}"
    private static let periodWords = "凌晨|清晨|早上|早晨|上午|中午|午后|下午|傍晚|晚上|夜里|夜间|今晚|明晚|今早|明早"

    private static func re(_ pattern: String) -> NSRegularExpression {
        // 模式都是常量，编译失败属于编码错误
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static let fullDateRe = re(#"(?<!\d)(?<y>\d{4})\s*[年\-/.]\s*(?<mo>\d{1,2})\s*[月\-/.]\s*(?<d>\d{1,2})(?:\s*[日号])?"#)
    private static let monthDayRe = re(#"(?<mo>\d{1,2}|[一二三四五六七八九十]{1,3})\s*月\s*(?<d>\d{1,2}|[一二三四五六七八九十]{1,3})(?:\s*[日号])?"#)
    private static let slashDateRe = re(#"(?<![\d/.\-:：])(?<mo>\d{1,2})\s*[/\-]\s*(?<d>\d{1,2})(?![\d/\-:：点时])"#)
    private static let relativeDayRe = re(#"(?<w>大后天|后天|明天|明日|今天|今日|今晚|今早|明早|明晚|明晨)"#)
    private static let daysLaterRe = re(#"(?<n>\d{1,3}|[一二两三四五六七八九十]{1,3})\s*天\s*之?后"#)
    private static let weekdayRe = re(#"(?<pre>下下个?|下个?|这个?|本|上个?)?\s*(?:周|星期|礼拜)(?<wd>[一二三四五六日天1-7])"#)
    private static let dayOnlyRe = re(#"(?<![\d月/\-.])(?<d>\d{1,2}|[一二三四五六七八九十]{1,3})\s*[日号](?![线楼门位床车键])"#)

    private static let timeRe = re(
        #"(?<period>"# + periodWords + #")?\s*(?<![\d.第])(?:(?<ch>\d{1,2})\s*[:：]\s*(?<cm>\d{2})|(?<h>\d{1,2}|"# + numCN +
        #")\s*[点點时]\s*钟?\s*(?:(?<half>半)|(?<quarter>一刻|三刻)|(?<m>\d{1,2}|"# + numCN + #")\s*分?)?)"#
    )
    private static let rangeSepRe = re(#"\s*(?:-|~|～|—|–|到|至)\s*"#)
    private static let durationRe = re(#"(?<n>\d{1,2}|[一二两三四五六七八九十]{1,3}|半)\s*个?\s*(?<unit>小时|钟头|分钟)"#)
    private static let locationRe = re(#"(?:[@＠]|(?:地点|地址)\s*[:：]\s*)(?<loc>[^\s，,。；;]+)"#)

    // MARK: - Entry

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> QuickNoteScheduleDraft? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var cal = calendar
        cal.firstWeekday = 2 // 中文习惯：周一是一周第一天
        let zh = parseChinese(trimmed, now: now, cal: cal)
        if let zh, zh.hasDate { return zh.draft }
        // 中文规则没识别到日期时，用 NSDataDetector 兼顾英文（"Dec 22 at 12:30"），取命中更长的一方
        if let en = parseWithDataDetector(trimmed, now: now, cal: cal),
           en.matchedText.count > (zh?.draft.matchedText.count ?? 0) {
            return en
        }
        return zh?.draft
    }

    // MARK: - Chinese rules

    private struct DateHit {
        var day: Date
        var range: NSRange
        var period: String?
    }

    private struct TimeHit {
        var hour: Int
        var minute: Int
        var range: NSRange
        var period: String?
        var usesChineseNumeral: Bool
        var hasMinutePart: Bool
        var isDotForm: Bool
    }

    private static func parseChinese(_ text: String, now: Date, cal: Calendar) -> (draft: QuickNoteScheduleDraft, hasDate: Bool)? {
        let ns = text as NSString
        let today = cal.startOfDay(for: now)
        var consumed: [NSRange] = []

        // 1) 日期
        let dateHit = matchDate(ns, today: today, cal: cal)
        if let dateHit {
            consumed.append(dateHit.range)
            // "12月20日 周六" 这种附带的星期也一并从标题里拿掉
            if let wd = weekdayRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
               !overlaps(wd.range, consumed) {
                consumed.append(wd.range)
            }
        }

        // 2) 时间（可带时间段）
        var startTime: TimeHit?
        var endTime: TimeHit?
        if let t = matchTime(ns, from: 0, anchored: false, excluding: consumed) {
            startTime = t
            consumed.append(t.range)
            // 时间段：3点到5点 / 14:00-15:30
            let after = t.range.location + t.range.length
            if let sep = rangeSepRe.firstMatch(in: text, options: [.anchored], range: NSRange(location: after, length: ns.length - after)) {
                let secondFrom = sep.range.location + sep.range.length
                if let t2 = matchTime(ns, from: secondFrom, anchored: true, excluding: consumed) {
                    endTime = t2
                    consumed.append(NSRange(location: after, length: t2.range.location + t2.range.length - after))
                }
            }
        }

        // 「一点」「两点」这类中文数字 + 点，在没有日期、没有上午下午、也没有分钟时多半不是时间（"快一点"）
        if let t = startTime, dateHit == nil, t.period == nil, t.usesChineseNumeral, !t.hasMinutePart,
           looksLikeDegreeWord(ns, t.range) {
            startTime = nil
            endTime = nil
            consumed.removeAll()
        }

        guard dateHit != nil || startTime != nil else { return nil }

        // 3) 时长
        var duration: TimeInterval?
        if startTime != nil, endTime == nil,
           let d = durationRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
           !overlaps(d.range, consumed),
           let nStr = group(d, "n", ns), let unit = group(d, "unit", ns) {
            let n: Double = nStr == "半" ? 0.5 : Double(cnInt(nStr) ?? 0)
            if n > 0 {
                duration = unit == "分钟" ? n * 60 : n * 3600
                consumed.append(d.range)
            }
        }

        // 4) 地点
        var location: String?
        if let l = locationRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
           !overlaps(l.range, consumed), let loc = group(l, "loc", ns) {
            location = loc
            consumed.append(l.range)
        }

        // 5) 组装时间
        let start: Date
        let end: Date
        let isAllDay: Bool
        if let t = startTime {
            let period = t.period ?? dateHit?.period
            let h = adjustHour(t.hour, period: period, isDotForm: t.isDotForm)
            var base = dateHit?.day ?? today
            guard var s = cal.date(bySettingHour: h, minute: t.minute, second: 0, of: base) else { return nil }
            // 只写了时间且已经过了 → 视为明天
            if dateHit == nil, s < now, let next = cal.date(byAdding: .day, value: 1, to: s) {
                s = next
                base = cal.startOfDay(for: s)
            }
            start = s
            if let t2 = endTime {
                var h2 = adjustHour(t2.hour, period: t2.period ?? period, isDotForm: t2.isDotForm)
                if h2 < h, h2 + 12 < 24, t2.period == nil { h2 += 12 } // 下午3点到5点
                var e = cal.date(bySettingHour: h2, minute: t2.minute, second: 0, of: base) ?? s.addingTimeInterval(3600)
                if e <= s { e = cal.date(byAdding: .day, value: 1, to: e) ?? s.addingTimeInterval(3600) }
                end = e
            } else {
                end = s.addingTimeInterval(duration ?? 3600)
            }
            isAllDay = false
        } else if let d = dateHit {
            start = d.day
            end = d.day
            isAllDay = true
        } else {
            return nil
        }

        let matched = consumed
            .sorted { $0.location < $1.location }
            .map { ns.substring(with: $0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let draft = QuickNoteScheduleDraft(
            title: cleanedTitle(text, removing: consumed),
            start: start,
            end: end,
            isAllDay: isAllDay,
            location: location,
            matchedText: matched
        )
        return (draft, dateHit != nil)
    }

    private static func matchDate(_ ns: NSString, today: Date, cal: Calendar) -> DateHit? {
        let text = ns as String
        let full = NSRange(location: 0, length: ns.length)
        let year = cal.component(.year, from: today)
        let month = cal.component(.month, from: today)

        // 2026-12-20 / 2026年12月20日
        if let m = fullDateRe.firstMatch(in: text, range: full),
           let y = group(m, "y", ns).flatMap(Int.init),
           let mo = group(m, "mo", ns).flatMap(Int.init),
           let d = group(m, "d", ns).flatMap(Int.init),
           let day = makeDate(y, mo, d, cal) {
            return DateHit(day: day, range: m.range)
        }
        // 12月20日 / 十二月二十号（无年份：已过去则顺延到明年）
        if let m = monthDayRe.firstMatch(in: text, range: full),
           let mo = group(m, "mo", ns).flatMap(cnInt),
           let d = group(m, "d", ns).flatMap(cnInt),
           let day = makeUpcoming(month: mo, day: d, year: year, today: today, cal: cal) {
            return DateHit(day: day, range: m.range)
        }
        // 12/20、12-20
        if let m = slashDateRe.firstMatch(in: text, range: full),
           let mo = group(m, "mo", ns).flatMap(Int.init),
           let d = group(m, "d", ns).flatMap(Int.init),
           let day = makeUpcoming(month: mo, day: d, year: year, today: today, cal: cal) {
            return DateHit(day: day, range: m.range)
        }
        // 今天 / 明天 / 明晚 …
        if let m = relativeDayRe.firstMatch(in: text, range: full), let w = group(m, "w", ns) {
            let (offset, period): (Int, String?) = {
                switch w {
                case "今天", "今日": return (0, nil)
                case "今晚": return (0, "晚上")
                case "今早": return (0, "上午")
                case "明天", "明日": return (1, nil)
                case "明早", "明晨": return (1, "上午")
                case "明晚": return (1, "晚上")
                case "后天": return (2, nil)
                case "大后天": return (3, nil)
                default: return (0, nil)
                }
            }()
            if let day = cal.date(byAdding: .day, value: offset, to: today) {
                return DateHit(day: day, range: m.range, period: period)
            }
        }
        // 3天后
        if let m = daysLaterRe.firstMatch(in: text, range: full),
           let n = group(m, "n", ns).flatMap(cnInt), n > 0,
           let day = cal.date(byAdding: .day, value: n, to: today) {
            return DateHit(day: day, range: m.range)
        }
        // 周五 / 下周三 / 本周日
        if let m = weekdayRe.firstMatch(in: text, range: full),
           let wdStr = group(m, "wd", ns) {
            let target: Int = {
                switch wdStr {
                case "日", "天", "7": return 7
                default: return cnInt(wdStr) ?? 1
                }
            }()
            // 今天是周几：周一=1 … 周日=7
            let todayIdx = (cal.component(.weekday, from: today) + 5) % 7 + 1
            var diff = target - todayIdx
            let pre = group(m, "pre", ns) ?? ""
            if pre.hasPrefix("下下") {
                diff += 14
            } else if pre.hasPrefix("下") {
                diff += 7
            } else if pre.hasPrefix("上") {
                diff -= 7
            } else if pre.isEmpty, diff < 0 {
                diff += 7 // 只说「周五」：取最近的一个（含今天）
            }
            if let day = cal.date(byAdding: .day, value: diff, to: today) {
                return DateHit(day: day, range: m.range)
            }
        }
        // 20号（本月，已过去则下个月）
        if let m = dayOnlyRe.firstMatch(in: text, range: full),
           let d = group(m, "d", ns).flatMap(cnInt) {
            if let day = makeDate(year, month, d, cal), day >= today {
                return DateHit(day: day, range: m.range)
            }
            if let nextMonth = cal.date(byAdding: .month, value: 1, to: today) {
                let y2 = cal.component(.year, from: nextMonth)
                let m2 = cal.component(.month, from: nextMonth)
                if let day = makeDate(y2, m2, d, cal) {
                    return DateHit(day: day, range: m.range)
                }
            }
        }
        return nil
    }

    private static func matchTime(_ ns: NSString, from: Int, anchored: Bool, excluding: [NSRange]) -> TimeHit? {
        let text = ns as String
        var searchFrom = from
        while searchFrom < ns.length {
            let range = NSRange(location: searchFrom, length: ns.length - searchFrom)
            guard let m = timeRe.firstMatch(in: text, options: anchored ? [.anchored] : [], range: range) else { return nil }
            defer { searchFrom = m.range.location + 1 }

            let period = group(m, "period", ns)
            var hour: Int?
            var minute = 0
            var usesCN = false
            var hasMinute = false
            var isDot = false

            if let ch = group(m, "ch", ns), let cm = group(m, "cm", ns) {
                hour = Int(ch)
                minute = Int(cm) ?? 0
                hasMinute = true
            } else if let h = group(m, "h", ns) {
                isDot = true
                usesCN = Int(h) == nil
                hour = cnInt(h)
                if group(m, "half", ns) != nil {
                    minute = 30; hasMinute = true
                } else if let q = group(m, "quarter", ns) {
                    minute = q == "一刻" ? 15 : 45; hasMinute = true
                } else if let mm = group(m, "m", ns), let v = cnInt(mm) {
                    minute = v; hasMinute = true
                }
            }

            guard let h = hour, (0...24).contains(h), (0...59).contains(minute) else {
                if anchored { return nil }
                continue
            }
            // 与日期命中区重叠（比如 "明晚8点" 的 "明晚"）时，只保留不重叠的部分
            var r = m.range
            let periodRange = m.range(withName: "period")
            if periodRange.location != NSNotFound, periodRange.length > 0, overlaps(periodRange, excluding) {
                let cut = periodRange.location + periodRange.length
                r = NSRange(location: cut, length: m.range.location + m.range.length - cut)
            } else if overlaps(m.range, excluding) {
                if anchored { return nil }
                continue
            }
            return TimeHit(hour: h == 24 ? 0 : h, minute: minute, range: r, period: period,
                           usesChineseNumeral: usesCN, hasMinutePart: hasMinute, isDotForm: isDot)
        }
        return nil
    }

    /// 「快一点」「有一点」「一点儿」这类程度词不是时间：看前后字排除
    private static func looksLikeDegreeWord(_ ns: NSString, _ r: NSRange) -> Bool {
        let prevSet = "快慢多少早晚好大小高低有差轻重近远再稍这那每点"
        let nextSet = "点儿也都"
        // r 可能带前导空格，找到第一个非空字符之前的那个字
        var start = r.location
        while start < r.location + r.length, ns.substring(with: NSRange(location: start, length: 1)) == " " { start += 1 }
        if start > 0, prevSet.contains(ns.substring(with: NSRange(location: start - 1, length: 1))) { return true }
        let end = r.location + r.length
        if end < ns.length, nextSet.contains(ns.substring(with: NSRange(location: end, length: 1))) { return true }
        return false
    }

    private static func adjustHour(_ hour: Int, period: String?, isDotForm: Bool) -> Int {
        switch period {
        case "下午", "午后", "傍晚", "晚上", "夜里", "夜间", "今晚", "明晚":
            return hour < 12 ? hour + 12 : hour
        case "中午":
            return hour < 11 ? hour + 12 : hour
        case "凌晨":
            return hour == 12 ? 0 : hour
        case .some:
            return hour
        case .none:
            // 「3点开会」：工作语境里 1~7 点基本指下午
            return isDotForm && (1...7).contains(hour) ? hour + 12 : hour
        }
    }

    // MARK: - NSDataDetector fallback（英文等）

    private static func parseWithDataDetector(_ text: String, now: Date, cal: Calendar) -> QuickNoteScheduleDraft? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return nil }
        let ns = text as NSString
        guard let m = detector.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let date = m.date else { return nil }
        let matched = ns.substring(with: m.range)
        // 避免中文碎片误判：至少要含字母或数字
        guard matched.range(of: "[A-Za-z0-9]", options: .regularExpression) != nil else { return nil }

        let hasTime = matched.range(
            of: #"\d{1,2}\s*[:：.]\s*\d{2}|\d\s*(am|pm|a\.m\.|p\.m\.)|noon|midnight|o'clock"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
        let start = hasTime ? date : cal.startOfDay(for: date)
        let end = hasTime ? date.addingTimeInterval(m.duration > 0 ? m.duration : 3600) : start
        return QuickNoteScheduleDraft(
            title: cleanedTitle(text, removing: [m.range]),
            start: start,
            end: end,
            isAllDay: !hasTime,
            location: nil,
            matchedText: matched
        )
    }

    // MARK: - Helpers

    private static func group(_ m: NSTextCheckingResult, _ name: String, _ ns: NSString) -> String? {
        let r = m.range(withName: name)
        guard r.location != NSNotFound, r.length > 0 else { return nil }
        return ns.substring(with: r)
    }

    private static func overlaps(_ r: NSRange, _ list: [NSRange]) -> Bool {
        list.contains { NSIntersectionRange($0, r).length > 0 }
    }

    private static func makeDate(_ y: Int, _ mo: Int, _ d: Int, _ cal: Calendar) -> Date? {
        guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
        guard let date = cal.date(from: DateComponents(year: y, month: mo, day: d)) else { return nil }
        // 拒绝 2月30日 这种会被自动进位的日期
        guard cal.component(.month, from: date) == mo, cal.component(.day, from: date) == d else { return nil }
        return date
    }

    private static func makeUpcoming(month: Int, day: Int, year: Int, today: Date, cal: Calendar) -> Date? {
        if let d = makeDate(year, month, day, cal), d >= today { return d }
        return makeDate(year + 1, month, day, cal)
    }

    /// 中文/阿拉伯数字 → Int：支持 0~99（"十二"、"二十"、"三十一"、"两"）。
    static func cnInt(_ s: String) -> Int? {
        let s = s.trimmingCharacters(in: .whitespaces)
        if let v = Int(s) { return v }
        let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
                                        "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        if s.contains("十") {
            let parts = s.split(separator: "十", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let tens = parts[0].isEmpty ? 1 : (parts[0].count == 1 ? digits[parts[0].first!] : nil)
            let ones = parts[1].isEmpty ? 0 : (parts[1].count == 1 ? digits[parts[1].first!] : nil)
            guard let t = tens, let o = ones else { return nil }
            return t * 10 + o
        }
        guard s.count == 1, let c = s.first else { return nil }
        return digits[c]
    }

    /// 把识别出的日期/时间/地点从原文里拿掉，剩下的当日程标题。
    private static func cleanedTitle(_ text: String, removing ranges: [NSRange]) -> String {
        let mutable = NSMutableString(string: text)
        for r in ranges.sorted(by: { $0.location > $1.location }) where r.location + r.length <= mutable.length {
            mutable.replaceCharacters(in: r, with: " ")
        }
        var result = (mutable as String)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let edge = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。.;；:：、-~～—的"))
        result = result.trimmingCharacters(in: edge)
        return result.isEmpty ? text : result
    }
}
