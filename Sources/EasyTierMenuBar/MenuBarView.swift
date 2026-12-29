import AppKit
import SwiftUI

struct MenuBarSectionHeights: Equatable {
    var service: CGFloat = 0
    var nodes: CGFloat = 0
    var topology: CGFloat = 0
}

struct PanelExpansionRequest: Equatable {
    var disclosures: [PanelDisclosure: CGFloat]
    var targetWindowHeight: CGFloat
}

struct PanelSizeMetrics: Equatable {
    var bodyNaturalHeight: CGFloat = 0
    var chromeHeight: CGFloat = 0
    var sectionHeights = MenuBarSectionHeights()
}

@MainActor
final class PanelViewportState: ObservableObject {
    @Published var maxWindowHeight: CGFloat

    init(maxWindowHeight: CGFloat = 760) {
        self.maxWindowHeight = maxWindowHeight
    }
}

struct MenuBarView: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var disclosureMotion: PanelDisclosureMotion
    @ObservedObject var viewportState: PanelViewportState
    let animatePanelExpansion: (PanelExpansionRequest) -> Void
    let onTogglePin: () -> Void
    let onOpenSettings: () -> Void
    let onMetricsChange: (PanelSizeMetrics) -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var measuredHeaderHeight: CGFloat = 26
    @State private var measuredFooterHeight: CGFloat = 32
    @State private var measuredErrorHeight: CGFloat = 0
    @State private var serviceDetailHeight: CGFloat = 120
    @State private var nodesDetailHeight: CGFloat = 176
    @State private var topologyDetailHeight: CGFloat = 276
    @State private var didInitialSync = false

    private var measuredChromeHeight: CGFloat {
        measuredHeaderHeight + measuredFooterHeight + 12 + PanelLayoutMetrics.panelPadding * 2
    }

    private var effectiveColorScheme: ColorScheme {
        settings.appearance.colorScheme ?? systemColorScheme
    }

    private var palette: PanelPalette {
        PanelPalette(
            colorScheme: effectiveColorScheme,
            style: settings.panelStyle,
            preset: settings.colorPalette,
            intensity: settings.colorIntensity
        )
    }

    private var maxBodyViewportHeight: CGFloat {
        max(260, viewportState.maxWindowHeight - measuredChromeHeight)
    }

    private var currentBodyHeight: CGFloat {
        let baseHeaders = PanelLayoutMetrics.rowHeaderHeight * 3 + PanelLayoutMetrics.cardSpacing * 2
        let errorPart = monitor.errorMessage != nil ? (measuredErrorHeight + PanelLayoutMetrics.cardSpacing) : 0
        return baseHeaders
            + errorPart
            + disclosureMotion.presentation.serviceHeight
            + disclosureMotion.presentation.nodesHeight
            + disclosureMotion.presentation.topologyHeight
    }

    private var naturalExpandedBodyHeight: CGFloat {
        let baseHeaders = PanelLayoutMetrics.rowHeaderHeight * 3 + PanelLayoutMetrics.cardSpacing * 2
        let errorPart = monitor.errorMessage != nil ? (measuredErrorHeight + PanelLayoutMetrics.cardSpacing) : 0
        return baseHeaders
            + errorPart
            + (monitor.serviceExpanded ? serviceDetailHeight : 0)
            + (monitor.nodesExpanded ? nodesDetailHeight : 0)
            + (monitor.topologyExpanded ? topologyDetailHeight : 0)
    }

    private var displayedBodyHeight: CGFloat {
        min(currentBodyHeight, maxBodyViewportHeight)
    }

    var body: some View {
        VStack(spacing: 6) {
            header
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: HeaderHeightKey.self, value: geo.size.height)
                    }
                }

            ScrollView(.vertical, showsIndicators: false) {
                TopPinnedColumnLayout(spacing: PanelLayoutMetrics.cardSpacing) {
                    serviceCard
                    nodesCard
                    topologyCard

                    if let message = monitor.errorMessage {
                        inlineErrorCard(message)
                            .background {
                                GeometryReader { geo in
                                    Color.clear.preference(key: ErrorHeightKey.self, value: geo.size.height)
                                }
                            }
                    }
                }
            }
            .frame(height: max(1, displayedBodyHeight))

            serviceControlsFooter
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: FooterHeightKey.self, value: geo.size.height)
                    }
                }
        }
        .padding(PanelLayoutMetrics.panelPadding)
        .frame(width: PanelLayoutMetrics.panelWidth)
        .preferredColorScheme(settings.appearance.colorScheme)
        .onPreferenceChange(HeaderHeightKey.self) { headerH in
            updateChromeHeight(header: headerH, footer: nil)
        }
        .onPreferenceChange(FooterHeightKey.self) { footerH in
            updateChromeHeight(header: nil, footer: footerH)
        }
        .onPreferenceChange(ErrorHeightKey.self) { errH in
            if abs(measuredErrorHeight - errH) > 0.4 {
                measuredErrorHeight = errH
                publishMetrics()
            }
        }
        .onPreferenceChange(SectionDetailHeightKey.self) { dict in
            if let s = dict[.service], abs(serviceDetailHeight - s) > 0.4 {
                serviceDetailHeight = s
                if monitor.serviceExpanded {
                    disclosureMotion.synchronize(.service, to: s)
                }
            }
            if let n = dict[.nodes], abs(nodesDetailHeight - n) > 0.4 {
                nodesDetailHeight = n
                if monitor.nodesExpanded {
                    disclosureMotion.synchronize(.nodes, to: n)
                }
            }
            if let t = dict[.topology], abs(topologyDetailHeight - t) > 0.4 {
                topologyDetailHeight = t
                if monitor.topologyExpanded {
                    disclosureMotion.synchronize(.topology, to: t)
                }
            }
            publishMetrics()
        }
        .onAppear {
            syncDisclosuresIfNeeded()
        }
        .onChange(of: monitor.serviceExpanded) { expanded in
            disclosureMotion.synchronize(.service, to: expanded ? serviceDetailHeight : 0)
            publishMetrics()
        }
        .onChange(of: monitor.nodesExpanded) { expanded in
            disclosureMotion.synchronize(.nodes, to: expanded ? nodesDetailHeight : 0)
            publishMetrics()
        }
        .onChange(of: monitor.topologyExpanded) { expanded in
            disclosureMotion.synchronize(.topology, to: expanded ? topologyDetailHeight : 0)
            publishMetrics()
        }
    }

    private func syncDisclosuresIfNeeded() {
        guard !didInitialSync else { return }
        didInitialSync = true
        disclosureMotion.synchronize(.service, to: monitor.serviceExpanded ? serviceDetailHeight : 0)
        disclosureMotion.synchronize(.nodes, to: monitor.nodesExpanded ? nodesDetailHeight : 0)
        disclosureMotion.synchronize(.topology, to: monitor.topologyExpanded ? topologyDetailHeight : 0)
        publishMetrics()
    }

    private func updateChromeHeight(header: CGFloat?, footer: CGFloat?) {
        var changed = false
        if let header, abs(measuredHeaderHeight - header) > 0.5 {
            measuredHeaderHeight = header
            changed = true
        }
        if let footer, abs(measuredFooterHeight - footer) > 0.5 {
            measuredFooterHeight = footer
            changed = true
        }
        if changed {
            publishMetrics()
        }
    }

    private func targetWindowHeight(
        serviceExpanded: Bool,
        nodesExpanded: Bool,
        topologyExpanded: Bool
    ) -> CGFloat {
        let baseHeaders = PanelLayoutMetrics.rowHeaderHeight * 3 + PanelLayoutMetrics.cardSpacing * 2
        let errorPart = monitor.errorMessage != nil ? (measuredErrorHeight + PanelLayoutMetrics.cardSpacing) : 0
        let targetBody = baseHeaders
            + errorPart
            + (serviceExpanded ? serviceDetailHeight : 0)
            + (nodesExpanded ? nodesDetailHeight : 0)
            + (topologyExpanded ? topologyDetailHeight : 0)
        let cappedBody = min(targetBody, maxBodyViewportHeight)
        return measuredChromeHeight + cappedBody
    }

    private func publishMetrics() {
        onMetricsChange(
            PanelSizeMetrics(
                bodyNaturalHeight: naturalExpandedBodyHeight,
                chromeHeight: measuredChromeHeight,
                sectionHeights: MenuBarSectionHeights(
                    service: serviceDetailHeight,
                    nodes: nodesDetailHeight,
                    topology: topologyDetailHeight
                )
            )
        )
    }

    // MARK: - Top Header

    private var header: some View {
        let dotColor = palette.severityTint(for: monitor.health.severity)

        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: dotColor.opacity(0.65), radius: 3.5)

                Text("EASYTIER · LIVE")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(palette.secondaryText)

                if let domain = monitor.serviceDomain {
                    Text(domain.shortName)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(palette.captionText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(palette.trackFill, in: Capsule())
                }

                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .accessibilityHint("双击展开或收起全部模块")
            .onTapGesture(count: 2) {
                toggleAllWithAnimation()
            }

            HStack(spacing: 2) {
                Button {
                    monitor.refreshNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(monitor.isRefreshing ? .degrees(360) : .zero)
                        .animation(
                            monitor.isRefreshing
                                ? .linear(duration: 0.75).repeatForever(autoreverses: false)
                                : .default,
                            value: monitor.isRefreshing
                        )
                }
                .buttonStyle(QuickIconButtonStyle(tint: palette.secondaryText, active: false, palette: palette))
                .accessibilityLabel("立即刷新")
                .disabled(monitor.isRefreshing)

                Button {
                    onTogglePin()
                } label: {
                    Image(systemName: monitor.isPanelPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(
                    QuickIconButtonStyle(
                        tint: palette.secondaryText,
                        active: monitor.isPanelPinned,
                        palette: palette
                    )
                )
                .accessibilityLabel(monitor.isPanelPinned ? "取消钉住面板" : "钉住为悬浮窗")

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(QuickIconButtonStyle(tint: palette.secondaryText, active: false, palette: palette))
                .accessibilityLabel("偏好设置")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    // MARK: - Service / Local Node Card

    private var serviceCard: some View {
        let accent = palette.severityTint(for: monitor.health.severity)

        return TopPinnedColumnLayout(spacing: 0) {
            ServiceCardHeader(
                monitor: monitor,
                palette: palette,
                accent: accent,
                expanded: monitor.serviceExpanded
            ) {
                let nextExpanded = !monitor.serviceExpanded
                animatePanelExpansion(
                    PanelExpansionRequest(
                        disclosures: [.service: nextExpanded ? serviceDetailHeight : 0],
                        targetWindowHeight: targetWindowHeight(
                            serviceExpanded: nextExpanded,
                            nodesExpanded: monitor.nodesExpanded,
                            topologyExpanded: monitor.topologyExpanded
                        )
                    )
                )
                monitor.toggleServiceExpansion()
            }

            RevealViewportLayout(height: disclosureMotion.presentation.serviceHeight) {
                VStack(spacing: 8) {
                    Rectangle()
                        .fill(palette.rowSeparator(for: .service, accentOverride: accent))
                        .frame(height: 0.75)

                    MetricDetailGrid(
                        items: localServiceTiles,
                        palette: palette,
                        onCopy: { monitor.copyToPasteboard($0) }
                    )
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: SectionDetailHeightKey.self,
                            value: [.service: geo.size.height]
                        )
                    }
                }
            }
            .opacity(disclosureMotion.presentation.serviceHeight > 1 ? 1 : 0)
            .clipped()
            .allowsHitTesting(monitor.serviceExpanded)
            .accessibilityHidden(!monitor.serviceExpanded)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .themedCard(palette: palette, module: .service, accentOverride: accent)
    }

    private var localServiceTiles: [DetailTileItem] {
        let local = monitor.localPeer
        let localIP = local?.cleanIPv4 ?? "—"
        let pidText = monitor.pid.map(String.init) ?? "—"
        let domainText = monitor.serviceDomain?.shortName ?? "未检测到"
        let summaryText = monitor.remotePeers.isEmpty
            ? "无远程节点"
            : "\(monitor.directPeersCount) 直连 · \(monitor.relayedPeersCount) 中继"

        return [
            DetailTileItem(
                id: "local-ip",
                label: "本机 IP",
                value: localIP,
                valueColor: local != nil ? palette.directTint : palette.captionText,
                copyValue: local?.cleanIPv4
            ),
            DetailTileItem(
                id: "local-cidr",
                label: "子网 CIDR",
                value: local?.cleanCIDR ?? "—"
            ),
            DetailTileItem(
                id: "local-nat",
                label: "NAT 类型",
                value: local?.cleanNATType ?? "—",
                valueColor: natColor(local?.cleanNATType)
            ),
            DetailTileItem(
                id: "local-version",
                label: "核心版本",
                value: local?.cleanVersion ?? "—"
            ),
            DetailTileItem(
                id: "service-pid",
                label: "服务 PID",
                value: pidText
            ),
            DetailTileItem(
                id: "service-domain",
                label: "托管方式",
                value: domainText,
                monospaced: false
            ),
            DetailTileItem(
                id: "route-summary",
                label: "连接概况",
                value: summaryText,
                monospaced: false,
                span: 2
            ),
        ]
    }

    // MARK: - Nodes Card

    private var nodesCard: some View {
        let accent = palette.moduleTint(for: .nodes)
        let summary: String = {
            if monitor.remotePeers.isEmpty {
                return monitor.health == .running ? "暂无节点" : "不可用"
            }
            if monitor.relayedPeersCount == 0 {
                return "\(monitor.remotePeers.count) 直连"
            }
            return "\(monitor.directPeersCount) 直连 · \(monitor.relayedPeersCount) 中继"
        }()

        return TopPinnedColumnLayout(spacing: 0) {
            NodesCardHeader(
                monitor: monitor,
                settings: settings,
                palette: palette,
                accent: accent,
                summary: summary,
                expanded: monitor.nodesExpanded
            ) {
                let nextExpanded = !monitor.nodesExpanded
                animatePanelExpansion(
                    PanelExpansionRequest(
                        disclosures: [.nodes: nextExpanded ? nodesDetailHeight : 0],
                        targetWindowHeight: targetWindowHeight(
                            serviceExpanded: monitor.serviceExpanded,
                            nodesExpanded: nextExpanded,
                            topologyExpanded: monitor.topologyExpanded
                        )
                    )
                )
                monitor.toggleNodesExpansion()
            }

            RevealViewportLayout(height: disclosureMotion.presentation.nodesHeight) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(palette.rowSeparator(for: .nodes))
                        .frame(height: 0.75)
                        .padding(.horizontal, 10)

                    nodesDetailBody
                }
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: SectionDetailHeightKey.self,
                            value: [.nodes: geo.size.height]
                        )
                    }
                }
            }
            .opacity(disclosureMotion.presentation.nodesHeight > 1 ? 1 : 0)
            .clipped()
            .allowsHitTesting(monitor.nodesExpanded)
            .accessibilityHidden(!monitor.nodesExpanded)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .themedCard(palette: palette, module: .nodes)
    }

    @ViewBuilder
    private var nodesDetailBody: some View {
        if monitor.remotePeers.isEmpty {
            emptyState(
                symbol: "dot.radiowaves.left.and.right",
                message: monitor.health == .running ? "暂无远程节点接入" : "节点信息暂不可用"
            )
            .frame(height: 120)
        } else {
            VStack(spacing: 6) {
                if monitor.remotePeers.count >= 3 || !monitor.peerSearchQuery.isEmpty {
                    nodeFilterBar
                }

                let displayedPeers = monitor.filteredSortedRemotePeers
                if displayedPeers.isEmpty {
                    emptyState(symbol: "magnifyingglass", message: "无匹配节点")
                        .frame(height: 112)
                } else {
                    let listContent = LazyVStack(spacing: 0) {
                        ForEach(displayedPeers) { peer in
                            PeerRowView(
                                peer: peer,
                                rate: monitor.peerRates[peer.id],
                                relayDescription: monitor.relayDescription(for: peer),
                                route: monitor.route(for: peer),
                                isExpanded: monitor.expandedPeerIDs.contains(peer.id),
                                palette: palette,
                                onToggleExpand: { monitor.togglePeerExpanded(peer.id) },
                                onCopy: { monitor.copyToPasteboard($0) }
                            )

                            if peer.id != displayedPeers.last?.id {
                                Rectangle()
                                    .fill(palette.rowSeparator(for: .nodes).opacity(0.6))
                                    .frame(height: 0.5)
                                    .padding(.leading, 40)
                                    .padding(.trailing, 10)
                            }
                        }
                    }

                    if displayedPeers.count > 7 {
                        ScrollView(.vertical, showsIndicators: true) {
                            listContent
                        }
                        .frame(height: 340)
                    } else {
                        listContent
                            .frame(minHeight: 168, alignment: .top)
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 6)
        }
    }

    private var nodeFilterBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.captionText)

                TextField("筛选节点 / IP / NAT", text: $monitor.peerSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.primaryText)

                if !monitor.peerSearchQuery.isEmpty {
                    Button {
                        monitor.peerSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.captionText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(palette.trackFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            Menu {
                ForEach(PeerSortOrder.allCases) { order in
                    Button {
                        settings.peerSortOrder = order
                    } label: {
                        if settings.peerSortOrder == order {
                            Label(order.title, systemImage: "checkmark")
                        } else {
                            Text(order.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(settings.peerSortOrder.title)
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(palette.trackFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 10)
    }

    // MARK: - Topology Card

    private var topologyCard: some View {
        let accent = palette.moduleTint(for: .topology)
        let summary = monitor.topologyNodes.isEmpty
            ? "暂无数据"
            : "\(monitor.topologyNodes.count) 节点 · \(monitor.topologyEdges.count) 链路"

        return TopPinnedColumnLayout(spacing: 0) {
            TopologyCardHeader(
                monitor: monitor,
                palette: palette,
                accent: accent,
                summary: summary,
                expanded: monitor.topologyExpanded
            ) {
                let nextExpanded = !monitor.topologyExpanded
                animatePanelExpansion(
                    PanelExpansionRequest(
                        disclosures: [.topology: nextExpanded ? topologyDetailHeight : 0],
                        targetWindowHeight: targetWindowHeight(
                            serviceExpanded: monitor.serviceExpanded,
                            nodesExpanded: monitor.nodesExpanded,
                            topologyExpanded: nextExpanded
                        )
                    )
                )
                monitor.toggleTopologyExpansion()
            }

            RevealViewportLayout(height: disclosureMotion.presentation.topologyHeight) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(palette.rowSeparator(for: .topology))
                        .frame(height: 0.75)
                        .padding(.horizontal, 10)

                    Group {
                        if monitor.topologyNodes.isEmpty {
                            emptyState(
                                symbol: "chart.dots.scatter",
                                message: monitor.topologyError ?? "拓扑信息暂不可用"
                            )
                            .frame(height: 180)
                        } else {
                            TopologyView(monitor: monitor, palette: palette)
                        }
                    }
                    .padding(8)
                }
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: SectionDetailHeightKey.self,
                            value: [.topology: geo.size.height]
                        )
                    }
                }
            }
            .opacity(disclosureMotion.presentation.topologyHeight > 1 ? 1 : 0)
            .clipped()
            .allowsHitTesting(monitor.topologyExpanded)
            .accessibilityHidden(!monitor.topologyExpanded)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .themedCard(palette: palette, module: .topology)
    }

    // MARK: - Error Card & Footer Controls

    private func inlineErrorCard(_ message: String) -> some View {
        let danger = palette.dangerTint
        return HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(danger)

            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button {
                monitor.copyToPasteboard(message)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.captionText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("复制错误信息")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .themedCard(palette: palette, module: .service, accentOverride: danger)
    }

    private var serviceControlsFooter: some View {
        HStack(spacing: 6) {
            if let action = monitor.currentAction {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(action.progressTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 32)
                .themedCard(palette: palette, module: .service)
            } else {
                switch monitor.health {
                case .running, .degraded:
                    if monitor.serviceDomain == .rpcDirect {
                        Button {
                            onOpenSettings()
                        } label: {
                            Label("外部进程托管 · 设置", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(PanelFooterButtonStyle(palette: palette))
                    } else {
                        Button {
                            monitor.restart()
                        } label: {
                            Label("重启服务", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(PanelFooterButtonStyle(palette: palette, accentTint: palette.moduleTint(for: .nodes)))

                        Button {
                            monitor.stop()
                        } label: {
                            Label("停止服务", systemImage: "stop.fill")
                        }
                        .buttonStyle(PanelFooterButtonStyle(palette: palette, accentTint: palette.dangerTint))
                    }
                case .stopped:
                    Button {
                        monitor.start()
                    } label: {
                        Label("启动服务", systemImage: "play.fill")
                    }
                    .buttonStyle(PanelFooterButtonStyle(palette: palette, accentTint: palette.directTint))

                    Button {
                        onOpenSettings()
                    } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                    .buttonStyle(PanelFooterButtonStyle(palette: palette))
                case .checking:
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text("正在检测 EasyTier 服务")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.secondaryText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .themedCard(palette: palette, module: .service)
                case .notInstalled:
                    Button {
                        monitor.refreshNow()
                    } label: {
                        Label("重新检测", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(PanelFooterButtonStyle(palette: palette, accentTint: palette.moduleTint(for: .nodes)))

                    Button {
                        onOpenSettings()
                    } label: {
                        Label("配置服务", systemImage: "gearshape")
                    }
                    .buttonStyle(PanelFooterButtonStyle(palette: palette))
                }

                Button {
                    monitor.quit()
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 34, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PanelFooterCompactIconStyle(palette: palette))
                .accessibilityLabel("退出 EasyTier 状态")
            }
        }
    }

    // MARK: - Helpers

    private func toggleAllWithAnimation() {
        let allExpanded = monitor.serviceExpanded && monitor.nodesExpanded && monitor.topologyExpanded
        let targetExpanded = !allExpanded
        animatePanelExpansion(
            PanelExpansionRequest(
                disclosures: [
                    .service: targetExpanded ? serviceDetailHeight : 0,
                    .nodes: targetExpanded ? nodesDetailHeight : 0,
                    .topology: targetExpanded ? topologyDetailHeight : 0,
                ],
                targetWindowHeight: targetWindowHeight(
                    serviceExpanded: targetExpanded,
                    nodesExpanded: targetExpanded,
                    topologyExpanded: targetExpanded
                )
            )
        )
        monitor.toggleAllSections()
    }

    private func emptyState(symbol: String, message: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(palette.captionText)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func natColor(_ nat: String?) -> Color {
        guard let nat else { return palette.captionText }
        if nat.localizedCaseInsensitiveContains("Symmetric") { return palette.relayTint }
        if nat == "—" || nat.localizedCaseInsensitiveContains("Unknown") { return palette.captionText }
        return palette.directTint
    }
}

// MARK: - Card Headers (36pt Compact Layout)

private struct ServiceCardHeader: View {
    @ObservedObject var monitor: ServiceMonitor
    let palette: PanelPalette
    let accent: Color
    let expanded: Bool
    let action: () -> Void

    @State private var hovering = false

    private var primaryReading: String {
        if let ip = monitor.localPeer?.cleanIPv4, !ip.isEmpty, monitor.health == .running {
            return ip
        }
        return monitor.health.title
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ModuleHeaderIcon(systemName: monitor.health.symbolName, tint: accent, palette: palette)

                HStack(spacing: 6) {
                    Text("本机")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minWidth: PanelLayoutMetrics.titleSlotWidth, alignment: .leading)
                        .lineLimit(1)

                    Text(primaryReading)
                        .font(.system(size: 12.5, weight: .semibold, design: monitor.localPeer != nil ? .monospaced : .default))
                        .monospacedDigit()
                        .foregroundStyle(monitor.health == .running ? palette.valueText : accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .overlay(alignment: .trailing) {
                            RowExpandChevronHint(isVisible: hovering, isExpanded: expanded, palette: palette)
                                .offset(x: 13)
                        }
                }

                Spacer(minLength: 6)

                if monitor.health == .running {
                    PairedHeaderReadings(palette: palette) {
                        MetricLabelPill(
                            title: "上传",
                            value: RateFormatter.format(bytesPerSecond: monitor.totalTxRate),
                            palette: palette
                        )
                        MetricLabelPill(
                            title: "下载",
                            value: RateFormatter.format(bytesPerSecond: monitor.totalRxRate),
                            palette: palette
                        )
                    }
                } else {
                    Text(monitor.health.shortLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.14), in: Capsule())
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .frame(height: PanelLayoutMetrics.rowHeaderHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct NodesCardHeader: View {
    @ObservedObject var monitor: ServiceMonitor
    @ObservedObject var settings: AppSettings
    let palette: PanelPalette
    let accent: Color
    let summary: String
    let expanded: Bool
    let action: () -> Void

    @State private var hovering = false

    private var avgLatencyText: String {
        guard let avg = monitor.averageLatencyMS else { return summary }
        return "\(monitor.remotePeers.count) · \(Int(avg.rounded())) ms"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ModuleHeaderIcon(systemName: "server.rack", tint: accent, palette: palette)

                HStack(spacing: 6) {
                    Text("节点")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minWidth: PanelLayoutMetrics.titleSlotWidth, alignment: .leading)
                        .lineLimit(1)

                    Text(monitor.remotePeers.isEmpty ? summary : avgLatencyText)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.valueText)
                        .lineLimit(1)
                        .overlay(alignment: .trailing) {
                            RowExpandChevronHint(isVisible: hovering, isExpanded: expanded, palette: palette)
                                .offset(x: 13)
                        }
                }

                Spacer(minLength: 6)

                if !monitor.latencyHistory.isEmpty {
                    PanelHistoryChart(
                        samples: monitor.latencyHistory,
                        tint: accent,
                        palette: palette,
                        style: settings.historyChartStyle
                    )
                    .accessibilityLabel("平均延迟历史波动（最近 24 次采样）")
                } else {
                    Text(summary)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.captionText)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
            .frame(height: PanelLayoutMetrics.rowHeaderHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct TopologyCardHeader: View {
    @ObservedObject var monitor: ServiceMonitor
    let palette: PanelPalette
    let accent: Color
    let summary: String
    let expanded: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ModuleHeaderIcon(
                    systemName: "point.3.connected.trianglepath.dotted",
                    tint: accent,
                    palette: palette
                )

                HStack(spacing: 6) {
                    Text("拓扑")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .frame(minWidth: PanelLayoutMetrics.titleSlotWidth, alignment: .leading)
                        .lineLimit(1)

                    Text(summary)
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(palette.valueText)
                        .lineLimit(1)
                        .overlay(alignment: .trailing) {
                            RowExpandChevronHint(isVisible: hovering, isExpanded: expanded, palette: palette)
                                .offset(x: 13)
                        }
                }

                Spacer(minLength: 6)

                if !monitor.remotePeers.isEmpty {
                    let directRatio = Int((Double(monitor.directPeersCount) / Double(monitor.remotePeers.count) * 100).rounded())
                    Text("直连 \(directRatio)%")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(monitor.relayedPeersCount == 0 ? palette.directTint : palette.relayTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.rowGrooveFill, in: Capsule())
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
            .frame(height: PanelLayoutMetrics.rowHeaderHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Interactive Peer Row

private struct PeerRowView: View {
    let peer: Peer
    let rate: PeerTrafficRate?
    let relayDescription: String?
    let route: RouteInfo?
    let isExpanded: Bool
    let palette: PanelPalette
    let onToggleExpand: () -> Void
    let onCopy: (String) -> Void

    @State private var hovering = false

    private var isRelayed: Bool {
        relayDescription != nil || peer.isRelay
    }

    private var accentColor: Color {
        isRelayed ? palette.relayTint : palette.directTint
    }

    private var latencyColor: Color {
        palette.latencyTint(for: peer.numericLatency)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                ZStack {
                    Circle().fill(accentColor.opacity(0.16))
                    Image(systemName: peer.connectionSymbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(peer.displayHostname)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)

                        if !peer.tunnelProto.isEmpty, peer.tunnelProto != "-" {
                            Text(peer.tunnelProto.uppercased())
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }

                    HStack(spacing: 6) {
                        CopyableIPBadge(ip: peer.cleanIPv4, palette: palette, onCopy: onCopy)

                        if let relayDescription {
                            Text(relayDescription)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.relayTint)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 6)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(peer.latMS == "-" ? "—" : "\(peer.latMS) ms")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(latencyColor)

                    if let rate, rate.totalBytesPerSec > 0.5 {
                        Text("↑\(RateFormatter.compactMenuBarRate(bytesPerSecond: rate.txBytesPerSec)) ↓\(RateFormatter.compactMenuBarRate(bytesPerSecond: rate.rxBytesPerSec))")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    } else {
                        Text("↓\(peer.rxBytes)  ↑\(peer.txBytes)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.captionText)
                            .lineLimit(1)
                    }
                }

                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.captionText.opacity(hovering || isExpanded ? 0.85 : 0.25))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(hovering ? palette.trackFill.opacity(0.55) : .clear)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                onToggleExpand()
            }

            if isExpanded {
                MetricDetailGrid(
                    items: peerDetailTiles,
                    palette: palette,
                    onCopy: onCopy
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: isExpanded)
    }

    private var peerDetailTiles: [DetailTileItem] {
        var tiles: [DetailTileItem] = [
            DetailTileItem(
                id: "ip",
                label: "IP 地址",
                value: peer.cleanIPv4,
                copyValue: peer.cleanIPv4
            ),
            DetailTileItem(
                id: "loss",
                label: "丢包率",
                value: peer.lossRate == "-" ? "—" : peer.lossRate,
                valueColor: (peer.numericLossPercent ?? 0) > 1 ? palette.relayTint : palette.directTint
            ),
            DetailTileItem(
                id: "nat",
                label: "NAT 类型",
                value: peer.cleanNATType,
                valueColor: peer.cleanNATType.localizedCaseInsensitiveContains("Symmetric")
                    ? palette.relayTint
                    : palette.secondaryText
            ),
            DetailTileItem(
                id: "version",
                label: "版本",
                value: peer.cleanVersion
            ),
            DetailTileItem(
                id: "rx",
                label: "累计接收",
                value: peer.rxBytes
            ),
            DetailTileItem(
                id: "tx",
                label: "累计发送",
                value: peer.txBytes
            ),
        ]

        if let route, route.isRelayed {
            tiles.append(
                DetailTileItem(
                    id: "route",
                    label: "中继路由",
                    value: "经 \(route.nextHopHostname) (\(route.pathLength) 跳 · \(route.pathLatency) ms)",
                    valueColor: palette.relayTint,
                    monospaced: false,
                    span: 2
                )
            )
        }
        return tiles
    }
}

private struct PanelFooterCompactIconStyle: ButtonStyle {
    let palette: PanelPalette
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let radius = max(9, palette.style.rowRadius - 1)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        let base = configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)

        if #available(macOS 26.0, *), palette.style == .liquidVivid {
            base.glassEffect(.regular.tint(palette.accentSecondary.opacity(hovering ? 0.18 : 0.05)).interactive(), in: shape)
        } else {
            base
                .background {
                    ZStack {
                        PanelRowMaterial(cornerRadius: radius).opacity(0.7)
                        shape.fill(palette.secondaryText.opacity(configuration.isPressed ? 0.18 : (hovering ? 0.10 : 0.03)))
                    }
                    .clipShape(shape)
                }
                .overlay {
                    shape.strokeBorder(palette.cardBorderColor, lineWidth: 0.6)
                }
        }
    }
}

// MARK: - PreferenceKeys

private struct HeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 26
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct FooterHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 32
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct ErrorHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

private struct SectionDetailHeightKey: PreferenceKey {
    static var defaultValue: [PanelDisclosure: CGFloat] = [:]
    static func reduce(value: inout [PanelDisclosure: CGFloat], nextValue: () -> [PanelDisclosure: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}
