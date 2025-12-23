import SwiftUI
import Combine
import ServiceManagement


class AppState: ObservableObject {
    @Published var usageTracker = AppUsageTracker()
    var webCategorizer: WebCategorizer { usageTracker.webCategorizer } // Proxy accessor
    
    private var trackerCancellable: AnyCancellable?
    private var webRulesCancellable: AnyCancellable?
    
    @AppStorage("currentText") var currentText: String = "HiBar Focus"
    @AppStorage("detailText") var detailText: String = "Hover me to see more details about your current task."
    @AppStorage("launchAtLogin") var launchAtLogin: Bool = false {
        didSet {
            updateLaunchAtLogin(launchAtLogin)
        }
    }
    
    init() {
        // Bridge usageTracker updates to AppState
        trackerCancellable = usageTracker.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        
        // Bridge webCategorizer updates to AppState (for settings UI updates)
        webRulesCancellable = usageTracker.webCategorizer.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        
        // Ensure launch at login state is in sync on startup
        updateLaunchAtLogin(launchAtLogin)
    }
    
    private func updateLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        try? service.register() // We don't necessarily want to register/unregister every time if it's already in sync, but SMAppService is idempotent for status.
        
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
    }
}
