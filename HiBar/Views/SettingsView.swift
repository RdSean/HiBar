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
        .frame(minWidth: 700, minHeight: 500)
    }
}

// MARK: - General Settings View
struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    
    // Helper for formatting minutes
    private let timeOptions = [1, 2, 3, 5, 10, 15, 30, 45, 60]
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                
                // Group 1: Lock Screen / Idle Detection
                HStack(alignment: .top) {
                    Text(NSLocalizedString("Lock Screen:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        // Launch at Login (Moved here for better grouping or keep separate?) 
                        // Let's stick to the reference style mostly.
                        // Reference has "Lock Screen: [checkbox] after [picker] minutes"
                        
                        HStack {
                            Toggle("", isOn: Binding(
                                get: { appState.usageTracker.idleThreshold > 0 },
                                set: { if !$0 { appState.usageTracker.idleThreshold = 0 } else { appState.usageTracker.idleThreshold = 60 * 5 } }
                            ))
                            .labelsHidden()
                            
                            Text(NSLocalizedString("In Idle", comment: ""))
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
                            Text(NSLocalizedString("Stop tracking after", comment: ""))
                        }
                        
                        HStack {
                            Text(NSLocalizedString("Today's Apps Display Limit:", comment: ""))
                            Picker("", selection: $appState.todayAppsLimit) {
                                ForEach([5, 10, 15, 20, 25, 30, 40, 50], id: \.self) { limit in
                                    Text("\(limit)").tag(limit)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                        }
                        
                        Toggle(NSLocalizedString("Determine inactivity by detecting cursor movement", comment: ""), isOn: $appState.monitorCursorMovement)
                        Toggle(NSLocalizedString("Lock screen immediately after display sleep", comment: ""), isOn: $appState.stopOnDisplaySleep)
                        Toggle(NSLocalizedString("Allow display sleep while screen is locked", comment: ""), isOn: $appState.allowDisplaySleepWhileLocked)
                        
                        // Launch at Login integration
                        Divider().padding(.vertical, 4)
                        Toggle(NSLocalizedString("Launch at Login", comment: ""), isOn: $appState.launchAtLogin)
                    }
                }
                
                // Group 2: Cursor
                HStack(alignment: .top) {
                    Text(NSLocalizedString("Cursor:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Toggle("", isOn: $appState.simulateCursorMovement)
                                .labelsHidden()
                            
                            Text(NSLocalizedString("Move cursor interval is", comment: ""))
                            Picker("", selection: $appState.cursorMoveInterval) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                        }
                        
                        HStack {
                            Text(NSLocalizedString("In Idle", comment: ""))
                                .foregroundColor(.secondary) // Indent logic visual
                                .padding(.leading, 24)
                            Picker("", selection: $appState.startCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Start moving after", comment: ""))
                        }
                        
                        VStack(alignment: .leading) {
                            Text(NSLocalizedString("Cursor move speed:", comment: ""))
                            HStack {
                                Text(NSLocalizedString("Fast", comment: ""))
                                Slider(value: $appState.cursorMoveSpeed, in: 0...1)
                                    .frame(width: 150)
                                Text(NSLocalizedString("Slow", comment: ""))
                            }
                            Text(NSLocalizedString("Slower movement will slightly increase CPU usage", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.leading, 24)
                        
                        HStack {
                            Toggle("", isOn: $appState.stopCursorMoveEnabled)
                                .labelsHidden()
                            
                            Text(NSLocalizedString("In Idle", comment: ""))
                            Picker("", selection: $appState.stopCursorMoveAfter) {
                                ForEach(timeOptions, id: \.self) { minute in
                                    Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(minute))).tag(minute)
                                }
                            }
                            .frame(width: 80)
                            .labelsHidden()
                            Text(NSLocalizedString("Stop moving cursor after", comment: ""))
                        }
                    }
                }
                
                // Group 3: User Switching
                HStack(alignment: .top) {
                    Text(NSLocalizedString("Fast User Switching:", comment: ""))
                        .frame(width: 80, alignment: .trailing)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(NSLocalizedString("End session when switching users", comment: ""), isOn: $appState.fastUserSwitchingEndsSession)
                        Toggle(NSLocalizedString("Hide Idle Stats", comment: ""), isOn: $appState.hideIdleStats)
                    }
                }
                
                Spacer()
                
                HStack {
                    Spacer()
                    Button(action: {}) {
                        Image(systemName: "questionmark.circle")
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(40)
        }
        .background(Color(NSColor.windowBackgroundColor))
        .navigationTitle(NSLocalizedString("General", comment: ""))
    }
}


