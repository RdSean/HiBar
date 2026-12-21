import SwiftUI
import Charts

private enum StatsSubTab: String, CaseIterable, Identifiable {
    case overview
    case apps
    case sites
    case uncategorized

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return NSLocalizedString("概览", comment: "")
        case .apps: return NSLocalizedString("应用", comment: "")
        case .sites: return NSLocalizedString("网站", comment: "")
        case .uncategorized: return NSLocalizedString("待分类", comment: "")
        }
    }
}

/// Option+W 面板里的「统计」Tab（800×600）。
struct StatsDashboardView: View {
    @Binding var selectedTab: HiPanelTab
    @ObservedObject var usageTracker: AppUsageTracker

    @State private var selectedDate: String = AppUsageTracker.dateFormatter.string(from: Date())
    @State private var subTab: StatsSubTab = .overview
    @State private var hoveredBlock: TimelineBlock?
    @State private var selectedSiteDomains = Set<String>()
    @State private var lastClickedSiteDomain: String?

    private var isToday: Bool { selectedDate == usageTracker.lastSaveDate }

    private var metrics: DayProductivityMetrics {
        usageTracker.metrics(for: selectedDate)
    }

    private var trend: [DailyTrendPoint] {
        usageTracker.weeklyTrend(endingOn: selectedDate)
    }

    private var uncategorizedCount: Int {
        metrics.uncategorizedApps.count + metrics.uncategorizedSites.count
    }

    var body: some View {
        let m = metrics
        VStack(spacing: 0) {
            topBar
            Divider()
            subTabBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    kpiRow(m)
                    secondaryStrip(m)
                    timelineSection(m)

                    switch subTab {
                    case .overview:
                        overviewSection(m)
                    case .apps:
                        appsSection(m)
                    case .sites:
                        sitesSection(m)
                    case .uncategorized:
                        uncategorizedSection(m)
                    }
                }
                .padding(16)
            }
        }
        .background(.clear)
        .onChange(of: selectedDate) { _ in
            selectedSiteDomains.removeAll()
            lastClickedSiteDomain = nil
        }
        .onChange(of: subTab) { _ in
            selectedSiteDomains.removeAll()
            lastClickedSiteDomain = nil
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            HiPanelTabSwitcher(selection: $selectedTab)
            HiPanelTabShortcutHint(selection: $selectedTab, compact: true)

            Spacer()

            HStack(spacing: 6) {
                Button(action: { shiftDay(by: -1) }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Text(dateDisplayString(selectedDate))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(minWidth: 108)

                Button(action: { shiftDay(by: 1) }) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(isToday)
                .opacity(isToday ? 0.35 : 1)

                if !isToday {
                    Button(NSLocalizedString("今天", comment: "")) {
                        selectedDate = usageTracker.lastSaveDate
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.accentColor)
                    .padding(.leading, 4)
                }
            }

            Spacer()

            Button {
                YunxiaoPanel.shared.close()
                (NSApp.delegate as? AppDelegate)?.openSettings()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help(NSLocalizedString("规则与统计设置", comment: ""))
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    private var subTabBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $subTab) {
                ForEach(StatsSubTab.allCases) { tab in
                    if tab == .uncategorized && uncategorizedCount > 0 {
                        Text("\(tab.title) (\(uncategorizedCount))").tag(tab)
                    } else {
                        Text(tab.title).tag(tab)
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 320)

            Spacer()

            if !metrics.hasTimeline && metrics.activeDuration > 0 {
                Label(NSLocalizedString("旧版汇总数据（无时间线/专注）", comment: ""), systemImage: "info.circle")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - KPI Cards

    private func kpiRow(_ m: DayProductivityMetrics) -> some View {
        let delta = usageTracker.lastWeekSameDayScoreDelta(for: selectedDate)
        let targetPct = usageTracker.dailyTargetDuration > 0
            ? Int((m.activeDuration / usageTracker.dailyTargetDuration * 100).rounded()) : 0
        return HStack(spacing: 10) {
            kpiCard(
                title: NSLocalizedString("有效时长", comment: ""),
                value: ProductivityMetricsCalculator.formatDuration(m.activeDuration),
                sub: String(format: NSLocalizedString("目标 %d%% · 发呆 %@", comment: ""),
                            targetPct, ProductivityMetricsCalculator.formatDuration(m.idleDuration)),
                accent: .blue
            )
            kpiCard(
                title: NSLocalizedString("效率得分", comment: ""),
                value: m.productivityScore.map { "\($0)" } ?? "—",
                sub: delta.map { $0 >= 0 ? "较上周 +\($0)" : "较上周 \($0)" }
                    ?? NSLocalizedString("0–100 加权得分", comment: ""),
                accent: scoreColor(m.productivityScore)
            )
            kpiCard(
                title: NSLocalizedString("专注时长", comment: ""),
                value: m.hasTimeline ? ProductivityMetricsCalculator.formatDuration(m.focusDuration) : "—",
                sub: m.hasTimeline
                    ? String(format: NSLocalizedString("%d 段 · 最长 %@", comment: ""),
                             m.focusSessionCount, ProductivityMetricsCalculator.formatDuration(m.longestFocusSession))
                    : NSLocalizedString("需要时间线数据", comment: ""),
                accent: Color(red: 0.13, green: 0.66, blue: 0.53)
            )
            kpiCard(
                title: NSLocalizedString("碎片化", comment: ""),
                value: String(format: "%.0f/h", m.switchesPerHour),
                sub: String(format: NSLocalizedString("切换 %d · 均停 %@", comment: ""),
                            m.switches, ProductivityMetricsCalculator.formatDuration(m.averageStayDuration)),
                accent: m.switchesPerHour > 35 ? .orange : .secondary
            )
        }
    }

    private func kpiCard(title: String, value: String, sub: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundColor(accent == .secondary ? .primary : accent)
            Text(sub)
                .font(.system(size: 10).monospacedDigit())
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.07), lineWidth: 1))
    }

    private func secondaryStrip(_ m: DayProductivityMetrics) -> some View {
        HStack(spacing: 18) {
            miniStat(icon: "sunrise", label: NSLocalizedString("开工/收工", comment: ""),
                     value: m.hasTimeline
                        ? "\(ProductivityMetricsCalculator.formatTime(m.firstActiveAt)) – \(ProductivityMetricsCalculator.formatTime(m.lastActiveAt))"
                        : "—")
            miniStat(icon: "clock", label: NSLocalizedString("工作跨度", comment: ""),
                     value: m.hasTimeline ? ProductivityMetricsCalculator.formatDuration(m.workSpan) : "—")
            miniStat(icon: "bubble.left.and.bubble.right", label: NSLocalizedString("沟通占比", comment: ""),
                     value: String(format: "%.0f%% (%@)", m.communicationRatio * 100,
                                   ProductivityMetricsCalculator.formatDuration(m.communicationDuration)))
            miniStat(icon: "exclamationmark.triangle", label: NSLocalizedString("分心", comment: ""),
                     value: ProductivityMetricsCalculator.formatDuration(m.distractingDuration))
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.035)))
    }

    private func miniStat(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
    }

    // MARK: - Timeline

    private func timelineSection(_ m: DayProductivityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(NSLocalizedString("今日时间线", comment: ""))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let b = hoveredBlock {
                    HStack(spacing: 6) {
                        Circle().fill(b.isIdle ? Color.secondary.opacity(0.4) : b.level.color).frame(width: 7, height: 7)
                        Text("\(ProductivityMetricsCalculator.formatTime(b.start))–\(ProductivityMetricsCalculator.formatTime(b.end))")
                            .monospacedDigit()
                        Text(b.domain ?? b.app).fontWeight(.semibold)
                        Text(b.category.displayName).foregroundColor(.secondary)
                        Text(ProductivityMetricsCalculator.formatDuration(b.duration)).foregroundColor(.secondary)
                        if let t = b.title, !t.isEmpty {
                            Text("· \(t)").foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                } else {
                    HStack(spacing: 8) {
                        ForEach([ProductivityLevel.veryProductive, .productive, .neutral, .distracting, .veryDistracting]) { lv in
                            HStack(spacing: 3) {
                                Circle().fill(lv.color).frame(width: 6, height: 6)
                                Text(lv.displayName)
                            }
                        }
                    }
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                }
            }

            if m.hasTimeline, let first = m.firstActiveAt, let last = m.lastActiveAt, last > first {
                let cal = Calendar.current
                let dayStart = cal.date(bySettingHour: min(cal.component(.hour, from: first), 8), minute: 0, second: 0, of: first) ?? first
                let dayEnd = max(last, dayStart.addingTimeInterval(3600))
                let totalSpan = dayEnd.timeIntervalSince(dayStart)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.primary.opacity(0.06))
                        ForEach(m.timelineBlocks) { block in
                            let x = max(0, block.start.timeIntervalSince(dayStart) / totalSpan) * geo.size.width
                            let w = max(1.5, block.duration / totalSpan * geo.size.width)
                            Rectangle()
                                .fill(block.isIdle ? Color.secondary.opacity(0.22) : block.level.color)
                                .frame(width: w)
                                .offset(x: x)
                                .onHover { inside in
                                    hoveredBlock = inside ? block : (hoveredBlock?.id == block.id ? nil : hoveredBlock)
                                }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .frame(height: 22)

                HStack {
                    Text(ProductivityMetricsCalculator.formatTime(dayStart))
                    Spacer()
                    Text(ProductivityMetricsCalculator.formatTime(dayStart.addingTimeInterval(totalSpan / 2)))
                    Spacer()
                    Text(ProductivityMetricsCalculator.formatTime(dayEnd))
                }
                .font(.system(size: 9).monospacedDigit())
                .foregroundColor(.secondary)
            } else {
                Text(NSLocalizedString("开始记录后，这里会按效率等级显示一天的时间线", comment: ""))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .center)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
            }
        }
    }

    // MARK: - Overview

    private func overviewSection(_ m: DayProductivityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                categoryCard(m)
                weeklyTrendCard
            }
            HStack(alignment: .top, spacing: 12) {
                hourlyChartCard(m)
                distractionsCard(m)
            }
        }
    }

    private func categoryCard(_ m: DayProductivityMetrics) -> some View {
        let items = m.categoryBreakdown.sorted { $0.value > $1.value }
        let total = max(1, m.activeDuration)
        return card(title: NSLocalizedString("类别分布", comment: "")) {
            if items.isEmpty {
                emptyHint(NSLocalizedString("暂无记录", comment: ""))
            } else {
                VStack(spacing: 6) {
                    ForEach(items.prefix(8), id: \.key) { cat, dur in
                        HStack(spacing: 6) {
                            Image(systemName: cat.iconName)
                                .font(.system(size: 10))
                                .foregroundColor(cat.color)
                                .frame(width: 14)
                            Text(cat.displayName)
                                .font(.system(size: 11))
                                .frame(width: 60, alignment: .leading)
                            GeometryReader { geo in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(cat.color.opacity(0.85))
                                    .frame(width: max(3, CGFloat(dur / total) * geo.size.width))
                            }
                            .frame(height: 8)
                            Text(ProductivityMetricsCalculator.formatDuration(dur))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 44, alignment: .trailing)
                            Text("\(Int((dur / total * 100).rounded()))%")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var weeklyTrendCard: some View {
        card(title: NSLocalizedString("近 7 天效率趋势", comment: "")) {
            Chart(trend) { pt in
                BarMark(
                    x: .value("日期", pt.label),
                    y: .value("高效", pt.productiveDuration / 3600.0)
                )
                .foregroundStyle(ProductivityLevel.veryProductive.color.gradient)
                .position(by: .value("类型", "高效"))

                BarMark(
                    x: .value("日期", pt.label),
                    y: .value("分心", pt.distractingDuration / 3600.0)
                )
                .foregroundStyle(ProductivityLevel.veryDistracting.color.opacity(0.85))
                .position(by: .value("类型", "分心"))
            }
            .chartYAxisLabel("h")
            .frame(height: 155)
        }
    }

    private func hourlyChartCard(_ m: DayProductivityMetrics) -> some View {
        struct HourPoint: Identifiable {
            let id: String
            let hour: Int
            let level: ProductivityLevel
            let minutes: Double
        }
        var data: [HourPoint] = []
        for h in 0..<24 {
            guard let map = m.hourlyByLevel[h] else { continue }
            for lv in ProductivityLevel.allCases {
                let sec = map[lv] ?? 0
                if sec > 0 { data.append(HourPoint(id: "\(h)-\(lv.rawValue)", hour: h, level: lv, minutes: sec / 60.0)) }
            }
        }
        return card(title: NSLocalizedString("每小时效率分布", comment: "")) {
            if data.isEmpty {
                emptyHint(NSLocalizedString("暂无记录", comment: ""))
            } else {
                Chart(data) { p in
                    BarMark(
                        x: .value("小时", p.hour),
                        y: .value("分钟", p.minutes)
                    )
                    .foregroundStyle(p.level.color)
                }
                .chartXScale(domain: 0...23)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 9, 12, 15, 18, 21, 23])
                }
                .chartYAxisLabel("m")
                .frame(height: 135)
            }
        }
    }

    private func distractionsCard(_ m: DayProductivityMetrics) -> some View {
        card(title: NSLocalizedString("分心来源 Top 5", comment: "")) {
            if m.topDistractions.isEmpty {
                emptyHint(NSLocalizedString("今天没有分心记录", comment: ""))
            } else {
                VStack(spacing: 6) {
                    ForEach(m.topDistractions.prefix(5)) { item in
                        HStack(spacing: 8) {
                            if item.isSite {
                                Image(systemName: "globe")
                                    .font(.system(size: 12))
                                    .foregroundColor(item.level.color)
                                    .frame(width: 16)
                            } else {
                                Image(nsImage: AppIconUtils.getAppIcon(bundleId: item.bundleId, appName: item.name, category: item.category))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                            }
                            Text(item.name)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            Text(item.category.displayName)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Text(ProductivityMetricsCalculator.formatDuration(item.duration))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundColor(item.level.color)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Apps

    private func appsSection(_ m: DayProductivityMetrics) -> some View {
        card(title: String(format: NSLocalizedString("应用排行 (%d)", comment: ""), m.topApps.count)) {
            if m.topApps.isEmpty {
                emptyHint(NSLocalizedString("暂无应用记录", comment: ""))
            } else {
                VStack(spacing: 2) {
                    ForEach(m.topApps) { item in
                        appRow(item, total: max(1, m.activeDuration))
                        Divider().opacity(0.4)
                    }
                }
            }
        }
    }

    private func appRow(_ item: AppMetricItem, total: TimeInterval) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: AppIconUtils.getAppIcon(bundleId: item.bundleId, appName: item.appName, category: item.category))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.appName).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if let bid = item.bundleId {
                    Text(bid).font(.system(size: 9)).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            categoryMenu(current: item.category) { newCat in
                usageTracker.appCategorizer?.addUserRule(appName: item.appName, bundleId: item.bundleId, category: newCat)
            }
            levelMenu(current: item.level) { newLv in
                usageTracker.appCategorizer?.setLevel(newLv, appName: item.appName, bundleId: item.bundleId)
            }
            Text("\(item.switches)次")
                .font(.system(size: 10).monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .trailing)
            Text(ProductivityMetricsCalculator.formatDuration(item.duration))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Sites

    private func sitesSection(_ m: DayProductivityMetrics) -> some View {
        card(title: String(format: NSLocalizedString("网站排行 (%d)", comment: ""), m.topSites.count)) {
            if m.topSites.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    emptyHint(NSLocalizedString("暂无网站记录。请确认「设置 → 统计策略」中已为浏览器授予自动化权限。", comment: ""))
                }
            } else {
                siteListWithBatchBar(m.topSites)
            }
        }
    }

    /// 带多选与批量操作工具栏的网站列表（「网站」与「待分类」共用）
    private func siteListWithBatchBar(_ items: [SiteMetricItem]) -> some View {
        let domains = items.map(\.domain)
        let activeSelection = selectedSiteDomains.intersection(domains)
        let allSelected = !domains.isEmpty && activeSelection.count == domains.count
        let orderedSelection = domains.filter { activeSelection.contains($0) }

        return VStack(spacing: 6) {
            // 批量操作栏
            HStack(spacing: 10) {
                Button {
                    if allSelected {
                        selectedSiteDomains.subtract(domains)
                    } else {
                        selectedSiteDomains.formUnion(domains)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: allSelected ? "checkmark.square.fill" : (activeSelection.isEmpty ? "square" : "minus.square.fill"))
                            .foregroundColor(activeSelection.isEmpty ? .secondary : .accentColor)
                        Text(allSelected ? NSLocalizedString("取消全选", comment: "") : NSLocalizedString("全选", comment: ""))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if activeSelection.isEmpty {
                    Text(NSLocalizedString("点击勾选或 Shift+点击连选以批量分类", comment: ""))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Spacer()
                } else {
                    Text(String(format: NSLocalizedString("已选 %d 项", comment: ""), activeSelection.count))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundColor(.accentColor)

                    Spacer()

                    batchCategoryMenu { newCat in
                        usageTracker.webCategorizer.setDomains(orderedSelection, category: newCat)
                        selectedSiteDomains.subtract(orderedSelection)
                    }

                    batchLevelMenu { newLv in
                        usageTracker.webCategorizer.setDomains(orderedSelection, level: .some(newLv))
                        selectedSiteDomains.subtract(orderedSelection)
                    }

                    Button {
                        usageTracker.webCategorizer.ignoreDomains(orderedSelection)
                        selectedSiteDomains.subtract(orderedSelection)
                    } label: {
                        Text(NSLocalizedString("忽略", comment: ""))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        selectedSiteDomains.subtract(domains)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(NSLocalizedString("清空选择", comment: ""))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(activeSelection.isEmpty ? Color.primary.opacity(0.03) : Color.accentColor.opacity(0.08))
            )

            VStack(spacing: 1) {
                ForEach(items) { item in
                    let isSelected = activeSelection.contains(item.domain)
                    siteRow(item, isSelected: isSelected, allDomains: domains, activeSelection: orderedSelection)
                    if item.id != items.last?.id {
                        Divider().opacity(0.35)
                    }
                }
            }
        }
    }

    private func toggleSiteSelection(_ domain: String, in allDomains: [String]) {
        let shiftDown = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
        if shiftDown,
           let anchor = lastClickedSiteDomain,
           let i1 = allDomains.firstIndex(of: anchor),
           let i2 = allDomains.firstIndex(of: domain) {
            let range = min(i1, i2)...max(i1, i2)
            selectedSiteDomains.formUnion(allDomains[range])
        } else {
            if selectedSiteDomains.contains(domain) {
                selectedSiteDomains.remove(domain)
            } else {
                selectedSiteDomains.insert(domain)
            }
        }
        lastClickedSiteDomain = domain
    }

    private func siteRow(_ item: SiteMetricItem, isSelected: Bool, allDomains: [String], activeSelection: [String]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 13))
                .foregroundColor(isSelected ? .accentColor : .secondary.opacity(0.55))
                .frame(width: 16)
            Image(systemName: "globe")
                .font(.system(size: 14))
                .foregroundColor(item.category.color)
                .frame(width: 18)
            Text(item.domain)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer()
            categoryMenu(current: item.category) { newCat in
                usageTracker.webCategorizer.setDomain(item.domain, category: newCat)
                selectedSiteDomains.remove(item.domain)
            }
            levelMenu(current: item.level) { newLv in
                usageTracker.webCategorizer.setDomain(item.domain, level: .some(newLv))
            }
            Text("\(item.visits)次")
                .font(.system(size: 10).monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 38, alignment: .trailing)
            Text(ProductivityMetricsCalculator.formatDuration(item.duration))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            toggleSiteSelection(item.domain, in: allDomains)
        }
        .contextMenu {
            if isSelected && activeSelection.count > 1 {
                Button(String(format: NSLocalizedString("忽略所选 (%d)", comment: ""), activeSelection.count)) {
                    usageTracker.webCategorizer.ignoreDomains(activeSelection)
                    selectedSiteDomains.subtract(activeSelection)
                }
            } else {
                Button(NSLocalizedString("忽略该域名", comment: "")) {
                    usageTracker.webCategorizer.ignoreDomain(item.domain)
                    selectedSiteDomains.remove(item.domain)
                }
            }
        }
    }

    private func batchCategoryMenu(onSelect: @escaping (AppCategory) -> Void) -> some View {
        Menu {
            let groups = Dictionary(grouping: AppCategory.assignable, by: \.group)
            let order = ["创造", "协作", "学习", "工具", "分心", "其他"].map { NSLocalizedString($0, comment: "") }
            ForEach(order, id: \.self) { g in
                if let list = groups[g] {
                    Section(g) {
                        ForEach(list) { cat in
                            Button(cat.displayName) { onSelect(cat) }
                        }
                    }
                }
            }
        } label: {
            Text(NSLocalizedString("设为类别", comment: ""))
                .font(.system(size: 11, weight: .medium))
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
    }

    private func batchLevelMenu(onSelect: @escaping (ProductivityLevel?) -> Void) -> some View {
        Menu {
            ForEach(ProductivityLevel.allCases.reversed()) { lv in
                Button("\(lv.shortName) \(lv.displayName)") { onSelect(lv) }
            }
            Divider()
            Button(NSLocalizedString("恢复类别默认", comment: "")) { onSelect(nil) }
        } label: {
            Text(NSLocalizedString("设为等级", comment: ""))
                .font(.system(size: 11, weight: .medium))
        }
        .menuStyle(.borderedButton)
        .controlSize(.small)
        .fixedSize()
    }

    // MARK: - Uncategorized queue

    private func uncategorizedSection(_ m: DayProductivityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if uncategorizedCount == 0 {
                card(title: NSLocalizedString("待分类队列", comment: "")) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                        Text(NSLocalizedString("当天所有应用和网站都已分类", comment: ""))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }
            }
            if !m.uncategorizedApps.isEmpty {
                card(title: NSLocalizedString("未分类应用", comment: "")) {
                    ForEach(m.uncategorizedApps) { item in
                        appRow(item, total: max(1, m.activeDuration))
                    }
                }
            }
            if !m.uncategorizedSites.isEmpty {
                card(title: NSLocalizedString("未分类网站", comment: "")) {
                    siteListWithBatchBar(m.uncategorizedSites)
                }
            }
        }
    }

    // MARK: - Reusable menus & chrome

    private func categoryMenu(current: AppCategory, onSelect: @escaping (AppCategory) -> Void) -> some View {
        Menu {
            let groups = Dictionary(grouping: AppCategory.assignable, by: \.group)
            let order = ["创造", "协作", "学习", "工具", "分心", "其他"].map { NSLocalizedString($0, comment: "") }
            ForEach(order, id: \.self) { g in
                if let list = groups[g] {
                    Section(g) {
                        ForEach(list) { cat in
                            Button(action: { onSelect(cat) }) {
                                Text(cat == current ? "\(cat.displayName)    ✓" : cat.displayName)
                            }
                        }
                    }
                }
            }
        } label: {
            CategoryTag(category: current, showIcon: false)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func levelMenu(current: ProductivityLevel, onSelect: @escaping (ProductivityLevel?) -> Void) -> some View {
        Menu {
            ForEach(ProductivityLevel.allCases.reversed()) { lv in
                Button(action: { onSelect(lv) }) {
                    Text(lv == current ? "\(lv.shortName) \(lv.displayName)    ✓" : "\(lv.shortName) \(lv.displayName)")
                }
            }
            Divider()
            Button(NSLocalizedString("恢复类别默认", comment: "")) { onSelect(nil) }
        } label: {
            Text(current.shortName)
                .font(.system(size: 10, weight: .bold).monospacedDigit())
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(current.color.opacity(0.18))
                .foregroundColor(current.color)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func card<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.07), lineWidth: 1))
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .padding(.vertical, 12)
    }

    private func scoreColor(_ score: Int?) -> Color {
        guard let s = score else { return .secondary }
        if s >= 75 { return Color(red: 0.11, green: 0.55, blue: 0.95) }
        if s >= 55 { return Color(red: 0.13, green: 0.66, blue: 0.53) }
        if s >= 35 { return .orange }
        return Color(red: 0.90, green: 0.26, blue: 0.24)
    }

    private func shiftDay(by delta: Int) {
        guard let d = AppUsageTracker.dateFormatter.date(from: selectedDate),
              let next = Calendar.current.date(byAdding: .day, value: delta, to: d) else { return }
        let ds = AppUsageTracker.dateFormatter.string(from: next)
        if ds <= usageTracker.lastSaveDate { selectedDate = ds }
    }

    private func dateDisplayString(_ ds: String) -> String {
        if ds == usageTracker.lastSaveDate { return NSLocalizedString("今天 · ", comment: "") + String(ds.suffix(5)) }
        guard let d = AppUsageTracker.dateFormatter.date(from: ds) else { return ds }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMdEEE")
        return f.string(from: d)
    }
}
