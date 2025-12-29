import Foundation
import AppKit

enum ExclusionPolicy {
    case include          // 正常统计
    case hardExclude      // 绝对排除（如锁屏、登录窗口）
    case softExclude      // 软排除（如系统设置，可配置）
    case idleTrigger      // 触发空闲（如屏保）
    case preventIdle      // 防止空闲（如视频播放器）
}

class ExclusionManager {
    static let shared = ExclusionManager()
    
    // MARK: - Hard Exclusion List
    // 这些应用或进程绝对不应被计入用户的使用时间
    private let hardExclusionBundleIds: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.ScreenSaver.Engine",
        "com.apple.SecurityAgent",
        "com.apple.WindowManager",
        "com.apple.WindowServer",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.systemuiserver",
        "com.apple.Spotlight",
        "com.apple.TextInputSwitcher",
        "com.apple.overlay.center",
        "com.apple.ViewBridgeAuxiliary" // 系统内部辅助进程
    ]
    
    // MARK: - Soft Exclusion List
    // 默认不统计，但用户可能希望统计（未来可配置）
    private var softExclusionBundleIds: Set<String> = [
        "com.apple.finder", // Finder 很多时候只是背景
        "com.apple.systempreferences",
        "com.apple.SystemSettings",
        "com.apple.installer",
        "com.apple.ActivityMonitor"
    ]
    
    // MARK: - Idle Triggers
    // 这些应用出现意味着用户处于空闲或离开状态
    private let idleTriggerBundleIds: Set<String> = [
        "com.apple.ScreenSaver.Engine"
    ]
    
    // MARK: - Prevent Idle List
    // 这些应用处于前台时，即使没有输入也不应视为发呆（主要是视频播放器）
    private let preventIdleBundleIds: Set<String> = [
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.google.Chrome", // 浏览器需要更复杂的判断（如是否有音频输出），暂且加入作为示例，实际可能需要 BrowserMonitor 配合
        "com.apple.Safari",
        "org.mozilla.firefox"
    ]
    
    // 用户自定义的排除列表（预留）
    var userExclusionList: Set<String> = []
    
    private init() {}
    
    func evaluate(bundleId: String?, appName: String?) -> ExclusionPolicy {
        guard let bundleId = bundleId else { return .hardExclude } // 没有 BundleID 的通常是系统级底层窗口
        
        if idleTriggerBundleIds.contains(bundleId) {
            return .idleTrigger
        }
        
        if hardExclusionBundleIds.contains(bundleId) {
            return .hardExclude
        }
        
        if preventIdleBundleIds.contains(bundleId) {
            return .preventIdle
        }
        
        // 检查某些特定的系统应用，虽然不在 Hard List，但如果 ActivationPolicy 不是 Regular，也应该排除
        // 注意：这里只做静态检查，动态属性（如 ActivationPolicy）由 WindowMonitor 处理
        
        if softExclusionBundleIds.contains(bundleId) || userExclusionList.contains(bundleId) {
            return .softExclude
        }
        
        return .include
    }
    
    // 提供给外部修改软排除列表的接口
    func addSoftExclusion(_ bundleId: String) {
        softExclusionBundleIds.insert(bundleId)
    }
    
    func removeSoftExclusion(_ bundleId: String) {
        softExclusionBundleIds.remove(bundleId)
    }
}
