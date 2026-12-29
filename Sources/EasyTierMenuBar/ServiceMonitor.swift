import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
final class ServiceMonitor: ObservableObject {
    @Published private(set) var health: ServiceHealth = .checking
    @Published private(set) var serviceDomain: ServiceDomain?
    @Published private(set) var detectedCLIPath: String?
    @Published private(set) var peers: [Peer] = []
    @Published private(set) var topologyNodes: [TopologyNode] = []
    @Published private(set) var routes: [RouteInfo] = []
    @Published private(set) var pid: Int?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var errorMessage: String?
    @Published private(set) var topologyError: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var currentAction: ServiceControlAction?

    // Real-time rate & history tracking
    @Published private(set) var peerRates: [String: PeerTrafficRate] = [:]
    @Published private(set) var totalRxRate: Double = 0
    @Published private(set) var totalTxRate: Double = 0
    @Published private(set) var latencyHistory: [Double] = []
    @Published private(set) var throughputHistory: [Double] = []

    // Interactive UI state
    @Published var hoveredTopologyNodeID: String?
    @Published var selectedTopologyNodeID: String?
    @Published var serviceExpanded: Bool
    @Published var nodesExpanded: Bool
    @Published var topologyExpanded: Bool
    @Published var expandedPeerIDs: Set<String> = []
    @Published var peerSearchQuery = ""
    @Published var isPanelPinned = false

    // Login item status
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginRequiresApproval = false
    @Published private(set) var launchAtLoginError: String?

    let settings: AppSettings

    private var pollingTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var isPanelVisible = false
    private var expansionAnimationDeadline = Date.distantPast
    private var previousByteSamples: [String: (rx: UInt64, tx: UInt64, time: Date)] = [:]
    private var settingsCancellables: Set<AnyCancellable> = []

    private let maxHistoryPoints = 24

    init(settings: AppSettings? = nil) {
        let resolvedSettings = settings ?? AppSettings()
        self.settings = resolvedSettings
        self.serviceExpanded = resolvedSettings.defaultServiceExpanded
        self.nodesExpanded = resolvedSettings.defaultNodesExpanded
        self.topologyExpanded = resolvedSettings.defaultTopologyExpanded
        refreshLaunchAtLoginStatus()
        observeSettings()
    }

    deinit {
        pollingTask?.cancel()
        refreshTask?.cancel()
    }

    // MARK: - Derived Network Properties

    var localPeer: Peer? { peers.first(where: \.isLocal) }
    var remotePeers: [Peer] { peers.filter { !$0.isLocal } }

    var directPeersCount: Int {
        remotePeers.filter { !isPeerRelayed($0) }.count
    }

    var relayedPeersCount: Int {
        remotePeers.filter { isPeerRelayed($0) }.count
    }

    var averageLatencyMS: Double? {
        let latencies = remotePeers.compactMap(\.numericLatency)
        guard !latencies.isEmpty else { return nil }
        return latencies.reduce(0, +) / Double(latencies.count)
    }

    /// Health score (0...100) driving the menu bar status ring arc.
    var menuBarRingScore: Double {
        switch health {
        case .notInstalled, .stopped:
            return 0
        case .checking:
            return 12
        case .degraded:
            return 22
        case .running:
            guard !remotePeers.isEmpty else { return 100 }
            let directRatio = Double(directPeersCount) / Double(remotePeers.count)
            let latencyPenalty: Double
            if let avg = averageLatencyMS {
                latencyPenalty = min(25, max(0, (avg - 35) * 0.25))
            } else {
                latencyPenalty = 0
            }
            return max(18, min(100, 45 + directRatio * 55 - latencyPenalty))
        }
    }

    var menuBarRingSeverity: MonitorSeverity {
        switch health {
        case .notInstalled, .checking: return .neutral
        case .stopped: return .critical
        case .degraded: return .warning
        case .running:
            if remotePeers.isEmpty { return .calm }
            if relayedPeersCount > 0 && directPeersCount == 0 { return .warning }
            if let avg = averageLatencyMS, avg > 150 { return .warning }
            return .calm
        }
    }

    var filteredSortedRemotePeers: [Peer] {
        let query = peerSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [Peer]
        if query.isEmpty {
            filtered = remotePeers
        } else {
            filtered = remotePeers.filter { peer in
                peer.displayHostname.localizedCaseInsensitiveContains(query)
                    || peer.cleanIPv4.localizedCaseInsensitiveContains(query)
                    || peer.tunnelProto.localizedCaseInsensitiveContains(query)
                    || peer.cleanNATType.localizedCaseInsensitiveContains(query)
            }
        }

        switch settings.peerSortOrder {
        case .defaultOrder:
            return filtered
        case .latency:
            return filtered.sorted {
                ($0.numericLatency ?? .greatestFiniteMagnitude) < ($1.numericLatency ?? .greatestFiniteMagnitude)
            }
        case .traffic:
            return filtered.sorted {
                let lhsRate = peerRates[$0.id]?.totalBytesPerSec ?? 0
                let rhsRate = peerRates[$1.id]?.totalBytesPerSec ?? 0
                if lhsRate != rhsRate { return lhsRate > rhsRate }
                let lhsTotal = ($0.rxByteCount ?? 0) + ($0.txByteCount ?? 0)
                let rhsTotal = ($1.rxByteCount ?? 0) + ($1.txByteCount ?? 0)
                return lhsTotal > rhsTotal
            }
        case .hostname:
            return filtered.sorted {
                $0.displayHostname.localizedStandardCompare($1.displayHostname) == .orderedAscending
            }
        }
    }

    func isPeerRelayed(_ peer: Peer) -> Bool {
        peer.isRelay || relayDescription(for: peer) != nil
    }

    func route(for peer: Peer) -> RouteInfo? {
        routes.first(where: { normalizedIP($0.ipv4) == peer.cleanIPv4 })
    }

    var localTopologyNodeID: String? {
        guard let localIP = localPeer?.cleanIPv4 else { return nil }
        return topologyNodes.first { normalizedIP($0.ipv4) == localIP }?.nodeID
    }

    var topologyEdges: [TopologyEdge] {
        var edges: [String: TopologyEdge] = [:]
        for node in topologyNodes {
            for peer in node.directPeers where peer.nodeID != node.nodeID {
                let ids = [node.nodeID, peer.nodeID].sorted()
                let key = ids.joined(separator: "|")
                let latency = edges[key].map { min($0.latencyMS, peer.latencyMS) } ?? peer.latencyMS
                edges[key] = TopologyEdge(
                    firstNodeID: ids[0],
                    secondNodeID: ids[1],
                    latencyMS: latency
                )
            }
        }
        return edges.values.sorted { $0.id < $1.id }
    }

    var relayedNodeIDs: Set<String> {
        let relayedIPs = Set(routes.filter(\.isRelayed).map { normalizedIP($0.ipv4) })
        return Set(topologyNodes.filter { relayedIPs.contains(normalizedIP($0.ipv4)) }.map(\.nodeID))
    }

    var relayEdgeIDs: Set<String> {
        guard let localID = localTopologyNodeID else { return [] }
        var result: Set<String> = []

        for route in routes where route.isRelayed {
            guard let target = topologyNode(matchingIP: route.ipv4),
                  let nextHop = topologyNode(matchingIP: route.nextHopIPv4) else { continue }

            result.insert(edgeID(localID, nextHop.nodeID))
            if let path = shortestPath(from: nextHop.nodeID, to: target.nodeID, excluding: [localID]) {
                for pair in zip(path, path.dropFirst()) {
                    result.insert(edgeID(pair.0, pair.1))
                }
            }
        }
        return result
    }

    func relayDescription(for peer: Peer) -> String? {
        guard let route = route(for: peer), route.isRelayed else { return nil }
        return "经 \(route.nextHopHostname) 中继"
    }

    // MARK: - Lifecycle & Polling

    private func observeSettings() {
        settings.$serviceLabel
            .dropFirst()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshNow()
            }
            .store(in: &settingsCancellables)

        settings.$rpcPortal
            .dropFirst()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshNow()
            }
            .store(in: &settingsCancellables)

        settings.$customCLIPath
            .dropFirst()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshNow()
            }
            .store(in: &settingsCancellables)

        settings.$activePollingInterval
            .dropFirst()
            .sink { [weak self] _ in
                self?.restartPollingLoop()
            }
            .store(in: &settingsCancellables)

        settings.$backgroundPollingInterval
            .dropFirst()
            .sink { [weak self] _ in
                self?.restartPollingLoop()
            }
            .store(in: &settingsCancellables)
    }

    func panelDidAppear() {
        isPanelVisible = true
        refreshLaunchAtLoginStatus()
        restartPollingLoop()
    }

    func refreshOnLaunch() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            await self?.refresh(includeTopology: true)
            self?.refreshTask = nil
            self?.restartPollingLoop()
        }
    }

    func panelDidDisappear() {
        isPanelVisible = false
        hoveredTopologyNodeID = nil
        selectedTopologyNodeID = nil
        restartPollingLoop()
    }

    private func restartPollingLoop() {
        pollingTask?.cancel()
        pollingTask = nil

        if isPanelVisible {
            let interval = max(1.0, settings.activePollingInterval)
            pollingTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refresh(includeTopology: true)
                    try? await Task.sleep(for: .seconds(interval))
                }
            }
        } else if settings.backgroundPollingInterval > 0 {
            let interval = max(5.0, settings.backgroundPollingInterval)
            pollingTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(interval))
                while !Task.isCancelled {
                    await self?.refresh(includeTopology: false)
                    try? await Task.sleep(for: .seconds(interval))
                }
            }
        }
    }

    func refreshNow() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            await self?.refresh(includeTopology: true)
            self?.refreshTask = nil
        }
    }

    // MARK: - Actions

    func start() { perform(.start) }
    func stop() { perform(.stop) }
    func restart() { perform(.restart) }

    func toggleServiceExpansion() {
        beginExpansionAnimation()
        serviceExpanded.toggle()
    }

    func toggleNodesExpansion() {
        beginExpansionAnimation()
        nodesExpanded.toggle()
    }

    func toggleTopologyExpansion() {
        beginExpansionAnimation()
        topologyExpanded.toggle()
    }

    func toggleAllSections() {
        beginExpansionAnimation()
        let allExpanded = serviceExpanded && nodesExpanded && topologyExpanded
        let target = !allExpanded
        serviceExpanded = target
        nodesExpanded = target
        topologyExpanded = target
    }

    func togglePeerExpanded(_ peerID: String) {
        if expandedPeerIDs.contains(peerID) {
            expandedPeerIDs.remove(peerID)
        } else {
            expandedPeerIDs.insert(peerID)
        }
    }

    func copyToPasteboard(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "—" else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(trimmed, forType: .string)
    }

    var isExpansionAnimating: Bool {
        Date() < expansionAnimationDeadline
    }

    func beginExpansionAnimation(duration: TimeInterval = 0.42) {
        expansionAnimationDeadline = Date().addingTimeInterval(duration)
    }

    private func perform(_ action: ServiceControlAction) {
        guard currentAction == nil else { return }
        currentAction = action
        errorMessage = nil
        let targetDomain = serviceDomain

        Task { [weak self] in
            guard let self else { return }
            let service = makeService()
            let result = await service.perform(action, domain: targetDomain)

            switch result {
            case .success:
                let expectsRunning = action != .stop
                for _ in 0..<6 {
                    try? await Task.sleep(for: .milliseconds(450))
                    await refresh(includeTopology: isPanelVisible)
                    if (health == .running) == expectsRunning || health == .degraded {
                        break
                    }
                }
            case .failure(let error):
                errorMessage = error.message
            }
            currentAction = nil
        }
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        let service = SMAppService.mainApp

        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            launchAtLoginError = conciseLoginItemError(error)
        }

        refreshLaunchAtLoginStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - Snapshot Application & Telemetry

    private func makeService() -> EasyTierService {
        EasyTierService(
            serviceLabel: settings.effectiveServiceLabel,
            rpcPortal: settings.effectiveRPCPortal,
            customCLIPath: settings.customCLIPath
        )
    }

    private func refresh(includeTopology: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let service = makeService()
        let snapshot = await service.snapshot(includeTopology: includeTopology)

        while isExpansionAnimating {
            let remaining = expansionAnimationDeadline.timeIntervalSinceNow
            guard remaining > 0 else { break }
            try? await Task.sleep(for: .seconds(remaining))
        }

        let now = Date()
        pid = snapshot.pid
        serviceDomain = snapshot.serviceDomain
        detectedCLIPath = snapshot.cliPath
        peers = snapshot.peers
        if includeTopology || !snapshot.isRunning {
            topologyNodes = snapshot.topologyNodes
            routes = snapshot.routes
            topologyError = snapshot.topologyError
        }
        errorMessage = snapshot.errorMessage
        lastUpdated = now

        if !snapshot.isInstalled {
            health = .notInstalled
            resetTelemetry()
        } else if !snapshot.isRunning {
            health = .stopped
            resetTelemetry()
        } else if snapshot.errorMessage != nil {
            health = .degraded
            resetRatesOnly()
        } else {
            health = .running
            updateTrafficRatesAndHistory(for: snapshot.peers, at: now)
        }
    }

    private func resetTelemetry() {
        previousByteSamples.removeAll()
        peerRates.removeAll()
        totalRxRate = 0
        totalTxRate = 0
    }

    private func resetRatesOnly() {
        peerRates.removeAll()
        totalRxRate = 0
        totalTxRate = 0
    }

    private func updateTrafficRatesAndHistory(for currentPeers: [Peer], at now: Date) {
        var nextRates: [String: PeerTrafficRate] = [:]
        var nextSamples: [String: (rx: UInt64, tx: UInt64, time: Date)] = [:]
        var rxSum: Double = 0
        var txSum: Double = 0

        for peer in currentPeers where !peer.isLocal {
            guard let rx = peer.rxByteCount, let tx = peer.txByteCount else { continue }
            nextSamples[peer.id] = (rx: rx, tx: tx, time: now)

            if let prev = previousByteSamples[peer.id] {
                let dt = now.timeIntervalSince(prev.time)
                if dt >= 0.3 {
                    let rxRate = rx >= prev.rx ? Double(rx - prev.rx) / dt : 0
                    let txRate = tx >= prev.tx ? Double(tx - prev.tx) / dt : 0
                    nextRates[peer.id] = PeerTrafficRate(rxBytesPerSec: rxRate, txBytesPerSec: txRate)
                    rxSum += rxRate
                    txSum += txRate
                } else if let oldRate = peerRates[peer.id] {
                    nextRates[peer.id] = oldRate
                    rxSum += oldRate.rxBytesPerSec
                    txSum += oldRate.txBytesPerSec
                }
            }
        }

        previousByteSamples = nextSamples
        peerRates = nextRates
        totalRxRate = rxSum
        totalTxRate = txSum

        if let avgLatency = averageLatencyMS {
            latencyHistory = appendHistory(latencyHistory, value: avgLatency)
        } else {
            latencyHistory = appendHistory(latencyHistory, value: 0)
        }

        // Store KB/s in throughput history for compact sparklines.
        throughputHistory = appendHistory(throughputHistory, value: (rxSum + txSum) / 1_000.0)
    }

    private func appendHistory(_ existing: [Double], value: Double) -> [Double] {
        var updated = existing
        updated.append(max(0, value))
        if updated.count > maxHistoryPoints {
            updated.removeFirst(updated.count - maxHistoryPoints)
        }
        return updated
    }

    private func refreshLaunchAtLoginStatus() {
        switch SMAppService.mainApp.status {
        case .enabled:
            launchAtLoginEnabled = true
            launchAtLoginRequiresApproval = false
        case .requiresApproval:
            launchAtLoginEnabled = true
            launchAtLoginRequiresApproval = true
        case .notRegistered:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
        case .notFound:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
            launchAtLoginError = "macOS 无法找到当前应用的登录项"
        @unknown default:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
        }
    }

    private func conciseLoginItemError(_ error: Error) -> String {
        let message = (error as NSError).localizedDescription
        return String(message.prefix(160))
    }

    private func normalizedIP(_ value: String) -> String {
        value.split(separator: "/").first.map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? value
    }

    private func topologyNode(matchingIP ip: String) -> TopologyNode? {
        let target = normalizedIP(ip)
        return topologyNodes.first { normalizedIP($0.ipv4) == target }
    }

    private func edgeID(_ first: String, _ second: String) -> String {
        [first, second].sorted().joined(separator: "|")
    }

    private func shortestPath(from start: String, to target: String, excluding excluded: Set<String>) -> [String]? {
        guard start != target else { return [start] }
        var queue: [[String]] = [[start]]
        var visited = excluded
        visited.insert(start)

        while !queue.isEmpty {
            let path = queue.removeFirst()
            guard let current = path.last,
                  let node = topologyNodes.first(where: { $0.nodeID == current }) else { continue }

            for neighbor in node.directPeers.map(\.nodeID) where !visited.contains(neighbor) {
                let nextPath = path + [neighbor]
                if neighbor == target { return nextPath }
                visited.insert(neighbor)
                queue.append(nextPath)
            }
        }
        return nil
    }
}
