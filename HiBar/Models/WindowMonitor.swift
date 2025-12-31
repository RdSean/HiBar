import Foundation
import AppKit
import CoreGraphics

struct WindowInfo: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let bundleId: String? // Added bundleId
    let ownerName: String
    let frame: CGRect // Top-Left Origin (CG Coordinates)
    let layer: Int
    let isOnScreen: Bool
    let activationPolicy: NSApplication.ActivationPolicy
    
    // 辅助属性
    var area: CGFloat { frame.width * frame.height }
}

class WindowMonitor {
    static let shared = WindowMonitor()

    var minWindowAreaRatio: CGFloat = 0.05 {
        didSet {
            let clamped = max(0.001, min(minWindowAreaRatio, 0.5))
            if clamped != minWindowAreaRatio {
                minWindowAreaRatio = clamped
                return
            }
        }
    }
    
    // 窗口层级过滤：通常应用窗口在 Layer 0
    // Dock 是 20, MenuBar 是 24, 屏保是 1000+
    // 我们只关心普通应用层级附近的窗口
    private let targetWindowLayers: Set<Int> = [0]
    
    private init() {}
    
    /// 获取当前鼠标位置 (CG Coordinates)
    func getMouseLocation() -> CGPoint? {
        return CGEvent(source: nil)?.location
    }
    
    /// 获取当前所有可见的、符合条件的应用窗口
    func getVisibleWindows() -> [WindowInfo] {
        // 1. 获取屏幕信息 (CG Coordinates)
        let screens = getScreenBounds()
        let referenceArea = screens.map { $0.width * $0.height }.max() ?? 0
        let minWindowArea = referenceArea * minWindowAreaRatio
        
        // 2. 获取所有窗口信息
        // option: .optionOnScreenOnly 排除最小化和隐藏的窗口
        // option: .excludeDesktopElements 排除桌面图标等
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowListInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        
        var visibleWindows: [WindowInfo] = []
        
        for info in windowListInfo {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  targetWindowLayers.contains(layer), // 只保留普通应用层级
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let ownerName = info[kCGWindowOwnerName as String] as? String,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else {
                continue
            }
            
            let runningApp = NSRunningApplication(processIdentifier: pid)
            let bundleId = runningApp?.bundleIdentifier
            let activationPolicy = runningApp?.activationPolicy ?? .prohibited
            
            // 排除太小的窗口
            if frame.width * frame.height < minWindowArea {
                continue
            }
            
            // 排除透明度极低的窗口 (可选，kCGWindowAlpha)
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha < 0.1 {
                continue
            }
            
            // 3. 多屏可见性检查
            // 检查窗口 Frame 是否与任意屏幕有交集
            let isOnScreen = screens.contains { screenRect in
                frame.intersects(screenRect)
            }
            
            if isOnScreen {
                let window = WindowInfo(
                    id: id,
                    pid: pid,
                    bundleId: bundleId,
                    ownerName: ownerName,
                    frame: frame,
                    layer: layer,
                    isOnScreen: true,
                    activationPolicy: activationPolicy
                )
                visibleWindows.append(window)
            }
        }
        
        return visibleWindows
    }

    func isScreenCaptureAuthorized() -> Bool {
        if #available(macOS 10.15, *) {
            return CGPreflightScreenCaptureAccess()
        } else {
            return true
        }
    }
    
    func requestScreenCaptureAccessIfNeeded() -> Bool {
        if #available(macOS 10.15, *) {
            if CGPreflightScreenCaptureAccess() {
                return true
            }
            return CGRequestScreenCaptureAccess()
        } else {
            return true
        }
    }
    
    /// 获取所有屏幕的 Bounds (CG Coordinates: Top-Left Origin)
    private func getScreenBounds() -> [CGRect] {
        var screenRects: [CGRect] = []
        
        // 使用 CoreGraphics 获取显示器列表
        var displayCount: UInt32 = 0
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: 16)
        
        let result = CGGetActiveDisplayList(UInt32(activeDisplays.count), &activeDisplays, &displayCount)
        
        if result == .success {
            for i in 0..<Int(displayCount) {
                let displayID = activeDisplays[i]
                let bounds = CGDisplayBounds(displayID)
                screenRects.append(bounds)
            }
        }
        
        return screenRects
    }
}
