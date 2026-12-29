import AppKit
import Foundation
import SwiftUI
import Testing
@testable import EasyTierMenuBar

@Suite("EasyTier models & utilities")
struct ModelsTests {
    @Test("Peer JSON decoding and relay classification")
    func peerJSONDecodingAndConnectionType() throws {
        let json = #"""
        [{
          "cidr":"10.1.1.2/24","ipv4":"10.1.1.2/24","hostname":"node-a",
          "cost":"relay(2)","lat_ms":"32.50","loss_rate":"1.2%",
          "rx_bytes":"1 kB","tx_bytes":"2 kB","tunnel_proto":"tcp",
          "nat_type":"Symmetric","id":"42","version":"2.6.4"
        }]
        """#

        let peers = try JSONDecoder().decode([Peer].self, from: Data(json.utf8))
        #expect(peers.count == 1)
        #expect(peers[0].isRelay)
        #expect(peers[0].connectionLabel == "中继")
        #expect(peers[0].numericLatency == 32.5)
        #expect(peers[0].cleanIPv4 == "10.1.1.2")
        #expect(peers[0].numericLossPercent == 1.2)
        #expect(peers[0].cleanNATType == "Symmetric")
        #expect(peers[0].cleanVersion == "2.6.4")
    }

    @Test("Local peer classification")
    func localPeerClassification() {
        let peer = Peer(
            cidr: "10.1.1.1/24", ipv4: "10.1.1.1", hostname: "mac",
            cost: "Local", latMS: "-", lossRate: "-", rxBytes: "-",
            txBytes: "-", tunnelProto: "-", natType: "Unknown",
            id: "1", version: "2.6.4"
        )
        #expect(peer.isLocal)
        #expect(peer.connectionLabel == "本机")
        #expect(peer.cleanIPv4 == "10.1.1.1")
    }

    @Test("Topology and route JSON decoding")
    func topologyAndRouteDecoding() throws {
        let topologyJSON = #"""
        [{
          "node_id":"1","hostname":"local","ipv4":"10.1.1.1/24",
          "direct_peers":[{
            "node_id":"2","hostname":"relay","ipv4":"10.1.1.2/24","latency_ms":12
          }]
        }]
        """#
        let routeJSON = #"""
        [{
          "ipv4":"10.1.1.3/24","hostname":"target",
          "next_hop_ipv4":"10.1.1.2/24","next_hop_hostname":"relay",
          "path_len":2,"path_latency":30
        }]
        """#

        let nodes = try JSONDecoder().decode([TopologyNode].self, from: Data(topologyJSON.utf8))
        let routes = try JSONDecoder().decode([RouteInfo].self, from: Data(routeJSON.utf8))
        #expect(nodes[0].directPeers[0].latencyMS == 12)
        #expect(routes[0].isRelayed)
        #expect(routes[0].nextHopHostname == "relay")
    }

    @Test("Topology node falls back to IP when hostname is empty")
    func topologyNodeDisplayNameFallback() {
        let node = TopologyNode(
            nodeID: "123456789",
            hostname: "   ",
            ipv4: "10.1.1.9/24",
            directPeers: []
        )
        #expect(node.displayName == "10.1.1.9")
    }

    @Test("Topology excludes incomplete nodes not present in local peers")
    func topologyFiltersIncompleteGlobalNodes() {
        let activePeer = Peer(
            cidr: "10.1.1.1/24", ipv4: "10.1.1.1", hostname: "local",
            cost: "Local", latMS: "-", lossRate: "-", rxBytes: "-",
            txBytes: "-", tunnelProto: "-", natType: "Unknown",
            id: "1", version: "2.6.4"
        )
        let nodes = [
            TopologyNode(
                nodeID: "1", hostname: "local", ipv4: "10.1.1.1/24",
                directPeers: [
                    DirectPeer(nodeID: "2", hostname: "", ipv4: "", latencyMS: 30)
                ]
            ),
            TopologyNode(
                nodeID: "2", hostname: "", ipv4: "", directPeers: []
            )
        ]

        let filtered = TopologySanitizer.currentNodes(nodes, activePeers: [activePeer])
        #expect(filtered.map(\.nodeID) == ["1"])
        #expect(filtered[0].directPeers.isEmpty)
    }

    @Test("ByteCountParser parses SI and IEC units accurately")
    func byteCountParsing() {
        #expect(ByteCountParser.parse("512 B") == 512)
        #expect(ByteCountParser.parse("1 kB") == 1_000)
        #expect(ByteCountParser.parse("2 KiB") == 2_048)
        #expect(ByteCountParser.parse("1.5 MB") == 1_500_000)
        #expect(ByteCountParser.parse("1 MiB") == 1_048_576)
        #expect(ByteCountParser.parse("1,024 B") == 1_024)
        #expect(ByteCountParser.parse("-") == nil)
        #expect(ByteCountParser.parse("") == nil)
    }

    @Test("RateFormatter formats readable and compact rates")
    func rateFormatting() {
        #expect(RateFormatter.format(bytesPerSecond: 0) == "0 B/s")
        #expect(RateFormatter.format(bytesPerSecond: 640) == "640 B/s")
        #expect(RateFormatter.format(bytesPerSecond: 12_500) == "12.5 KB/s")
        #expect(RateFormatter.format(bytesPerSecond: 2_450_000) == "2.45 MB/s")
        #expect(RateFormatter.format(bytesPerSecond: -1) == "—")
        #expect(RateFormatter.compactMenuBarRate(bytesPerSecond: 15_400) == "15K")
        #expect(RateFormatter.compactMenuBarRate(bytesPerSecond: 2_300_000) == "2.3M")
    }

    @Test("PanelWashRenderer generates wash images for all presets and schemes")
    @MainActor
    func washGenerationAcrossPresets() {
        for preset in ColorPalettePreset.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let palette = PanelPalette(
                    colorScheme: scheme,
                    style: .liquidVivid,
                    preset: preset,
                    intensity: .vivid
                )
                let image = PanelWashRenderer.washImage(for: palette)
                #expect(image != nil)
                #expect(image?.width == 44)
                #expect(image?.height == 56)
            }
        }
    }

    @Test("AppSettings persists preferences and resets appearance defaults")
    @MainActor
    func settingsPersistenceAndReset() {
        let suiteName = "dev.rayhua.EasyTierMenuBar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.panelStyle == .liquidVivid)
        #expect(settings.colorPalette == .waterLilies)

        settings.panelStyle = .aura
        settings.colorPalette = .haystacks
        settings.colorIntensity = .intense
        settings.serviceLabel = "custom.easytier"
        settings.rpcPortal = "127.0.0.1:15999"

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.panelStyle == .aura)
        #expect(reloaded.colorPalette == .haystacks)
        #expect(reloaded.colorIntensity == .intense)
        #expect(reloaded.effectiveServiceLabel == "custom.easytier")
        #expect(reloaded.effectiveRPCPortal == "127.0.0.1:15999")

        reloaded.resetAppearanceDefaults()
        #expect(reloaded.panelStyle == .liquidVivid)
        #expect(reloaded.colorPalette == .waterLilies)
        #expect(reloaded.colorIntensity == .vivid)
        #expect(reloaded.effectiveServiceLabel == "custom.easytier")

        defaults.set("hagimiClassic", forKey: "settings.colorPalette")
        let migratedLegacy = AppSettings(defaults: defaults)
        #expect(migratedLegacy.colorPalette == .haystacks)

        defaults.set("impressionSunrise", forKey: "settings.colorPalette")
        let migratedSunrise = AppSettings(defaults: defaults)
        #expect(migratedSunrise.colorPalette == .poppyField)

        defaults.set("electricPrism", forKey: "settings.colorPalette")
        let migratedOld = AppSettings(defaults: defaults)
        #expect(migratedOld.colorPalette == .waterLilies)
    }

    @Test("PanelBackdropHost keeps hosted content strictly above wash across style switches")
    @MainActor
    func backdropHostLayerOrderingAcrossStyleSwitches() {
        let initialPalette = PanelPalette(colorScheme: .light, style: .liquidVivid, preset: .waterLilies)
        let host = PanelBackdropHost(cornerRadius: 18, palette: initialPalette)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 368, height: 320),
            styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.contentView = host

        let hosting = NSHostingView(rootView: AnyView(Text("EasyTier Test")))
        hosting.sizingOptions = []
        host.setContentView(hosting)
        host.layoutSubtreeIfNeeded()

        #expect(host.isHostedContentAboveWash)
        #expect(hosting.window === panel)
        #expect(host.currentContentBounds.size.width > 300)
        #expect(host.currentContentBounds.size.height > 200)

        for style in PanelVisualStyle.allCases {
            for preset in ColorPalettePreset.allCases {
                let nextPalette = PanelPalette(colorScheme: .light, style: style, preset: preset)
                host.update(palette: nextPalette, cornerRadius: style.panelRadius)
                #expect(host.isHostedContentAboveWash)
                #expect(hosting.window === panel)
                #expect(host.currentContentBounds.size.width > 300)
                #expect(host.currentContentBounds.size.height > 200)
            }
        }
        panel.close()
    }

    @Test("MenuBarView expands TopologyView cleanly without layout oscillation")
    @MainActor
    func menuBarViewTopologyExpansionStability() async {
        let suiteName = "dev.rayhua.EasyTierMenuBar.ui.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        let monitor = ServiceMonitor(settings: settings)
        let motion = PanelDisclosureMotion()
        motion.synchronize(.service, to: 0)
        motion.synchronize(.nodes, to: 176)
        motion.synchronize(.topology, to: 0)

        var metrics = PanelSizeMetrics()
        let view = MenuBarView(
            monitor: monitor,
            settings: settings,
            disclosureMotion: motion,
            viewportState: PanelViewportState(maxWindowHeight: 760),
            animatePanelExpansion: { request in
                motion.beginTransitions(request.disclosures)
                motion.apply(progress: 1.0)
                motion.finish()
            },
            onTogglePin: {},
            onOpenSettings: {},
            onMetricsChange: { metrics = $0 }
        )

        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: PanelLayoutMetrics.panelWidth, height: 680)
        host.layoutSubtreeIfNeeded()

        motion.beginTransitions([.topology: metrics.sectionHeights.topology])
        monitor.toggleTopologyExpansion()
        motion.apply(progress: 0.5)
        host.layoutSubtreeIfNeeded()
        motion.apply(progress: 1.0)
        motion.finish()
        host.layoutSubtreeIfNeeded()

        #expect(monitor.topologyExpanded)
        #expect(!motion.isAnimating)
        #expect(motion.height(for: .topology) > 100)
    }

    @Test("PanelDisclosureMotion animates multiple sections concurrently")
    @MainActor
    func disclosureMultiSectionTransition() {
        let motion = PanelDisclosureMotion()
        motion.synchronize(.service, to: 0)
        motion.synchronize(.nodes, to: 140)
        motion.synchronize(.topology, to: 0)

        motion.beginTransitions([.service: 100, .nodes: 0, .topology: 240])
        #expect(motion.isAnimating)

        motion.apply(progress: 0.5)
        #expect(abs(motion.height(for: .service) - 50) < 0.1)
        #expect(abs(motion.height(for: .nodes) - 70) < 0.1)
        #expect(abs(motion.height(for: .topology) - 120) < 0.1)

        motion.finish()
        #expect(!motion.isAnimating)
        #expect(motion.height(for: .service) == 100)
        #expect(motion.height(for: .nodes) == 0)
        #expect(motion.height(for: .topology) == 240)
    }

    @Test("CommandRunner drains outputs larger than 64KB without deadlocking")
    func commandRunnerLargeOutput() async {
        // Generate > 128 KB of output to exceed the default 64 KB macOS pipe buffer.
        let result = await CommandRunner.run(
            "/usr/bin/perl",
            arguments: ["-e", "print 'A' x 140000"],
            timeout: 5
        )
        #expect(result.status == 0)
        #expect(result.standardOutput.count == 140000)
    }

    @Test("CommandRunner enforces timeout cleanly")
    func commandRunnerTimeout() async {
        let result = await CommandRunner.run(
            "/bin/sleep",
            arguments: ["3"],
            timeout: 0.25
        )
        #expect(result.status == -2)
        #expect(result.standardError == "命令执行超时")
    }
}
