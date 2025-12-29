import Foundation
import AppKit
import CoreGraphics

class ActivityMonitor {
    static let shared = ActivityMonitor()
    
    // 权重配置
    struct Weights {
        static let keyboardFocus: Double = 2.0  // 拥有键盘焦点的应用
        static let mouseHover: Double = 1.5     // 鼠标悬停的应用
        static let visible: Double = 0.5        // 仅仅可见的应用
        static let inputActiveBonus: Double = 1.0 // 如果最近有输入，额外加分
    }
    
    private init() {}
    
    /// 获取当前鼠标位置 (CG Coordinates: Top-Left Origin)
    func getMouseLocation() -> CGPoint? {
        return CGEvent(source: nil)?.location
    }
    
    /// 检查最近是否有输入活动 (例如 5秒内)
    /// - Parameter threshold: 时间阈值
    /// - Returns: 是否活跃
    func isInputActive(threshold: TimeInterval = 5.0) -> Bool {
        let idleTime = SessionMonitor.shared.getSystemIdleTime()
        return idleTime < threshold
    }
    
    /// 计算应用的基础权重
    /// - Parameters:
    ///   - isFrontmost: 是否是前台应用 (拥有键盘焦点)
    ///   - isMouseOver: 鼠标是否悬停
    ///   - isVisible: 是否可见
    ///   - recentInput: 最近是否有输入
    /// - Returns: 权重值
    func calculateWeight(isFrontmost: Bool, isMouseOver: Bool, isVisible: Bool, recentInput: Bool) -> Double {
        var weight: Double = 0.0
        
        if isFrontmost {
            weight = Weights.keyboardFocus
            if recentInput {
                weight += Weights.inputActiveBonus
            }
        } else if isMouseOver {
            weight = Weights.mouseHover
            // 鼠标悬停且有输入(滚动/移动)，通常意味着在浏览
            if recentInput {
                weight += 0.5 
            }
        } else if isVisible {
            weight = Weights.visible
        }
        
        return weight
    }
}
