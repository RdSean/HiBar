import SwiftUI

struct TargetSettingsView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    @ObservedObject var appState: AppState
    
    @State private var hours: Int = 8
    @State private var minutes: Int = 0
    
    // Local state to avoid frequent AppStorage writes
    @State private var localCurrentText: String = ""
    @State private var localDetailText: String = ""
    
    init(usageTracker: AppUsageTracker, appState: AppState) {
        self.usageTracker = usageTracker
        self.appState = appState
        let totalMinutes = Int(usageTracker.dailyTargetDuration / 60)
        _hours = State(initialValue: totalMinutes / 60)
        _minutes = State(initialValue: totalMinutes % 60)
        
        // Initialize local state
        _localCurrentText = State(initialValue: appState.currentText)
        _localDetailText = State(initialValue: appState.detailText)
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                // section 1: Status Texts
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("Status Display", comment: ""))
                        .settingsSectionTitle()
                    
                    Text(NSLocalizedString("Configure the text displayed in the menu bar and details view.", comment: ""))
                        .settingsDescription()
                    
                    VStack(alignment: .leading, spacing: 15) {
                        HStack(alignment: .top) {
                            Text(NSLocalizedString("Menu Bar Text:", comment: ""))
                                .settingsLabel()
                                .padding(.top, 4)
                            TextField("", text: $localCurrentText)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .help(NSLocalizedString("The text shown in the menu bar.", comment: ""))
                        }
                        
                        HStack(alignment: .top) {
                            Text(NSLocalizedString("Detail Description:", comment: ""))
                                .settingsLabel()
                                .padding(.top, 4)
                            TextEditor(text: $localDetailText)
                                .frame(height: 80)
                                .padding(4)
                                .background(Color(NSColor.controlBackgroundColor))
                                .cornerRadius(6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2), lineWidth: 0.5))
                                .help(NSLocalizedString("Detailed description shown when hovering or in focus mode.", comment: ""))
                        }
                        
                        HStack {
                            Spacer()
                            Button(NSLocalizedString("Apply Status", comment: "")) {
                                appState.currentText = localCurrentText
                                appState.detailText = localDetailText
                            }
                            .buttonStyle(BorderedButtonStyle())
                            .disabled(localCurrentText == appState.currentText && localDetailText == appState.detailText)
                        }
                    }
                    .settingsCardStyle()
                }

                // section 2: Daily Target
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text(NSLocalizedString("Daily Target", comment: ""))
                        .settingsSectionTitle()
                    
                    Text(NSLocalizedString("Set your daily productive work target. This will be used to calculate your efficiency and display in the history graph.", comment: ""))
                        .settingsDescription()
                    
                    VStack(spacing: 20) {
                        HStack {
                            Text(NSLocalizedString("Daily Goal:", comment: ""))
                                .settingsLabel()
                            
                            HStack(spacing: 12) {
                                Stepper(value: $hours, in: 0...24) {
                                    Text("\(hours) \(NSLocalizedString("hours", comment: ""))")
                                        .font(.system(size: 13))
                                        .frame(width: 60)
                                }
                                
                                Stepper(value: $minutes, in: 0...59) {
                                    Text("\(minutes) \(NSLocalizedString("minutes", comment: ""))")
                                        .font(.system(size: 13))
                                        .frame(width: 70)
                                }
                            }
                            Spacer()
                        }
                        
                        HStack {
                            Spacer()
                            Button(NSLocalizedString("Update Target", comment: "")) {
                                usageTracker.dailyTargetDuration = Double((hours * 3600) + (minutes * 60))
                            }
                            .buttonStyle(BorderedButtonStyle())
                            .disabled(Double((hours * 3600) + (minutes * 60)) == usageTracker.dailyTargetDuration)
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
        .navigationTitle(SettingsPage.targetSettings.displayName)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Image(systemName: SettingsPage.targetSettings.icon)
                    .foregroundColor(.secondary)
            }
        }
    }
}
