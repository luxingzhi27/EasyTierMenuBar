import AppKit
import Combine
import Foundation
import SwiftUI

enum PanelVisualStyle: String, CaseIterable, Identifiable, Sendable {
    case liquidVivid
    case vibrant
    case aura
    case balanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquidVivid: return "晶透液态玻璃"
        case .vibrant: return "活力渐变"
        case .aura: return "浮光流璃"
        case .balanced: return "平衡中性"
        }
    }

    var summary: String {
        switch self {
        case .liquidVivid: return "原生液态玻璃折射叠加通透色彩光晕与高光切边"
        case .vibrant: return "模块色顶浓下淡渐隐卡面，质感通透利落"
        case .aura: return "全幅环境色晕配斜向玻璃反光与左缘微晕"
        case .balanced: return "极简中性磨砂玻璃，仅通过图标与图表传递色彩"
        }
    }

    var usesLiquidGlassBackdrop: Bool {
        self == .liquidVivid || self == .aura
    }

    var panelRadius: CGFloat {
        switch self {
        case .liquidVivid, .aura: return 18
        case .vibrant, .balanced: return 15
        }
    }

    var rowRadius: CGFloat {
        switch self {
        case .liquidVivid, .aura: return 13
        case .vibrant, .balanced: return 12
        }
    }
}

enum ColorPalettePreset: String, CaseIterable, Identifiable, Sendable {
    case waterLilies
    case haystacks
    case poppyField
    case rouenCathedral
    case givernyMorning

    var id: String { rawValue }

    var title: String {
        switch self {
        case .waterLilies: return "睡莲池畔"
        case .haystacks: return "干草垛"
        case .poppyField: return "罂粟花田"
        case .rouenCathedral: return "卢昂日光"
        case .givernyMorning: return "吉维尼春园"
        }
    }

    var subtitle: String {
        switch self {
        case .waterLilies: return "冷调水蓝 · 青莲 · 鸢尾紫"
        case .haystacks: return "暖金琥珀 · 橄榄 · 焦糖陶土"
        case .poppyField: return "暖珊瑚红 · 落霞橘 · 鼠尾草"
        case .rouenCathedral: return "香槟暖金 · 苔铜 · 暮玫瑰"
        case .givernyMorning: return "森系嫩绿 · 薄荷青 · 紫藤"
        }
    }

    static func migrated(from rawValue: String?) -> ColorPalettePreset {
        guard let rawValue else { return .waterLilies }
        if let direct = ColorPalettePreset(rawValue: rawValue) {
            return direct
        }
        switch rawValue {
        case "electricPrism": return .waterLilies
        case "aurora": return .givernyMorning
        case "sunsetCoral", "impressionSunrise": return .poppyField
        case "oceanic": return .rouenCathedral
        case "lavenderMist", "hagimiClassic", "nocturne": return .haystacks
        default: return .waterLilies
        }
    }
}

enum ColorIntensity: String, CaseIterable, Identifiable, Sendable {
    case soft
    case vivid
    case intense

    var id: String { rawValue }

    var title: String {
        switch self {
        case .soft: return "极淡"
        case .vivid: return "适中"
        case .intense: return "鲜明"
        }
    }

    var fillMultiplier: Double {
        switch self {
        case .soft: return 0.55
        case .vivid: return 0.85
        case .intense: return 1.15
        }
    }

    var washMultiplier: Double {
        switch self {
        case .soft: return 0.55
        case .vivid: return 0.82
        case .intense: return 1.12
        }
    }
}

enum AppAppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum MenuBarDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case ring
    case inline
    case compact
    case iconOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ring: return "状态圆环"
        case .inline: return "单行指标"
        case .compact: return "紧凑双行"
        case .iconOnly: return "纯图标"
        }
    }

    var subtitle: String {
        switch self {
        case .ring: return "动态健康圆环，弧长反映直连率，核心色指示状态"
        case .inline: return "定宽显示在线节点数与平均延迟"
        case .compact: return "上下两行紧凑排布实时上传与下载速率"
        case .iconOnly: return "极简系统状态符号"
        }
    }
}

enum HistoryChartStyle: String, CaseIterable, Identifiable, Sendable {
    case bars
    case line

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bars: return "柱状图"
        case .line: return "折线图"
        }
    }
}

enum PeerSortOrder: String, CaseIterable, Identifiable, Sendable {
    case defaultOrder
    case latency
    case traffic
    case hostname

    var id: String { rawValue }

    var title: String {
        switch self {
        case .defaultOrder: return "默认"
        case .latency: return "延迟"
        case .traffic: return "速率"
        case .hostname: return "名称"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private enum Keys {
        static let panelStyle = "settings.panelStyle"
        static let colorPalette = "settings.colorPalette"
        static let colorIntensity = "settings.colorIntensity"
        static let appearance = "settings.appearance"
        static let menuBarDisplayMode = "settings.menuBarDisplayMode"
        static let historyChartStyle = "settings.historyChartStyle"
        static let peerSortOrder = "settings.peerSortOrder"
        static let serviceLabel = "settings.serviceLabel"
        static let rpcPortal = "settings.rpcPortal"
        static let customCLIPath = "settings.customCLIPath"
        static let activePollingInterval = "settings.activePollingInterval"
        static let backgroundPollingInterval = "settings.backgroundPollingInterval"
        static let defaultServiceExpanded = "settings.defaultServiceExpanded"
        static let defaultNodesExpanded = "settings.defaultNodesExpanded"
        static let defaultTopologyExpanded = "settings.defaultTopologyExpanded"
    }

    private let defaults: UserDefaults

    @Published var panelStyle: PanelVisualStyle {
        didSet { defaults.set(panelStyle.rawValue, forKey: Keys.panelStyle) }
    }
    @Published var colorPalette: ColorPalettePreset {
        didSet { defaults.set(colorPalette.rawValue, forKey: Keys.colorPalette) }
    }
    @Published var colorIntensity: ColorIntensity {
        didSet { defaults.set(colorIntensity.rawValue, forKey: Keys.colorIntensity) }
    }
    @Published var appearance: AppAppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published var menuBarDisplayMode: MenuBarDisplayMode {
        didSet { defaults.set(menuBarDisplayMode.rawValue, forKey: Keys.menuBarDisplayMode) }
    }
    @Published var historyChartStyle: HistoryChartStyle {
        didSet { defaults.set(historyChartStyle.rawValue, forKey: Keys.historyChartStyle) }
    }
    @Published var peerSortOrder: PeerSortOrder {
        didSet { defaults.set(peerSortOrder.rawValue, forKey: Keys.peerSortOrder) }
    }
    @Published var serviceLabel: String {
        didSet { defaults.set(serviceLabel, forKey: Keys.serviceLabel) }
    }
    @Published var rpcPortal: String {
        didSet { defaults.set(rpcPortal, forKey: Keys.rpcPortal) }
    }
    @Published var customCLIPath: String {
        didSet { defaults.set(customCLIPath, forKey: Keys.customCLIPath) }
    }
    @Published var activePollingInterval: Double {
        didSet { defaults.set(activePollingInterval, forKey: Keys.activePollingInterval) }
    }
    @Published var backgroundPollingInterval: Double {
        didSet { defaults.set(backgroundPollingInterval, forKey: Keys.backgroundPollingInterval) }
    }
    @Published var defaultServiceExpanded: Bool {
        didSet { defaults.set(defaultServiceExpanded, forKey: Keys.defaultServiceExpanded) }
    }
    @Published var defaultNodesExpanded: Bool {
        didSet { defaults.set(defaultNodesExpanded, forKey: Keys.defaultNodesExpanded) }
    }
    @Published var defaultTopologyExpanded: Bool {
        didSet { defaults.set(defaultTopologyExpanded, forKey: Keys.defaultTopologyExpanded) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.panelStyle = defaults.string(forKey: Keys.panelStyle)
            .flatMap(PanelVisualStyle.init(rawValue:)) ?? .liquidVivid

        let rawPalette = defaults.string(forKey: Keys.colorPalette)
        let resolvedPalette = ColorPalettePreset.migrated(from: rawPalette)
        self.colorPalette = resolvedPalette
        if rawPalette != nil && rawPalette != resolvedPalette.rawValue {
            defaults.set(resolvedPalette.rawValue, forKey: Keys.colorPalette)
        }

        self.colorIntensity = defaults.string(forKey: Keys.colorIntensity)
            .flatMap(ColorIntensity.init(rawValue:)) ?? .vivid
        self.appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppAppearancePreference.init(rawValue:)) ?? .system
        self.menuBarDisplayMode = defaults.string(forKey: Keys.menuBarDisplayMode)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .ring
        self.historyChartStyle = defaults.string(forKey: Keys.historyChartStyle)
            .flatMap(HistoryChartStyle.init(rawValue:)) ?? .bars
        self.peerSortOrder = defaults.string(forKey: Keys.peerSortOrder)
            .flatMap(PeerSortOrder.init(rawValue:)) ?? .defaultOrder

        let savedLabel = defaults.string(forKey: Keys.serviceLabel)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.serviceLabel = savedLabel.isEmpty ? "easytier" : savedLabel

        let savedPortal = defaults.string(forKey: Keys.rpcPortal)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.rpcPortal = savedPortal.isEmpty ? "127.0.0.1:15888" : savedPortal

        self.customCLIPath = defaults.string(forKey: Keys.customCLIPath) ?? ""

        let savedActive = defaults.double(forKey: Keys.activePollingInterval)
        self.activePollingInterval = savedActive > 0 ? savedActive : 3.0

        if defaults.object(forKey: Keys.backgroundPollingInterval) != nil {
            self.backgroundPollingInterval = defaults.double(forKey: Keys.backgroundPollingInterval)
        } else {
            self.backgroundPollingInterval = 20.0
        }

        if defaults.object(forKey: Keys.defaultServiceExpanded) != nil {
            self.defaultServiceExpanded = defaults.bool(forKey: Keys.defaultServiceExpanded)
        } else {
            self.defaultServiceExpanded = false
        }

        if defaults.object(forKey: Keys.defaultNodesExpanded) != nil {
            self.defaultNodesExpanded = defaults.bool(forKey: Keys.defaultNodesExpanded)
        } else {
            self.defaultNodesExpanded = true
        }

        if defaults.object(forKey: Keys.defaultTopologyExpanded) != nil {
            self.defaultTopologyExpanded = defaults.bool(forKey: Keys.defaultTopologyExpanded)
        } else {
            self.defaultTopologyExpanded = false
        }
    }

    var effectiveServiceLabel: String {
        let trimmed = serviceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "easytier" : trimmed
    }

    var effectiveRPCPortal: String {
        let trimmed = rpcPortal.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "127.0.0.1:15888" : trimmed
    }

    func resetAppearanceDefaults() {
        panelStyle = .liquidVivid
        colorPalette = .waterLilies
        colorIntensity = .vivid
        appearance = .system
        menuBarDisplayMode = .ring
        historyChartStyle = .bars
    }
}
