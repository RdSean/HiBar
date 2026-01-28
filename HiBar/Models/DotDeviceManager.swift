import Foundation
import SwiftUI
import Combine

class DotDeviceManager: ObservableObject {
    private var appState: AppState?
    private var cancellables = Set<AnyCancellable>()
    
    // 配置快照：用于检测配置是否真的变化了，避免无意义的 Timer 重置
    private var currentDeviceId: String = ""
    private var currentApiKey: String = ""
    private var currentDailyInterval: Double = 0
    private var currentContributionInterval: Double = 0
    
    // 防抖用的 DispatchWorkItem
    private var configChangeWorkItem: DispatchWorkItem?
    
    // Timers
    private var dailyStatsTimer: Timer?
    private var contributionTimer: Timer?
    
    // 是否已经执行过初始推送
    private var hasPerformedInitialPush: Bool = false
    
    // Last pushed images
    @Published var lastPushedImage: NSImage?
    
    // File paths
    private var imagesDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("DotImages")
    }
    
    init() {
        print("[DotManager] Initialized")
        loadLastPushedImage()
    }
    
    func configure(with state: AppState) {
        self.appState = state
        
        // 监听设置变化，使用防抖机制避免频繁重启 Timer
        state.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleConfigCheck()
            }
            .store(in: &cancellables)
        
        // 初始启动：立即检查并启动 Timer
        checkAndRestartTimersIfNeeded(performInitialPush: true)
        
        print("[DotManager] Configured with AppState")
    }
    
    /// 使用防抖机制延迟检查配置变化
    private func scheduleConfigCheck() {
        // 取消之前的检查任务
        configChangeWorkItem?.cancel()
        
        // 创建新的延迟检查任务（防抖 2 秒）
        let workItem = DispatchWorkItem { [weak self] in
            self?.checkAndRestartTimersIfNeeded(performInitialPush: false)
        }
        configChangeWorkItem = workItem
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: workItem)
    }
    
    /// 检查配置是否变化，只有真正变化时才重启 Timer
    private func checkAndRestartTimersIfNeeded(performInitialPush: Bool) {
        guard let state = appState else { return }
        
        let deviceId = state.dotDeviceId
        let apiKey = state.dotApiKey
        let dailyInterval = state.dotDailyPushInterval
        let contributionInterval = state.dotContributionPushInterval
        
        // 检查配置是否真的发生了变化
        let configChanged = deviceId != currentDeviceId ||
                           apiKey != currentApiKey ||
                           dailyInterval != currentDailyInterval ||
                           contributionInterval != currentContributionInterval
        
        guard configChanged else {
            print("[DotManager] Config unchanged, skipping timer restart")
            return
        }
        
        // 更新配置快照
        currentDeviceId = deviceId
        currentApiKey = apiKey
        currentDailyInterval = dailyInterval
        currentContributionInterval = contributionInterval
        
        // 重启 Timer
        startTimers(performInitialPush: performInitialPush)
    }
    
    public func startTimers(performInitialPush: Bool) {
        stopTimers()
        
        guard !currentDeviceId.isEmpty, !currentApiKey.isEmpty else {
            print("[DotManager] Skip starting timers: Missing config")
            return
        }
        
        print("[DotManager] Starting timers (Daily: \(currentDailyInterval)s, Contribution: \(currentContributionInterval)s)...")
        
        // Schedule timers
        dailyStatsTimer = Timer.scheduledTimer(withTimeInterval: currentDailyInterval, repeats: true) { [weak self] _ in
            self?.pushDailyStats()
        }
        
        contributionTimer = Timer.scheduledTimer(withTimeInterval: currentContributionInterval, repeats: true) { [weak self] _ in
            self?.pushContributionGraph()
        }
        
        // 启动时立即执行一次推送（仅首次启动或用户手动配置时）
        if performInitialPush && !hasPerformedInitialPush {
            hasPerformedInitialPush = true
            print("[DotManager] Performing initial push...")
            // 延迟 5 秒执行，给数据加载一些时间
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                self?.pushDailyStats()
                self?.pushContributionGraph()
            }
        }
    }
    
    func stopTimers() {
        dailyStatsTimer?.invalidate()
        dailyStatsTimer = nil
        contributionTimer?.invalidate()
        contributionTimer = nil
    }
    
    // MARK: - Push Logic
    
    func pushDailyStats() {
        guard let state = appState else { return }
        let tracker = state.usageTracker
        
        let dailyStats = tracker.dailyStats
        let totalDuration = dailyStats.values.reduce(0) { $0 + $1.durationInSeconds }
        let switchCount = tracker.totalSwitches
        
        // Get Top 3 apps
        let topApps = dailyStats
            .sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
            .prefix(3)
            .map { (name: $0.key, duration: $0.value.durationInSeconds) }
        
        print("[DotManager] Preparing Daily Stats: \(totalDuration)s, Top Apps: \(topApps.map { $0.name }.joined(separator: ", "))")
        
        let view = DotDailyStatsView(durationInSeconds: totalDuration, switchCount: switchCount, topApps: topApps)
        
        Task { @MainActor in
            if let base64 = renderViewToBase64(view) {
                // Save image for preview
                if let nsImage = renderViewToImage(view) {
                    saveImage(nsImage, name: "last_pushed.png")
                    self.lastPushedImage = nsImage
                }
                uploadImage(base64: base64, type: "Daily Stats")
            } else {
                print("[DotManager] Failed to render Daily Stats")
            }
        }
    }
    
    func pushContributionGraph() {
        guard let state = appState else { return }
        let tracker = state.usageTracker
        
        print("[DotManager] Preparing Contribution Graph")
        
        var dataDict: [String: DailySummary] = [:]
        for summary in tracker.historyUsageStats {
            dataDict[summary.date] = summary
        }
        
        let view = DotContributionGraphView(data: dataDict)
        
        Task { @MainActor in
            if let base64 = renderViewToBase64(view) {
                // Save image for preview
                if let nsImage = renderViewToImage(view) {
                    saveImage(nsImage, name: "last_pushed.png")
                    self.lastPushedImage = nsImage
                }
                uploadImage(base64: base64, type: "Contribution Graph")
            } else {
                print("[DotManager] Failed to render Contribution Graph")
            }
        }
    }
    
    // MARK: - Rendering
    
    @MainActor
    private func renderViewToImage<V: View>(_ view: V) -> NSImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        return renderer.nsImage
    }
    
    @MainActor
    private func renderViewToBase64<V: View>(_ view: V) -> String? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0 
        
        guard let nsImage = renderer.nsImage else { return nil }
        
        guard let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        
        return pngData.base64EncodedString()
    }
    
    // MARK: - Persistence
    
    private func saveImage(_ image: NSImage, name: String) {
        guard let data = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data),
              let pngData = bitmap.representation(using: .png, properties: [:]) else { return }
        
        guard let dir = imagesDirectory else { return }
        
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fileURL = dir.appendingPathComponent(name)
            try pngData.write(to: fileURL)
            print("[DotManager] Saved preview image to \(fileURL.path)")
        } catch {
            print("[DotManager] Failed to save image: \(error)")
        }
    }
    
    private func loadLastPushedImage() {
        guard let dir = imagesDirectory else { return }
        
        let fileURL = dir.appendingPathComponent("last_pushed.png")
        if FileManager.default.fileExists(atPath: fileURL.path),
           let image = NSImage(contentsOf: fileURL) {
            self.lastPushedImage = image
        }
    }

    // MARK: - Network
    
    private func uploadImage(base64: String, type: String) {
        guard let state = appState, !state.dotDeviceId.isEmpty, !state.dotApiKey.isEmpty else { return }
        
        let urlString = "https://dot.mindreset.tech/api/authV2/open/device/\(state.dotDeviceId)/image"
        guard let url = URL(string: urlString) else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(state.dotApiKey)", forHTTPHeaderField: "Authorization")
        
        let payload: [String: Any] = [
            "image": base64,
            "refreshNow": true,
            "ditherType": "ORDERED"
        
        ]
        
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            return
        }
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let httpResponse = response as? HTTPURLResponse {
                if httpResponse.statusCode == 200 {
                    print("[DotManager] Upload \(type) Success")
                } else {
                    print("[DotManager] Upload \(type) failed: \(httpResponse.statusCode)")
                }
            }
        }.resume()
    }
}
