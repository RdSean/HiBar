import Foundation
import AppKit

// 定义浏览器类型
enum BrowserType: String {
    case safari = "com.apple.Safari"
    case chrome = "com.google.Chrome"
    case edge = "com.microsoft.edgemac"
    case arc = "company.thebrowser.Browser"
    case unknown
    
    static func from(bundleId: String) -> BrowserType {
        if bundleId == BrowserType.safari.rawValue { return .safari }
        if bundleId == BrowserType.chrome.rawValue { return .chrome }
        if bundleId == BrowserType.edge.rawValue { return .edge }
        if bundleId == BrowserType.arc.rawValue { return .arc }
        return .unknown
    }
}

class BrowserMonitor {
    
    // 获取当前浏览器活跃标签页的 URL
    // 注意：需要 Automation 权限（通过 AppleScript）
    static func getActiveURL(for browser: BrowserType) -> String? {
        let scriptSource: String
        
        switch browser {
        case .safari:
            scriptSource = """
            tell application "Safari"
                if (count of windows) > 0 then
                    return URL of current tab of front window
                end if
            end tell
            """
        case .chrome:
            scriptSource = """
            tell application "Google Chrome"
                if (count of windows) > 0 then
                    return URL of active tab of front window
                end if
            end tell
            """
        case .edge:
            scriptSource = """
            tell application "Microsoft Edge"
                if (count of windows) > 0 then
                    return URL of active tab of front window
                end if
            end tell
            """
        case .arc:
             scriptSource = """
             tell application "Arc"
                 if (count of windows) > 0 then
                     return URL of active tab of front window
                 end if
             end tell
             """
        case .unknown:
            return nil
        }
        
        var error: NSDictionary?
        if let scriptObject = NSAppleScript(source: scriptSource) {
            let output = scriptObject.executeAndReturnError(&error)
            if let _ = error {
                // print("AppleScript Error: \(err)") // 暂不打印，避免日志刷屏
                return nil
            }
            return output.stringValue
        }
        return nil
    }

    static func checkAutomationAccess(for browser: BrowserType) -> Bool? {
        guard browser != .unknown else { return nil }
        let runningBundleIds = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        guard runningBundleIds.contains(browser.rawValue) else { return nil }

        let scriptSource = """
        tell application id "\(browser.rawValue)"
            return 1
        end tell
        """

        var error: NSDictionary?
        guard let scriptObject = NSAppleScript(source: scriptSource) else { return nil }
        _ = scriptObject.executeAndReturnError(&error)

        if let error = error {
            if let errorNumber = error[NSAppleScript.errorNumber] as? Int, errorNumber == -1743 {
                return false
            }
            return nil
        }

        return true
    }
}
