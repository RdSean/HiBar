import Foundation
import AppKit
import SwiftUI

class AppIconUtils {
    static func getAppIcon(bundleId: String?, appName: String, category: AppCategory) -> NSImage {
        // 1. Handle special case: Idle
        if category == .idle {
            if let icon = NSImage(systemSymbolName: category.iconName, accessibilityDescription: nil) {
                return icon
            }
        }

        // 2. Prioritize fetching icon via bundleId
        if let bid = bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        
        // 3. Fallback: Generic application icon
        return NSWorkspace.shared.icon(for: .application)
    }
}
