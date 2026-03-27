import SwiftUI
import Combine
import ServiceManagement


class AppState: ObservableObject {
    @Published var usageTracker = AppUsageTracker()
    @Published var agentStatusStore = AgentStatusStore()
    var webCategorizer: WebCategorizer { usageTracker.webCategorizer } // Proxy accessor
    
    // Audio Manager
    let audioManager = AudioManager.shared
    
    private var trackerCancellable: AnyCancellable?
    private var webRulesCancellable: AnyCancellable?
    private var agentStatusCancellable: AnyCancellable?
    
    @AppStorage("currentText") var currentText: String = "HiBar Focus"
    @AppStorage("detailText") var detailText: String = "Hover me to see more details about your current task."
    @AppStorage("launchAtLogin") var launchAtLogin: Bool = false {
        didSet {
            updateLaunchAtLogin(launchAtLogin)
        }
    }
    
    @AppStorage("fastUserSwitchingEndsSession") var fastUserSwitchingEndsSession: Bool = false
    
    // Today's Apps list limit
    @AppStorage("todayAppsLimit") var todayAppsLimit: Int = 15
    @AppStorage("hideIdleStats") var hideIdleStats: Bool = false
    
    // Dot Device Settings
    @AppStorage("dotDeviceId") var dotDeviceId: String = "48F6EE57A2F0"
    @AppStorage("dotApiKey") var dotApiKey: String = "dot_app_hDcBixjOyzUeLxFdKJmSoGhUpsBdJnrumcCuCigejKfpYftNRWMgsMIOwRNreBEO"
    @AppStorage("dotDailyPushInterval") var dotDailyPushInterval: Double = 30 * 60 // 30 minutes in seconds
    @AppStorage("dotContributionPushInterval") var dotContributionPushInterval: Double = 4 * 3600 // 4 hours in seconds
    
    init() {
        // Bridge usageTracker updates to AppState
        trackerCancellable = usageTracker.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        
        // Bridge webCategorizer updates to AppState (for settings UI updates)
        webRulesCancellable = usageTracker.webCategorizer.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }

        agentStatusCancellable = agentStatusStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        
        // Ensure launch at login state is in sync on startup
        updateLaunchAtLogin(launchAtLogin)
    }
    
    private func updateLaunchAtLogin(_ enabled: Bool) {
        // SMAppService requires the app to be signed and usually in /Applications to work correctly.
        // In DEBUG builds, this will often fail with "Operation not permitted", so we skip it to avoid error noise.
        #if DEBUG
        print("DEBUG: Skipping SMAppService registration (Launch at Login). This requires a signed release build.")
        return
        #else
        let service = SMAppService.mainApp
        // Note: We don't try? service.register() unconditionally first because that might be redundant/slow
        
        if enabled {
            if service.status != .enabled {
                do {
                    try service.register()
                } catch {
                    print("Failed to register launch service: \(error)")
                }
            }
        } else {
            if service.status == .enabled {
                service.unregister { error in
                    if let error = error {
                        print("Failed to unregister launch service: \(error)")
                    }
                }
            }
        }
        #endif
    }
}
