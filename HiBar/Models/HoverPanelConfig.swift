import Foundation
import Combine

/// Hover 浮窗（菜单栏详情面板）里的各个区块
enum HoverPanelSectionKind: String, Codable, CaseIterable, Identifiable {
    case header
    case agent
    case goldPrice
    case whiteNoise
    case usageHistory
    case efficiencySummary
    case activityPeriod
    case todayApps

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .header: return NSLocalizedString("顶部状态标题", comment: "")
        case .agent: return NSLocalizedString("Agent 状态详情", comment: "")
        case .goldPrice: return NSLocalizedString("金价监控", comment: "")
        case .whiteNoise: return NSLocalizedString("白噪音", comment: "")
        case .usageHistory: return NSLocalizedString("历史记录热力图", comment: "")
        case .efficiencySummary: return NSLocalizedString("今日效率摘要", comment: "")
        case .activityPeriod: return NSLocalizedString("24h 活跃时段", comment: "")
        case .todayApps: return NSLocalizedString("今日活跃应用", comment: "")
        }
    }

    var description: String {
        switch self {
        case .header: return NSLocalizedString("显示 Agent 当前状态或 HiBar 标题", comment: "")
        case .agent: return NSLocalizedString("Bridge 连接状态、会话及工作路径", comment: "")
        case .goldPrice: return NSLocalizedString("现货金价与日内涨跌", comment: "")
        case .whiteNoise: return NSLocalizedString("白噪音播放控制", comment: "")
        case .usageHistory: return NSLocalizedString("贡献热力图", comment: "")
        case .efficiencySummary: return NSLocalizedString("有效时长、效率得分、专注、迷你时间线与类别条", comment: "")
        case .activityPeriod: return NSLocalizedString("从早 6 点起的 24 小时活跃柱状图", comment: "")
        case .todayApps: return NSLocalizedString("按时长排列的 Top N 应用列表", comment: "")
        }
    }

    var iconName: String {
        switch self {
        case .header: return "textformat"
        case .agent: return "cpu"
        case .goldPrice: return "bitcoinsign.circle"
        case .whiteNoise: return "speaker.wave.2"
        case .usageHistory: return "square.grid.3x3"
        case .efficiencySummary: return "gauge.with.dots.needle.67percent"
        case .activityPeriod: return "chart.bar"
        case .todayApps: return "list.number"
        }
    }
}

struct HoverPanelSectionConfig: Codable, Identifiable, Equatable {
    var kind: HoverPanelSectionKind
    var isEnabled: Bool

    var id: HoverPanelSectionKind { kind }
}

/// Hover 浮窗个性化配置（顺序 + 显隐），持久化在 UserDefaults。
final class HoverPanelConfig: ObservableObject {
    static let shared = HoverPanelConfig()

    private static let storageKey = "hiBar.hoverPanelConfig.v1"

    @Published var sections: [HoverPanelSectionConfig] = HoverPanelConfig.defaultSections() {
        didSet { save() }
    }

    private var isLoading = false

    static func defaultSections() -> [HoverPanelSectionConfig] {
        HoverPanelSectionKind.allCases.map { HoverPanelSectionConfig(kind: $0, isEnabled: true) }
    }

    private init() {
        load()
    }

    func toggle(_ kind: HoverPanelSectionKind, isEnabled: Bool) {
        guard let idx = sections.firstIndex(where: { $0.kind == kind }) else { return }
        sections[idx].isEnabled = isEnabled
    }

    func move(from sourceKind: HoverPanelSectionKind, to targetKind: HoverPanelSectionKind) {
        guard sourceKind != targetKind,
              let fromIndex = sections.firstIndex(where: { $0.kind == sourceKind }),
              let toIndex = sections.firstIndex(where: { $0.kind == targetKind }) else { return }
        var copy = sections
        let item = copy.remove(at: fromIndex)
        copy.insert(item, at: toIndex)
        sections = copy
    }

    func moveItem(at index: Int, by delta: Int) {
        let target = index + delta
        guard sections.indices.contains(index), sections.indices.contains(target) else { return }
        var copy = sections
        copy.swapAt(index, target)
        sections = copy
    }

    func resetDefaults() {
        sections = Self.defaultSections()
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              var decoded = try? JSONDecoder().decode([HoverPanelSectionConfig].self, from: data) else {
            return
        }
        for kind in HoverPanelSectionKind.allCases where !decoded.contains(where: { $0.kind == kind }) {
            decoded.append(HoverPanelSectionConfig(kind: kind, isEnabled: true))
        }
        sections = decoded
    }

    private func save() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(sections) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
