import Foundation
import Combine

/// 菜单栏可展示的模块
enum MenuBarItemKind: String, Codable, CaseIterable, Identifiable {
    case customText       // 原有状态文字（appState.currentText）
    case yunxiaoCount     // 云效待办数
    case quickNotesCount  // 快捷记事待办数
    case efficiencyScore  // 当天效率得分
    case efficiencyBar    // 效率颜色条
    case activeDuration   // 当天有效时长
    case focusDuration    // 当天专注时长

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .customText: return NSLocalizedString("当前状态文字", comment: "")
        case .yunxiaoCount: return NSLocalizedString("云效待办数", comment: "")
        case .quickNotesCount: return NSLocalizedString("记事待办数", comment: "")
        case .efficiencyScore: return NSLocalizedString("当天效率得分", comment: "")
        case .efficiencyBar: return NSLocalizedString("效率颜色条", comment: "")
        case .activeDuration: return NSLocalizedString("当天有效时长", comment: "")
        case .focusDuration: return NSLocalizedString("当天专注时长", comment: "")
        }
    }

    var iconName: String {
        switch self {
        case .customText: return "text.quote"
        case .yunxiaoCount: return "checklist"
        case .quickNotesCount: return "note.text"
        case .efficiencyScore: return "gauge.with.dots.needle.67percent"
        case .efficiencyBar: return "chart.bar.fill"
        case .activeDuration: return "clock"
        case .focusDuration: return "scope"
        }
    }

    var sampleDescription: String {
        switch self {
        case .customText: return NSLocalizedString("显示你在输入框里写的目标/状态", comment: "")
        case .yunxiaoCount: return NSLocalizedString("统计未关闭的需求 / 任务 / 缺陷数量", comment: "")
        case .quickNotesCount: return NSLocalizedString("显示「记事」Tab 里未完成的条数", comment: "")
        case .efficiencyScore: return NSLocalizedString("0–100 加权得分（如 78%）", comment: "")
        case .efficiencyBar: return NSLocalizedString("用迷你彩条直观呈现效率占比或时间线", comment: "")
        case .activeDuration: return NSLocalizedString("今天不含发呆的总时长（如 3h 20m）", comment: "")
        case .focusDuration: return NSLocalizedString("连续 ≥25 分钟高效工作的累计时长", comment: "")
        }
    }
}

/// 单个配置项（支持开关 + 排序）
struct MenuBarItemConfig: Codable, Identifiable, Equatable {
    var kind: MenuBarItemKind
    var isEnabled: Bool

    var id: MenuBarItemKind { kind }
}

/// 效率颜色条的样式
enum EfficiencyBarStyle: String, Codable, CaseIterable, Identifiable {
    case levelBreakdown  // 高效/中性/分心 占比彩条
    case scoreProgress   // 按效率得分着色的进度条
    case timeline        // 今日迷你时间线

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .levelBreakdown: return NSLocalizedString("效率占比彩条", comment: "")
        case .scoreProgress: return NSLocalizedString("得分进度条", comment: "")
        case .timeline: return NSLocalizedString("今日迷你时间线", comment: "")
        }
    }
}

/// 菜单栏分隔符选项
enum MenuBarSeparator: String, Codable, CaseIterable, Identifiable {
    case dot = " · "
    case pipe = " | "
    case space = "  "
    case none = ""

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dot: return "圆点 ( · )"
        case .pipe: return "竖线 ( | )"
        case .space: return "空格"
        case .none: return "紧凑无分隔"
        }
    }
}

/// 快捷预设模板
enum MenuBarPreset: String, CaseIterable, Identifiable {
    case classic
    case efficiencyAndBar
    case minimal
    case overview

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return NSLocalizedString("经典", comment: "")
        case .efficiencyAndBar: return NSLocalizedString("效率 + 彩条", comment: "")
        case .minimal: return NSLocalizedString("极简", comment: "")
        case .overview: return NSLocalizedString("全览", comment: "")
        }
    }
}

/// 菜单栏个性化配置（持久化在 UserDefaults）
final class MenuBarConfig: ObservableObject {
    static let shared = MenuBarConfig()

    private static let storageKey = "hiBar.menuBarConfig.v1"

    struct Payload: Codable {
        var showIcon: Bool = true
        var agentStatusOverrides: Bool = true
        var items: [MenuBarItemConfig] = MenuBarConfig.defaultItems()
        var separator: MenuBarSeparator = .dot
        var useIconsInsteadOfLabels: Bool = true
        var yunxiaoOnlyOpen: Bool = true
        var yunxiaoShowBreakdown: Bool = false
        var efficiencyBarStyle: EfficiencyBarStyle = .levelBreakdown
        var efficiencyBarWidth: Double = 44
        var scoreUnitSuffix: Bool = true
    }

    @Published var showIcon: Bool = true { didSet { save() } }
    @Published var agentStatusOverrides: Bool = true { didSet { save() } }
    @Published var items: [MenuBarItemConfig] = MenuBarConfig.defaultItems() { didSet { save() } }
    @Published var separator: MenuBarSeparator = .dot { didSet { save() } }
    @Published var useIconsInsteadOfLabels: Bool = true { didSet { save() } }
    @Published var yunxiaoOnlyOpen: Bool = true { didSet { save() } }
    @Published var yunxiaoShowBreakdown: Bool = false { didSet { save() } }
    @Published var efficiencyBarStyle: EfficiencyBarStyle = .levelBreakdown { didSet { save() } }
    @Published var efficiencyBarWidth: Double = 44 { didSet { save() } }
    @Published var scoreUnitSuffix: Bool = true { didSet { save() } }

    private var isLoading = false

    static func defaultItems() -> [MenuBarItemConfig] {
        [
            MenuBarItemConfig(kind: .customText, isEnabled: true),
            MenuBarItemConfig(kind: .efficiencyBar, isEnabled: false),
            MenuBarItemConfig(kind: .efficiencyScore, isEnabled: false),
            MenuBarItemConfig(kind: .activeDuration, isEnabled: false),
            MenuBarItemConfig(kind: .focusDuration, isEnabled: false),
            MenuBarItemConfig(kind: .yunxiaoCount, isEnabled: false),
            MenuBarItemConfig(kind: .quickNotesCount, isEnabled: false),
        ]
    }

    private init() {
        load()
    }

    func apply(preset: MenuBarPreset) {
        isLoading = true
        defer { isLoading = false; save() }
        showIcon = true
        switch preset {
        case .classic:
            setOrder([.customText, .efficiencyBar, .efficiencyScore, .activeDuration, .focusDuration, .yunxiaoCount, .quickNotesCount],
                     enabled: [.customText])
            separator = .dot
        case .efficiencyAndBar:
            setOrder([.efficiencyScore, .efficiencyBar, .yunxiaoCount, .quickNotesCount, .activeDuration, .focusDuration, .customText],
                     enabled: [.efficiencyScore, .efficiencyBar, .yunxiaoCount])
            separator = .dot
            useIconsInsteadOfLabels = true
            efficiencyBarStyle = .levelBreakdown
        case .minimal:
            setOrder([.efficiencyBar, .yunxiaoCount, .efficiencyScore, .activeDuration, .focusDuration, .quickNotesCount, .customText],
                     enabled: [.efficiencyBar, .yunxiaoCount])
            separator = .space
            useIconsInsteadOfLabels = true
            efficiencyBarStyle = .levelBreakdown
            efficiencyBarWidth = 36
        case .overview:
            setOrder([.activeDuration, .efficiencyScore, .efficiencyBar, .yunxiaoCount, .quickNotesCount, .focusDuration, .customText],
                     enabled: [.activeDuration, .efficiencyScore, .efficiencyBar, .yunxiaoCount, .quickNotesCount])
            separator = .dot
            useIconsInsteadOfLabels = true
            efficiencyBarStyle = .timeline
            efficiencyBarWidth = 52
        }
    }

    private func setOrder(_ order: [MenuBarItemKind], enabled: Set<MenuBarItemKind>) {
        items = order.map { MenuBarItemConfig(kind: $0, isEnabled: enabled.contains($0)) }
    }

    func moveItem(at index: Int, by delta: Int) {
        let target = index + delta
        guard items.indices.contains(index), items.indices.contains(target) else { return }
        var copy = items
        copy.swapAt(index, target)
        items = copy
    }

    func toggleItem(_ kind: MenuBarItemKind, isEnabled: Bool) {
        guard let idx = items.firstIndex(where: { $0.kind == kind }) else { return }
        items[idx].isEnabled = isEnabled
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey),
              let p = try? JSONDecoder().decode(Payload.self, from: data) else {
            return
        }
        showIcon = p.showIcon
        agentStatusOverrides = p.agentStatusOverrides
        // 若以后新增了 MenuBarItemKind，自动追加到末尾
        var loadedItems = p.items
        for kind in MenuBarItemKind.allCases where !loadedItems.contains(where: { $0.kind == kind }) {
            loadedItems.append(MenuBarItemConfig(kind: kind, isEnabled: false))
        }
        items = loadedItems
        separator = p.separator
        useIconsInsteadOfLabels = p.useIconsInsteadOfLabels
        yunxiaoOnlyOpen = p.yunxiaoOnlyOpen
        yunxiaoShowBreakdown = p.yunxiaoShowBreakdown
        efficiencyBarStyle = p.efficiencyBarStyle
        efficiencyBarWidth = max(24, min(80, p.efficiencyBarWidth))
        scoreUnitSuffix = p.scoreUnitSuffix
    }

    private func save() {
        guard !isLoading else { return }
        let p = Payload(
            showIcon: showIcon,
            agentStatusOverrides: agentStatusOverrides,
            items: items,
            separator: separator,
            useIconsInsteadOfLabels: useIconsInsteadOfLabels,
            yunxiaoOnlyOpen: yunxiaoOnlyOpen,
            yunxiaoShowBreakdown: yunxiaoShowBreakdown,
            efficiencyBarStyle: efficiencyBarStyle,
            efficiencyBarWidth: efficiencyBarWidth,
            scoreUnitSuffix: scoreUnitSuffix
        )
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
