import AppKit
import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case appearance
    case menuBar
    case service
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "视觉与配色"
        case .menuBar: return "菜单栏"
        case .service: return "服务与网络"
        case .about: return "关于与诊断"
        }
    }

    var symbol: String {
        switch self {
        case .appearance: return "paintbrush.pointed.fill"
        case .menuBar: return "menubar.rectangle"
        case .service: return "server.rack"
        case .about: return "info.circle"
        }
    }
}

struct SettingsRootView: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings
    @State private var selection: SettingsTab = .appearance

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 170)

            LinearGradient(
                colors: [.clear, Color(nsColor: .separatorColor).opacity(0.55), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: 1)
            .ignoresSafeArea(edges: .top)

            detailView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .ignoresSafeArea(edges: .top)
        }
        .preferredColorScheme(settings.appearance.colorScheme)
    }

    private var sidebar: some View {
        List(SettingsTab.allCases, selection: $selection) { tab in
            Label(tab.title, systemImage: tab.symbol)
                .font(.system(size: 13, weight: .medium))
                .padding(.vertical, 3)
                .tag(tab)
        }
        .listStyle(.sidebar)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .appearance:
            AppearanceSettingsView(settings: settings)
        case .menuBar:
            MenuBarSettingsView(monitor: monitor, settings: settings)
        case .service:
            ServiceSettingsView(monitor: monitor, settings: settings)
        case .about:
            AboutSettingsView(monitor: monitor, settings: settings)
        }
    }
}

// MARK: - Tab 1: Visual Style & Palette

private struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.colorScheme) private var systemScheme

    private var effectiveScheme: ColorScheme {
        settings.appearance.colorScheme ?? systemScheme
    }

    private var palette: PanelPalette {
        PanelPalette(
            colorScheme: effectiveScheme,
            style: settings.panelStyle,
            preset: settings.colorPalette,
            intensity: settings.colorIntensity
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("实时效果预览")
                    .font(.headline.weight(.semibold))
                    .padding(.horizontal, 2)

                LiveThemePreviewCard(palette: palette, chartStyle: settings.historyChartStyle)
                    .padding(10)
                    .background(.quaternary.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .padding(.top, 28)
            .padding(.horizontal, 28)
            .padding(.bottom, 12)

            Rectangle()
                .fill(.separator.opacity(0.4))
                .frame(height: 0.5)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsGroupCard(title: "视觉风格") {
                        ForEach(Array(PanelVisualStyle.allCases.enumerated()), id: \.element.id) { index, style in
                            if index > 0 { SettingsDividerLine() }
                            Button {
                                settings.panelStyle = style
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: settings.panelStyle == style ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 15))
                                        .foregroundStyle(settings.panelStyle == style ? Color.accentColor : Color.secondary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(style.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        Text(style.summary)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    SettingsGroupCard(title: "配色方案") {
                        ForEach(Array(ColorPalettePreset.allCases.enumerated()), id: \.element.id) { index, preset in
                            if index > 0 { SettingsDividerLine() }
                            let previewPalette = PanelPalette(
                                colorScheme: effectiveScheme,
                                style: settings.panelStyle,
                                preset: preset,
                                intensity: settings.colorIntensity
                            )
                            Button {
                                settings.colorPalette = preset
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: settings.colorPalette == preset ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 15))
                                        .foregroundStyle(settings.colorPalette == preset ? previewPalette.accentPrimary : Color.secondary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.title)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        Text(preset.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    HStack(spacing: 5) {
                                        ForEach(Array(previewPalette.previewSwatches.enumerated()), id: \.offset) { _, color in
                                            Circle()
                                                .fill(color)
                                                .frame(width: 11, height: 11)
                                                .overlay(Circle().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    SettingsGroupCard(title: "外观与细节") {
                        SettingsItemRow(title: "外观模式") {
                            Picker("外观模式", selection: $settings.appearance) {
                                ForEach(AppAppearancePreference.allCases) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 220)
                        }

                        SettingsDividerLine()

                        SettingsItemRow(title: "玻璃色彩浓度") {
                            Picker("玻璃色彩浓度", selection: $settings.colorIntensity) {
                                ForEach(ColorIntensity.allCases) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 220)
                        }

                        SettingsDividerLine()

                        SettingsItemRow(title: "历史图表样式") {
                            Picker("历史图表样式", selection: $settings.historyChartStyle) {
                                ForEach(HistoryChartStyle.allCases) { item in
                                    Text(item.title).tag(item)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 160)
                        }
                    }

                    HStack {
                        Spacer()
                        Button("恢复默认视觉设置") {
                            settings.resetAppearanceDefaults()
                        }
                        .controlSize(.regular)
                    }
                }
                .padding(.top, 16)
                .padding(.horizontal, 28)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
}

private struct LiveThemePreviewCard: View {
    let palette: PanelPalette
    let chartStyle: HistoryChartStyle

    private let sampleHistory: [Double] = [18, 22, 19, 25, 21, 17, 16, 20, 29, 24, 19, 18, 17, 21, 23, 19]

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: palette.style.panelRadius, style: .continuous)

        ZStack {
            if let wash = PanelWashRenderer.washImage(for: palette), palette.washOpacity > 0.001 {
                Image(nsImage: NSImage(cgImage: wash, size: NSSize(width: 44, height: 56)))
                    .resizable()
                    .interpolation(.high)
                    .opacity(palette.washOpacity)
            } else {
                RoundedRectangle(cornerRadius: palette.style.panelRadius)
                    .fill(palette.isDark ? Color(hex: 0x1A1C24) : Color(hex: 0xEAECEF))
            }

            if !palette.windowSheenColors.isEmpty {
                LinearGradient(
                    colors: palette.windowSheenColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(palette.directTint)
                        .frame(width: 6, height: 6)
                        .shadow(color: palette.directTint.opacity(0.6), radius: 3)
                    Text("EASYTIER · LIVE")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(1.0)
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                    Image(systemName: "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 6)

                HStack(spacing: 10) {
                    ModuleHeaderIcon(systemName: "network", tint: palette.directTint, palette: palette)
                    Text("本机")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minWidth: 32, alignment: .leading)
                    Text("10.144.144.1")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.valueText)
                    Spacer()
                    PairedHeaderReadings(palette: palette) {
                        MetricLabelPill(title: "上传", value: "184 KB/s", palette: palette)
                        MetricLabelPill(title: "下载", value: "1.42 MB/s", palette: palette)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .themedCard(palette: palette, module: .service, accentOverride: palette.directTint)

                HStack(spacing: 10) {
                    ModuleHeaderIcon(systemName: "server.rack", tint: palette.moduleTint(for: .nodes), palette: palette)
                    Text("节点")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minWidth: 32, alignment: .leading)
                    Text("4 · 21 ms")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.valueText)
                    Spacer()
                    PanelHistoryChart(
                        samples: sampleHistory,
                        tint: palette.moduleTint(for: .nodes),
                        palette: palette,
                        style: chartStyle
                    )
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .themedCard(palette: palette, module: .nodes)
            }
            .padding(10)
        }
        .frame(height: 126)
        .clipShape(outerShape)
        .overlay {
            outerShape.strokeBorder(
                LinearGradient(
                    colors: palette.windowOutlineColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.85
            )
        }
    }
}

// MARK: - Tab 2: Menu Bar Settings

private struct MenuBarSettingsView: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings

    var body: some View {
        SettingsScrollPage {
            SettingsGroupCard(title: "菜单栏预览") {
                HStack(spacing: 24) {
                    menuBarSwatch(isDark: false)
                    menuBarSwatch(isDark: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
            }

            SettingsGroupCard(title: "菜单栏显示样式") {
                ForEach(Array(MenuBarDisplayMode.allCases.enumerated()), id: \.element.id) { index, mode in
                    if index > 0 { SettingsDividerLine() }
                    Button {
                        settings.menuBarDisplayMode = mode
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: settings.menuBarDisplayMode == mode ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15))
                                .foregroundStyle(settings.menuBarDisplayMode == mode ? Color.accentColor : Color.secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(mode.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            SettingsGroupCard(title: "启动行为") {
                SettingsItemRow(
                    title: "登录时启动应用",
                    subtitle: monitor.launchAtLoginError ?? (monitor.launchAtLoginRequiresApproval ? "需要在系统设置中允许登录项" : nil)
                ) {
                    HStack(spacing: 8) {
                        if monitor.launchAtLoginRequiresApproval {
                            Button("前往批准") {
                                monitor.openLoginItemsSettings()
                            }
                            .buttonStyle(.link)
                        }
                        Toggle(
                            "登录时启动应用",
                            isOn: Binding(
                                get: { monitor.launchAtLoginEnabled },
                                set: { monitor.setLaunchAtLogin($0) }
                            )
                        )
                        .toggleStyle(.switch)
                        .labelsHidden()
                    }
                }
            }
        }
    }

    private func menuBarSwatch(isDark: Bool) -> some View {
        let previewButton = NSStatusBarButton()
        previewButton.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        let img = MenuBarIconRenderer.statusImage(for: monitor, settings: settings, button: previewButton)

        return VStack(spacing: 6) {
            HStack {
                Image(nsImage: img)
            }
            .frame(width: 110, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isDark ? Color(hex: 0x1F222A) : Color(hex: 0xECEFF4))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            }

            Text(isDark ? "深色菜单栏" : "浅色菜单栏")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Tab 3: Service & Network Settings

private struct ServiceSettingsView: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings

    var body: some View {
        SettingsScrollPage {
            SettingsGroupCard(title: "EasyTier 连接配置") {
                SettingsItemRow(title: "Launchd 服务标识", subtitle: "支持 LaunchDaemon 或用户 LaunchAgent 名称") {
                    TextField("easytier", text: $settings.serviceLabel)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 210)
                }

                SettingsDividerLine()

                SettingsItemRow(title: "RPC 监听地址", subtitle: "默认 127.0.0.1:15888") {
                    TextField("127.0.0.1:15888", text: $settings.rpcPortal)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 210)
                }

                SettingsDividerLine()

                SettingsItemRow(
                    title: "easytier-cli 路径",
                    subtitle: settings.customCLIPath.isEmpty
                        ? "自动探测：\(monitor.detectedCLIPath ?? "暂未找到")"
                        : "已手动指定路径"
                ) {
                    HStack(spacing: 6) {
                        TextField("自动探测", text: $settings.customCLIPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced))
                            .frame(width: 155)

                        Button("选择…") {
                            chooseCLIFile()
                        }
                        .controlSize(.small)

                        if !settings.customCLIPath.isEmpty {
                            Button("清除") {
                                settings.customCLIPath = ""
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }

            SettingsGroupCard(title: "轮询与刷新频率") {
                SettingsItemRow(title: "面板展开刷新间隔") {
                    Picker("", selection: $settings.activePollingInterval) {
                        Text("2 秒").tag(2.0)
                        Text("3 秒").tag(3.0)
                        Text("5 秒").tag(5.0)
                        Text("10 秒").tag(10.0)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }

                SettingsDividerLine()

                SettingsItemRow(title: "面板收起后台探活", subtitle: "用于后台同步菜单栏图标与状态") {
                    Picker("", selection: $settings.backgroundPollingInterval) {
                        Text("关闭").tag(0.0)
                        Text("15 秒").tag(15.0)
                        Text("20 秒").tag(20.0)
                        Text("30 秒").tag(30.0)
                        Text("60 秒").tag(60.0)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
            }

            SettingsGroupCard(title: "默认展开状态") {
                SettingsItemRow(title: "默认展开本机详情") {
                    Toggle("", isOn: $settings.defaultServiceExpanded)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                SettingsDividerLine()
                SettingsItemRow(title: "默认展开节点列表") {
                    Toggle("", isOn: $settings.defaultNodesExpanded)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                SettingsDividerLine()
                SettingsItemRow(title: "默认展开连接拓扑") {
                    Toggle("", isOn: $settings.defaultTopologyExpanded)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
    }

    private func chooseCLIFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择 easytier-cli"
        if panel.runModal() == .OK, let url = panel.url {
            settings.customCLIPath = url.path
        }
    }
}

// MARK: - Tab 4: About & Diagnostics

private struct AboutSettingsView: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings
    @State private var copiedDiag = false

    private var versionSummary: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "16"
        return "版本 \(short) (\(build))"
    }

    var body: some View {
        SettingsScrollPage {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("EasyTier 状态")
                        .font(.headline.weight(.semibold))
                    Text("轻量级 macOS 菜单栏组网状态监视器")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(versionSummary)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .padding(14)
            .background(.quaternary.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))

            SettingsGroupCard(title: "运行时诊断") {
                SettingsItemRow(title: "服务状态") {
                    Text(monitor.health.title)
                        .font(.system(size: 12, weight: .semibold))
                }
                SettingsDividerLine()
                SettingsItemRow(title: "服务托管域") {
                    Text(monitor.serviceDomain?.displayName ?? "未检测到")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                SettingsDividerLine()
                SettingsItemRow(title: "CLI 解析路径") {
                    Text(monitor.detectedCLIPath ?? "未找到")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                SettingsDividerLine()
                SettingsItemRow(title: "RPC 节点 / PID") {
                    Text("\(settings.effectiveRPCPortal) · PID \(monitor.pid.map(String.init) ?? "—")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button {
                    let diag = """
                    EasyTierMenuBar \(versionSummary)
                    Health: \(monitor.health.title)
                    Domain: \(monitor.serviceDomain?.displayName ?? "none")
                    Label: \(settings.effectiveServiceLabel)
                    RPC: \(settings.effectiveRPCPortal)
                    CLI: \(monitor.detectedCLIPath ?? "not found")
                    PID: \(monitor.pid.map(String.init) ?? "none")
                    Peers: \(monitor.remotePeers.count) (direct: \(monitor.directPeersCount), relay: \(monitor.relayedPeersCount))
                    Error: \(monitor.errorMessage ?? "none")
                    """
                    monitor.copyToPasteboard(diag)
                    copiedDiag = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedDiag = false
                    }
                } label: {
                    Label(copiedDiag ? "已复制诊断信息" : "复制诊断信息", systemImage: copiedDiag ? "checkmark" : "doc.on.doc")
                }
            }
        }
    }
}

// MARK: - Shared Settings Primitives

private struct SettingsScrollPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                content()
            }
            .padding(.top, 30)
            .padding(.horizontal, 28)
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

private struct SettingsGroupCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline.weight(.semibold))
                .padding(.horizontal, 2)

            VStack(spacing: 0) {
                content()
            }
            .background(.quaternary.opacity(0.42), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
    }
}

private struct SettingsItemRow<Accessory: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(alignment: subtitle == nil ? .center : .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            accessory()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, subtitle == nil ? 10 : 11)
        .frame(minHeight: subtitle == nil ? 42 : 54)
    }
}

private struct SettingsDividerLine: View {
    var body: some View {
        Rectangle()
            .fill(.separator.opacity(0.48))
            .frame(height: 1)
            .padding(.leading, 14)
    }
}
