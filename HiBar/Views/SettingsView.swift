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
                            Label(SettingsPage.general.displayName, systemImage: SettingsPage.general.icon)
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
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                
                // Group 1: Lock Screen / Idle Detection
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("Monitoring & Privacy", comment: ""))
                        .settingsSectionTitle()
                    
                    VStack(alignment: .leading, spacing: 12) {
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
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(NSLocalizedString("Determine inactivity by detecting cursor movement", comment: ""), isOn: $appState.monitorCursorMovement)
                            Toggle(NSLocalizedString("Lock screen immediately after display sleep", comment: ""), isOn: $appState.stopOnDisplaySleep)
                            Toggle(NSLocalizedString("Allow display sleep while screen is locked", comment: ""), isOn: $appState.allowDisplaySleepWhileLocked)
                            Toggle(NSLocalizedString("Launch at Login", comment: ""), isOn: $appState.launchAtLogin)
                            Toggle(NSLocalizedString("Hide Idle Stats", comment: ""), isOn: $appState.hideIdleStats)
                        }
                        .padding(.leading, Theme.labelWidth + 8)
                        .font(.system(size: 13))
                    }
                    .settingsCardStyle()
                }
                
                // Group 2: Cursor Simulation
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("Cursor Simulation", comment: ""))
                        .settingsSectionTitle()
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(NSLocalizedString("Simulation:", comment: ""))
                                .settingsLabel()
                            
                            Toggle("", isOn: $appState.simulateCursorMovement)
                                .labelsHidden()
                            
                            Picker("", selection: $appState.cursorMoveInterval) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Move interval", comment: ""))
                                .font(.system(size: 13))
                        }
                        
                        HStack {
                            Text(NSLocalizedString("Activation:", comment: ""))
                                .settingsLabel()
                            
                            Picker("", selection: $appState.startCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Start moving after idle", comment: ""))
                                .font(.system(size: 13))
                        }
                        
                        HStack(alignment: .top) {
                            Text(NSLocalizedString("Speed:", comment: ""))
                                .settingsLabel()
                                .padding(.top, 4)
                            
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(NSLocalizedString("Fast", comment: ""))
                                        .font(.system(size: 11))
                                    Slider(value: $appState.cursorMoveSpeed, in: 0...1)
                                        .frame(width: 150)
                                    Text(NSLocalizedString("Slow", comment: ""))
                                        .font(.system(size: 11))
                                }
                                Text(NSLocalizedString("Slower movement will slightly increase CPU usage", comment: ""))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        HStack {
                            Text(NSLocalizedString("Auto Stop:", comment: ""))
                                .settingsLabel()
                            
                            Toggle("", isOn: $appState.stopCursorMoveEnabled)
                                .labelsHidden()
                            
                            Picker("", selection: $appState.stopCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Stop after idle", comment: ""))
                                .font(.system(size: 13))
                        }
                    }
                    .settingsCardStyle()
                }
            }
            .padding(.horizontal, Theme.horizontalPadding)
            .padding(.vertical, Theme.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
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



