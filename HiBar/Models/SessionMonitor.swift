import Foundation
import AppKit
import Combine
import CoreGraphics

enum SessionState: String, CustomStringConvertible {
    case active = "Active"
    case idle = "Idle"
    case locked = "Locked"
    case sleeping = "Sleeping"
    
    var description: String { rawValue }
}

class SessionMonitor: ObservableObject {
    static let shared = SessionMonitor()
    
    @Published private(set) var state: SessionState = .active
    @Published private(set) var lastActivityTime: Date = Date()
    
    // 配置：多少秒无操作视为 Idle
    var idleThreshold: TimeInterval = 300 {
        didSet {
            UserDefaults.standard.set(idleThreshold, forKey: "idleThreshold")
        }
    }
    
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    
    // 锁屏通知名称
    private let screenIsLocked = Notification.Name("com.apple.screenIsLocked")
    private let screenIsUnlocked = Notification.Name("com.apple.screenIsUnlocked")
    
    private init() {
        // 加载配置
        let savedThreshold = UserDefaults.standard.double(forKey: "idleThreshold")
        if savedThreshold > 0 {
            self.idleThreshold = savedThreshold
        }
        
        setupNotifications()
        startMonitoring()
    }
    
    private func setupNotifications() {
        let distCenter = DistributedNotificationCenter.default()
        let wsCenter = NSWorkspace.shared.notificationCenter
        
        // 监听锁屏/解锁 (使用 DistributedNotificationCenter)
        distCenter.addObserver(self, selector: #selector(handleScreenLocked), name: screenIsLocked, object: nil)
        distCenter.addObserver(self, selector: #selector(handleScreenUnlocked), name: screenIsUnlocked, object: nil)
        
        // 监听系统休眠/唤醒 (使用 NSWorkspace)
        wsCenter.addObserver(self, selector: #selector(handleSystemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        wsCenter.addObserver(self, selector: #selector(handleSystemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
        
        // 监听用户切换
        wsCenter.addObserver(self, selector: #selector(handleSessionDidResignActive), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wsCenter.addObserver(self, selector: #selector(handleSessionDidBecomeActive), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    }
    
    private func startMonitoring() {
        // 每秒检查一次 Idle 状态
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkIdleState()
        }
    }
    
    private func checkIdleState() {
        // 如果当前已经是 Locked 或 Sleeping，不需要检查 Idle
        guard state != .locked && state != .sleeping else { return }
        
        let idleTime = getSystemIdleTime()
        
        if idleTime >= idleThreshold {
            if state != .idle {
                transition(to: .idle)
            }
        } else {
            if state == .idle {
                transition(to: .active)
            }
        }
        
        // 更新最后活跃时间 (如果是 Active 状态)
        if state == .active {
            lastActivityTime = Date()
        }
    }
    
    private func transition(to newState: SessionState) {
        guard state != newState else { return }
        print("[SessionMonitor] Transition: \(state) -> \(newState)")
        state = newState
    }
    
    /// 获取系统空闲时间（鼠标键盘无操作时间）
    func getSystemIdleTime() -> TimeInterval {
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }
    
    // MARK: - Notification Handlers
    
    @objc private func handleScreenLocked() {
        transition(to: .locked)
    }
    
    @objc private func handleScreenUnlocked() {
        // 解锁后，先检查一下是否立刻处于 Idle（不太可能），通常转为 Active
        // checkIdleState 会在下一秒修正，这里直接设为 Active 比较符合直觉
        transition(to: .active)
    }
    
    @objc private func handleSystemWillSleep() {
        transition(to: .sleeping)
    }
    
    @objc private func handleSystemDidWake() {
        // 唤醒后，可能还处于锁屏状态，或者直接进入 Active
        // 简单起见，先设为 Active，如果还锁屏，系统会发锁屏通知覆盖（或者已经发了）
        // 更好的做法是检查屏幕状态，但 API 有限。
        // 通常唤醒后是 Locked，直到用户输入密码。
        // 这里我们保守一点，设为 Active，等待 checkIdleState 或其他通知修正
        transition(to: .active)
    }
    
    @objc private func handleSessionDidResignActive() {
        // 快速用户切换：当前用户 Session 不再活跃
        transition(to: .locked) // 视为 Locked
    }
    
    @objc private func handleSessionDidBecomeActive() {
        transition(to: .active)
    }
    
    deinit {
        timer?.invalidate()
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
