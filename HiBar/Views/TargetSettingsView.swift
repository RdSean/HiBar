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
            VStack(alignment: .leading, spacing: 24) {
                // section 1: Status Texts
                VStack(alignment: .leading, spacing: 12) {
                    Text(NSLocalizedString("Status Display", comment: ""))
                        .font(.title2)
                        .bold()
                    
                    Text(NSLocalizedString("Configure the text displayed in the menu bar and details view.", comment: ""))
                        .font(.body)
                        .foregroundColor(.secondary)
                    
                    VStack(alignment: .leading, spacing: 15) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(NSLocalizedString("Menu Bar Text:", comment: ""))
                                .font(.headline)
                            TextField("", text: $localCurrentText)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .help(NSLocalizedString("The text shown in the menu bar.", comment: ""))
                        }
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text(NSLocalizedString("Detail Description:", comment: ""))
                                .font(.headline)
                            TextEditor(text: $localDetailText)
                                .frame(height: 80)
                                .padding(4)
                                .background(Color(NSColor.controlBackgroundColor))
                                .cornerRadius(6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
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
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.1), lineWidth: 1))
                }

                Divider()

                // section 2: Daily Target
                VStack(alignment: .leading, spacing: 12) {
                    Text(NSLocalizedString("Daily Target", comment: ""))
                        .font(.title2)
                        .bold()
                    
                    Text(NSLocalizedString("Set your daily productive work target. This will be used to calculate your efficiency and display in the history graph.", comment: ""))
                        .font(.body)
                        .foregroundColor(.secondary)
                    
                    VStack(spacing: 20) {
                        HStack {
                            Text(NSLocalizedString("Daily Goal:", comment: ""))
                                .frame(width: 100, alignment: .trailing)
                            
                            HStack(spacing: 10) {
                                Stepper(value: $hours, in: 0...24) {
                                    Text("\(hours) \(NSLocalizedString("hours", comment: ""))")
                                        .frame(width: 60)
                                }
                                
                                Stepper(value: $minutes, in: 0...59) {
                                    Text("\(minutes) \(NSLocalizedString("minutes", comment: ""))")
                                        .frame(width: 70)
                                }
                            }
                        }
                        
                        HStack {
                            Spacer()
                            Button(NSLocalizedString("Apply Goal", comment: "")) {
                                usageTracker.dailyTargetDuration = TimeInterval((hours * 3600) + (minutes * 60))
                            }
                            .buttonStyle(BorderedButtonStyle())
                        }
                    }
                    .padding()
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.1), lineWidth: 1))
                }
                
                Spacer()
            }
            .padding(30)
        }
    }
}
