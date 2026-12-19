import SwiftUI
import AppKit

// MARK: - Navigation Enum
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case menuBar = "Menu Bar"
    case hoverPanel = "Hover Panel"
    case statsStrategy = "Stats Strategy"
    case appRules = "App Rules"
    case webRules = "Web Rules"
    case dotDevice = "Dot Device"
    case yunxiao = "Yunxiao"

    var id: String { rawValue }
    
    var displayName: String {
        if self == .general {
            return NSLocalizedString("General", comment: "")
        }
        if self == .menuBar {
            return NSLocalizedString("菜单栏", comment: "Menu Bar settings page")
        }
        if self == .hoverPanel {
            return NSLocalizedString("浮窗", comment: "Hover panel settings page")
        }
        return NSLocalizedString(self.rawValue, comment: "")
    }
    
    var icon: String {
        switch self {
        case .general: return "gear"
        case .menuBar: return "menubar.rectangle"
        case .hoverPanel: return "macwindow.on.rectangle"
        case .statsStrategy: return "chart.bar"
        case .appRules: return "square.grid.2x2"
        case .webRules: return "globe"
        case .dotDevice: return "dot.circle.and.hand.point.up.left.fill"
        case .yunxiao: return "checklist"
        }
    }
}

// MARK: - Main Settings View
struct SettingsView: View {
    @ObservedObject var appState: AppState
    @State private var selectedPage: SettingsPage? = .general
    
    var body: some View {
        NavigationSplitView {
            // Sidebar
            List(selection: $selectedPage) {
                    Section(header: Text(NSLocalizedString("General", comment: ""))) {
                        NavigationLink(value: SettingsPage.general) {
                            HStack {
                                Label(SettingsPage.general.displayName, systemImage: SettingsPage.general.icon)
                                if appState.usageTracker.isRecalculationNeeded {
                                    Spacer()
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 8, height: 8)
                                }
                            }
                        }
                        NavigationLink(value: SettingsPage.menuBar) {
                            Label(SettingsPage.menuBar.displayName, systemImage: SettingsPage.menuBar.icon)
                        }
                        NavigationLink(value: SettingsPage.hoverPanel) {
                            Label(SettingsPage.hoverPanel.displayName, systemImage: SettingsPage.hoverPanel.icon)
                        }
                        NavigationLink(value: SettingsPage.statsStrategy) {
                            Label(SettingsPage.statsStrategy.displayName, systemImage: SettingsPage.statsStrategy.icon)
                        }
                    }
                    
                    Section(header: Text(NSLocalizedString("Rules", comment: ""))) {
                        NavigationLink(value: SettingsPage.appRules) {
                            Label(SettingsPage.appRules.displayName, systemImage: SettingsPage.appRules.icon)
                        }
                        
                        NavigationLink(value: SettingsPage.webRules) {
                            Label(SettingsPage.webRules.displayName, systemImage: SettingsPage.webRules.icon)
                        }
                    }
                    
                    Section(header: Text(NSLocalizedString("Integration", comment: ""))) {
                        NavigationLink(value: SettingsPage.dotDevice) {
                            Label(SettingsPage.dotDevice.displayName, systemImage: SettingsPage.dotDevice.icon)
                        }
                        NavigationLink(value: SettingsPage.yunxiao) {
                            Label(SettingsPage.yunxiao.displayName, systemImage: SettingsPage.yunxiao.icon)
                        }
                    }
                }
                .listStyle(SidebarListStyle())
            .frame(minWidth: 200)
        } detail: {
            // Detail View
            if let page = selectedPage {
                switch page {
                case .general: GeneralSettingsView(appState: appState)
                case .menuBar: MenuBarSettingsView(appState: appState)
                case .hoverPanel: HoverPanelSettingsView(appState: appState)
                case .statsStrategy: StatsStrategySettingsView(usageTracker: appState.usageTracker)
                case .appRules: AppRulesSettingsView(appState: appState)
                case .webRules: WebRulesSettingsView(webCategorizer: appState.webCategorizer)
                case .dotDevice:
                    if let delegate = NSApplication.shared.delegate as? AppDelegate {
                        DotSettingsView(appState: appState, dotManager: delegate.dotManager)
                    }
                case .yunxiao:
                    YunxiaoSettingsView()
                }
            } else {
                Text(NSLocalizedString("Select a setting", comment: ""))
                    .foregroundColor(.secondary)
            }
        }
        .frame(minWidth: Theme.minWindowWidth, minHeight: Theme.minWindowHeight)
    }
}

private enum AutomationCheckStatus {
    case unknown
    case enabled
    case disabled
}

private struct StatsStrategySettingsView: View {
    @ObservedObject var usageTracker: AppUsageTracker

    @State private var automationStatus: AutomationCheckStatus = .unknown
    @State private var automationStatusDetail: String? = nil
    @State private var isScreenCaptureAuthorized: Bool = WindowMonitor.shared.isScreenCaptureAuthorized()
    @State private var browserPermissions: [String: AutomationPermission] = [:]
    @AppStorage(WindowTitleSampler.enabledKey) private var recordWindowTitles: Bool = false

    private let windowRatioOptions: [Double] = [
        0.001, 0.002, 0.005,
        0.01, 0.02, 0.03,
        0.05, 0.08,
        0.10, 0.15, 0.20,
        0.30, 0.50
    ]
    
    private var ratioOptions: [Double] {
        var values = windowRatioOptions
        if !values.contains(usageTracker.minWindowAreaRatio) {
            values.append(usageTracker.minWindowAreaRatio)
            values.sort()
        }
        return values
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("How stats are calculated", comment: ""))
                        .settingsSectionTitle()

                    Text(NSLocalizedString("Pick the style you like. If a capability isn't enabled, HiBar will quietly switch to a simpler way to keep things moving.", comment: ""))
                        .settingsDescription()

                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(NSLocalizedString("Stats Mode:", comment: ""))
                                .settingsLabel()
                            Picker("", selection: $usageTracker.trackingMode) {
                                ForEach(TrackingMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 240)

                            Spacer()
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(NSLocalizedString("Window threshold:", comment: ""))
                                .settingsLabel()

                            Picker("", selection: $usageTracker.minWindowAreaRatio) {
                                ForEach(ratioOptions, id: \.self) { ratio in
                                    Text(formattedPercent(ratio)).tag(ratio)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 120)

                            Text(formattedPercent(usageTracker.minWindowAreaRatio))
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)

                            Spacer()
                        }

                        Toggle(NSLocalizedString("Include system utility apps (optional)", comment: ""), isOn: $usageTracker.includeSoftExcludedApps)
                            .padding(.leading, Theme.labelWidth + 8)
                            .font(.system(size: 13))

                        Text(NSLocalizedString("This can include apps like Finder or System Settings. If turned off, HiBar keeps the list cleaner by default.", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, Theme.labelWidth + 8)
                    }
                    .settingsCardStyle()
                }

                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("Capabilities", comment: ""))
                        .settingsSectionTitle()

                    Text(NSLocalizedString("These help HiBar add a bit more detail. If you’d rather not enable them, that’s totally fine—HiBar will fall back to a simpler style.", comment: ""))
                        .settingsDescription()

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .center, spacing: 12) {
                            Text(NSLocalizedString("Enable:", comment: ""))
                                .settingsLabel()

                            HStack(spacing: 10) {
                                capabilityPill(
                                    title: NSLocalizedString("Multi-window detail", comment: ""),
                                    iconName: isScreenCaptureAuthorized ? "checkmark.circle.fill" : "circle",
                                    iconColor: isScreenCaptureAuthorized ? .green : .secondary,
                                    action: { handleScreenCaptureCapabilityTap() }
                                )

                                capabilityPill(
                                    title: NSLocalizedString("Browser site recognition", comment: ""),
                                    iconName: browserPillIconName,
                                    iconColor: browserPillIconColor,
                                    action: {
                                        if automationStatus == .unknown {
                                            checkAutomationOnce()
                                        } else {
                                            openAutomationSettings()
                                        }
                                    }
                                )
                            }

                            Spacer()
                        }

                        Text(capabilitiesHintText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.leading, Theme.labelWidth + 8)

                        if let detail = automationStatusDetail {
                            Text(detail)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.leading, Theme.labelWidth + 8)
                        }

                        Divider().padding(.vertical, 4)

                        // 运行中的浏览器逐个检测自动化权限
                        let running = BrowserMonitor.shared.runningBrowsers
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(NSLocalizedString("浏览器网站采集权限", comment: ""))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Button(NSLocalizedString("重新检测", comment: "")) {
                                    refreshBrowserPermissions()
                                }
                                .controlSize(.small)
                            }
                            if running.isEmpty {
                                Text(NSLocalizedString("当前没有运行中的受支持浏览器（Safari / Chrome / Edge / Arc / Brave / Vivaldi / Dia…）。", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(running, id: \.rawValue) { browser in
                                    let perm = browserPermissions[browser.rawValue]
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(permissionColor(perm))
                                            .frame(width: 7, height: 7)
                                        Text(browser.displayName)
                                            .font(.system(size: 12))
                                        Text(permissionLabel(perm))
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                        Spacer()
                                        if perm == .denied {
                                            Button(NSLocalizedString("打开设置", comment: "")) {
                                                openAutomationSettings()
                                            }
                                            .controlSize(.small)
                                        } else if perm != .granted {
                                            Button(NSLocalizedString("授权", comment: "")) {
                                                requestBrowserPermission(browser.rawValue)
                                            }
                                            .controlSize(.small)
                                        }
                                    }
                                }
                            }
                        }

                        Divider().padding(.vertical, 4)

                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(NSLocalizedString("记录前台窗口标题（用于区分项目 / 文档）", comment: ""), isOn: $recordWindowTitles)
                                .font(.system(size: 13))
                            Text(NSLocalizedString("默认关闭。开启后需授予「屏幕录制」权限；标题仅保存在本机 ~/Library/Application Support/HiBar/activity/ 中。", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        if usageTracker.cleanedMockDaysCount > 0 {
                            Text(String(format: NSLocalizedString("已自动清理 %d 天早期演示假数据（原数据已备份至 Application Support/HiBar/backups/）。", comment: ""), usageTracker.cleanedMockDaysCount))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .settingsCardStyle()
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, Theme.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            refreshBrowserPermissions()
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.statsStrategy.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.statsStrategy.icon)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var browserPillIconName: String {
        switch automationStatus {
        case .enabled:
            return "checkmark.circle.fill"
        case .disabled:
            return "circle"
        case .unknown:
            return "questionmark.circle"
        }
    }

    private var browserPillIconColor: Color {
        switch automationStatus {
        case .enabled:
            return .green
        case .disabled:
            return .secondary
        case .unknown:
            return .secondary
        }
    }

    private var capabilitiesHintText: String {
        let multiWindowOff = !isScreenCaptureAuthorized
        let browserOff = (automationStatus == .disabled)

        if multiWindowOff && browserOff {
            return NSLocalizedString("If something is off, HiBar simply switches to a simpler style. You can tap an item above to adjust it anytime.", comment: "")
        }
        if multiWindowOff {
            return NSLocalizedString("Multi-window detail is off right now, so HiBar will use a simpler style automatically.", comment: "")
        }
        if browserOff {
            return NSLocalizedString("Site recognition is off right now. HiBar will still track browser time—just not the current site.", comment: "")
        }
        if automationStatus == .unknown {
            return NSLocalizedString("Tip: tap “Browser site recognition” to check once. If it’s off, HiBar will fall back automatically.", comment: "")
        }
        return NSLocalizedString("All set. If you ever prefer less detail, you can leave these off—HiBar will adjust automatically.", comment: "")
    }

    private func capabilityPill(title: String, iconName: String, iconColor: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .foregroundColor(iconColor)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundColor(.primary.opacity(0.9))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func handleScreenCaptureCapabilityTap() {
        let _ = WindowMonitor.shared.requestScreenCaptureAccessIfNeeded()
        isScreenCaptureAuthorized = WindowMonitor.shared.isScreenCaptureAuthorized()
        openScreenCaptureSettings()
    }

    private func formattedPercent(_ ratio: Double) -> String {
        let percent = ratio * 100
        if abs(percent - percent.rounded()) < 0.0001 {
            return String(format: "%.0f%%", percent)
        }
        return String(format: "%.1f%%", percent)
    }

    private func permissionColor(_ perm: AutomationPermission?) -> Color {
        switch perm {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .orange
        default: return .secondary
        }
    }

    private func permissionLabel(_ perm: AutomationPermission?) -> String {
        switch perm {
        case .granted: return NSLocalizedString("已授权", comment: "")
        case .denied: return NSLocalizedString("已拒绝", comment: "")
        case .notDetermined: return NSLocalizedString("未授权", comment: "")
        case .notRunning: return NSLocalizedString("未运行", comment: "")
        default: return NSLocalizedString("待检测", comment: "")
        }
    }

    private func refreshBrowserPermissions() {
        let running = BrowserMonitor.shared.runningBrowsers
        DispatchQueue.global(qos: .userInitiated).async {
            var next: [String: AutomationPermission] = [:]
            for b in running {
                next[b.rawValue] = BrowserMonitor.shared.automationPermission(for: b.rawValue, ask: false)
            }
            DispatchQueue.main.async {
                browserPermissions = next
                if next.values.contains(.granted) { automationStatus = .enabled }
                else if next.values.contains(.denied) { automationStatus = .disabled }
            }
        }
    }

    private func requestBrowserPermission(_ bundleId: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let perm = BrowserMonitor.shared.automationPermission(for: bundleId, ask: true)
            DispatchQueue.main.async {
                browserPermissions[bundleId] = perm
                if perm == .granted { automationStatus = .enabled }
                else if perm == .denied { automationStatus = .disabled }
            }
        }
    }

    private func checkAutomationOnce() {
        automationStatusDetail = nil

        let browserType = suggestedBrowserTypeForCheck()
        guard browserType != .unknown else {
            automationStatus = .unknown
            automationStatusDetail = NSLocalizedString("Open Safari/Chrome/Edge/Arc, then try again.", comment: "")
            return
        }

        guard let ok = BrowserMonitor.checkAutomationAccess(for: browserType) else {
            automationStatus = .unknown
            automationStatusDetail = NSLocalizedString("Not available right now.", comment: "")
            return
        }

        if ok {
            automationStatus = .enabled
            automationStatusDetail = NSLocalizedString("All set. HiBar can read the current site when you're browsing.", comment: "")
        } else {
            automationStatus = .disabled
            automationStatusDetail = NSLocalizedString("Still works without it—HiBar will just track browser time as a whole.", comment: "")
        }
    }

    private func suggestedBrowserTypeForCheck() -> BrowserType {
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            let type = BrowserType.from(bundleId: front)
            if type != .unknown {
                return type
            }
        }

        let candidates: [BrowserType] = [.safari, .chrome, .edge, .arc]
        let runningBundleIds = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        for candidate in candidates {
            if runningBundleIds.contains(candidate.rawValue) {
                return candidate
            }
        }
        return .unknown
    }

    private func openScreenCaptureSettings() {
        openSystemSettings(urls: [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy"
        ])
    }

    private func openAutomationSettings() {
        openSystemSettings(urls: [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
            "x-apple.systempreferences:com.apple.preference.security?Privacy"
        ])
    }

    private func openSystemSettings(urls: [String]) {
        for s in urls {
            if let url = URL(string: s) {
                NSWorkspace.shared.open(url)
                return
            }
        }

        let appURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - General Settings View
struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    
    // Helper for formatting minutes
    private let timeOptions = [1, 2, 3, 5, 10, 15, 30, 45, 60]
    
    @State private var clearStartDate = Date().addingTimeInterval(-7 * 24 * 3600)
    @State private var clearEndDate = Date()
    @State private var showingClearConfirmation = false
    
    var body: some View {
        ///- SessionMonitor 在构造时会从 UserDefaults 读取并设置 idleThreshold 。
        /// - AppUsageTracker 初始化时直接用 SessionMonitor 当前值作为 UI 显示值。
        /// - 用户在设置页修改 usageTracker.idleThreshold 时，会立刻写回 SessionMonitor.shared.idleThreshold ，1 秒内生效。
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    
                    // Group 1: Lock Screen / Idle Detection
                    VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                        Text(NSLocalizedString("Stats & Display", comment: ""))
                            .settingsSectionTitle()
                        
                        VStack(alignment: .leading, spacing: 20) {
                            // Inactivity
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(NSLocalizedString("Inactivity:", comment: ""))
                                        .settingsLabel()
                                    
                                    Toggle("", isOn: Binding(
                                        get: { appState.usageTracker.idleThreshold > 0 },
                                        set: { if !$0 { appState.usageTracker.idleThreshold = 0 } else { appState.usageTracker.idleThreshold = 60 * 5 } }
                                    ))
                                    .labelsHidden()
                                    
                                    Picker("", selection: Binding(
                                        get: { Int(appState.usageTracker.idleThreshold / 60) },
                                        set: { appState.usageTracker.idleThreshold = Double($0 * 60) }
                                    )) {
                                        ForEach(timeOptions, id: \.self) { minute in
                                            Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                        }
                                    }
                                    .frame(width: 80)
                                    .labelsHidden()
                                    Text(NSLocalizedString("Stop tracking after idle", comment: ""))
                                        .font(.system(size: 13))
                                }
                                //在 General 设置页的“非活跃判定（Inactivity）”说明下方，增加了一个条件提示块：
                                //这样当未授予屏幕录制权限时：
                                // - isWindowTrackingDegraded == true ，General 设置页会出现一行带图标的提示，引导用户意识到当前是“简化模式（仅前台）”。
                                // - 一旦权限被授予并重新运行 app，则会回到完整的多窗口加权模式，提示自然消失。
                                Text(NSLocalizedString("Automatically pause recording when no mouse or keyboard activity is detected for the specified duration.", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.leading, Theme.labelWidth + 8)
                                
                                if appState.usageTracker.isWindowTrackingDegraded {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundColor(.orange)
                                        Text(NSLocalizedString("Window tracking is limited to the frontmost app because screen recording permission is not granted.", comment: ""))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.leading, Theme.labelWidth + 8)
                                }
                            }
                            
                            // Stats Display
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(NSLocalizedString("Stats Display:", comment: ""))
                                        .settingsLabel()
                                    
                                    Picker("", selection: $appState.todayAppsLimit) {
                                        ForEach([5, 10, 15, 20, 25, 30, 40, 50], id: \.self) { limit in
                                            Text("\(limit)").tag(limit)
                                        }
                                    }
                                    .frame(width: 80)
                                    .labelsHidden()
                                    Text(NSLocalizedString("Apps display limit", comment: ""))
                                        .font(.system(size: 13))
                                }
                                Text(NSLocalizedString("Control the number of applications shown in the daily activity list to keep the interface clean.", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.leading, Theme.labelWidth + 8)
                            }
                            
                            // Toggles
                            VStack(alignment: .leading, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Toggle(NSLocalizedString("Launch at Login", comment: ""), isOn: $appState.launchAtLogin)
                                    Text(NSLocalizedString("Start HiBar automatically when you log into your Mac.", comment: ""))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.leading, 20)
                                }
                                
                                VStack(alignment: .leading, spacing: 4) {
                                    Toggle(NSLocalizedString("Hide Idle Stats", comment: ""), isOn: $appState.hideIdleStats)
                                    Text(NSLocalizedString("Exclude idle time from the total duration and charts to focus on active work.", comment: ""))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.leading, 20)
                                }
                            }
                            .padding(.leading, Theme.labelWidth + 8)
                            .font(.system(size: 13))
                        }
                        .settingsCardStyle()
                    }
                    
                    // Group 2: Clear History Data
                    VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                        Text(NSLocalizedString("Clear History Data", comment: ""))
                            .settingsSectionTitle()
                        
                        VStack(alignment: .leading, spacing: 16) {
                            Text(NSLocalizedString("Permanently delete usage statistics for the selected time range. This action cannot be undone.", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            HStack {
                                DatePicker(NSLocalizedString("From:", comment: ""), selection: $clearStartDate, displayedComponents: .date)
                                    .labelsHidden()
                                
                                Text(NSLocalizedString("to", comment: ""))
                                    .foregroundColor(.secondary)
                                
                                DatePicker(NSLocalizedString("To:", comment: ""), selection: $clearEndDate, displayedComponents: .date)
                                    .labelsHidden()
                                
                                Spacer()
                                
                                Button(role: .destructive) {
                                    showingClearConfirmation = true
                                } label: {
                                    Text(NSLocalizedString("Clear Data", comment: ""))
                                }
                                .confirmationDialog(
                                    NSLocalizedString("Are you sure you want to clear history data?", comment: ""),
                                    isPresented: $showingClearConfirmation,
                                    titleVisibility: .visible
                                ) {
                                    Button(NSLocalizedString("Clear selected period", comment: ""), role: .destructive) {
                                        let startStr = AppUsageTracker.dateFormatter.string(from: clearStartDate)
                                        let endStr = AppUsageTracker.dateFormatter.string(from: clearEndDate)
                                        appState.usageTracker.clearHistoryData(from: startStr, to: endStr)
                                    }
                                    Button(NSLocalizedString("Cancel", comment: ""), role: .cancel) {}
                                } message: {
                                    Text(NSLocalizedString("This will delete all stats from \(AppUsageTracker.dateFormatter.string(from: clearStartDate)) to \(AppUsageTracker.dateFormatter.string(from: clearEndDate)).", comment: ""))
                                }
                            }
                        }
                        .settingsCardStyle()
                    }
                    // Group 3: About
                    VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                        Text(NSLocalizedString("About", comment: ""))
                            .settingsSectionTitle()
                        
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(NSLocalizedString("Version:", comment: ""))
                                    .settingsLabel()
                                Text("1.0.1.28")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .settingsCardStyle()
                    }
                }
                .padding(.horizontal, Theme.horizontalPadding)
                .padding(.vertical, Theme.verticalPadding)
            }
            
            // Recalculate History Button - Fixed at bottom
            VStack(spacing: 0) {
                Divider()
                HStack {
                    if appState.usageTracker.isRecalculating {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(NSLocalizedString("Updating history data...", comment: ""))
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    } else if let message = appState.usageTracker.recalculationStatusMessage {
                        Text(message)
                            .font(.subheadline)
                            .foregroundColor(.green)
                    } else if appState.usageTracker.isRecalculationNeeded {
                        Text(NSLocalizedString("New category rules available.", comment: ""))
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Button(action: {
                        appState.usageTracker.recalculateHistoryStats()
                    }) {
                        HStack(spacing: 6) {
                            if appState.usageTracker.isRecalculationNeeded && !appState.usageTracker.isRecalculating {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 8, height: 8)
                            }
                            Text(NSLocalizedString("Recalculate History", comment: ""))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled((!appState.usageTracker.isRecalculationNeeded && !appState.usageTracker.isRecalculating) || appState.usageTracker.isRecalculating)
                    .help(NSLocalizedString("Recalculate history stats based on current category rules.", comment: ""))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(Theme.backgroundColor.opacity(0.5))
            }
        }
        .background(Theme.backgroundColor)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(SettingsPage.general.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.general.icon)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        let appState = AppState()
        appState.currentText = "今天的目标"
        appState.detailText = "在这里可以预览 HiBar 的设置界面效果。"
        return SettingsView(appState: appState)
            .frame(width: Theme.minWindowWidth, height: Theme.minWindowHeight)
    }
}
