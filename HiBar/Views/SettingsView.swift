import SwiftUI

// MARK: - Navigation Enum
enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case targetSettings = "Target Settings"
    case appRules = "App Rules"
    case webRules = "Web Rules"
    
    var id: String { rawValue }
    
    var displayName: String {
        return NSLocalizedString(self.rawValue, comment: "")
    }
    
    var icon: String {
        switch self {
        case .general: return "gear"
        case .targetSettings: return "target"
        case .appRules: return "square.grid.2x2"
        case .webRules: return "globe"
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
                        NavigationLink(value: SettingsPage.targetSettings) {
                            Label(SettingsPage.targetSettings.displayName, systemImage: SettingsPage.targetSettings.icon)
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
                }
                .listStyle(SidebarListStyle())
            .frame(minWidth: 200)
        } detail: {
            // Detail View
            if let page = selectedPage {
                switch page {
                case .general: GeneralSettingsView(appState: appState)
                case .targetSettings: TargetSettingsView(usageTracker: appState.usageTracker, appState: appState)
                case .appRules: AppRulesSettingsView(appState: appState)
                case .webRules: WebRulesSettingsView(webCategorizer: appState.webCategorizer)
                }
            } else {
                Text("Select a setting")
                    .foregroundColor(.secondary)
            }
        }
        .frame(minWidth: Theme.minWindowWidth, minHeight: Theme.minWindowHeight)
    }
}

// MARK: - General Settings View
struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    
    // Helper for formatting minutes
    private let timeOptions = [1, 2, 3, 5, 10, 15, 30, 45, 60]
    
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    
                    // Group 1: Lock Screen / Idle Detection
                    VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                        Text(NSLocalizedString("Data Collection Strategy", comment: ""))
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
                                Text(NSLocalizedString("Automatically pause recording when no mouse or keyboard activity is detected for the specified duration.", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .padding(.leading, Theme.labelWidth + 8)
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



