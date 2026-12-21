import Foundation
import AppKit
import SwiftUI

class AppIconUtils {
    private static let iconCache = NSCache<NSString, NSImage>()
    private static let fallbackAppIcon: NSImage = NSWorkspace.shared.icon(for: .application)

    static func getAppIcon(bundleId: String?, appName: String, category: AppCategory) -> NSImage {
        // 1. Handle special case: Idle
        if category == .idle {
            let key = "sym:\(category.iconName)" as NSString
            if let cached = iconCache.object(forKey: key) { return cached }
            if let icon = NSImage(systemSymbolName: category.iconName, accessibilityDescription: nil) {
                iconCache.setObject(icon, forKey: key)
                return icon
            }
        }

        // 2. Prioritize fetching icon via bundleId (cached)
        if let bid = bundleId, !bid.isEmpty {
            let key = "bid:\(bid)" as NSString
            if let cached = iconCache.object(forKey: key) { return cached }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                iconCache.setObject(icon, forKey: key)
                return icon
            }
        }

        // 3. Fallback: Generic application icon
        return fallbackAppIcon
    }
}
