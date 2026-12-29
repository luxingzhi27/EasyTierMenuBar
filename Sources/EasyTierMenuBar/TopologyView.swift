import SwiftUI

struct TopologyView: View {
    @ObservedObject var monitor: ServiceMonitor
    let palette: PanelPalette

    private var nodes: [TopologyNode] { monitor.topologyNodes }
    private var edges: [TopologyEdge] { monitor.topologyEdges }
    private var localNodeID: String? { monitor.localTopologyNodeID }
    private var relayedNodeIDs: Set<String> { monitor.relayedNodeIDs }
    private var relayEdgeIDs: Set<String> { monitor.relayEdgeIDs }

    private var activeNodeID: String? {
        monitor.selectedTopologyNodeID ?? monitor.hoveredTopologyNodeID
    }

    private var maxNodesPerColumn: Int {
        guard !nodes.isEmpty else { return 1 }
        let local = nodes.first(where: { $0.nodeID == localNodeID }) ?? nodes[0]
        let levels = hopLevels(from: local.nodeID)
        var counts: [Int: Int] = [:]
        let maxLevel = max(1, levels.values.max() ?? 1)
        for node in nodes {
            let level = min(levels[node.nodeID] ?? maxLevel + 1, maxLevel + 1)
            counts[level, default: 0] += 1
        }
        return max(1, counts.values.max() ?? 1)
    }

    private var canvasHeight: CGFloat {
        min(360, max(240, CGFloat(maxNodesPerColumn) * 38 + 40))
    }

    var body: some View {
        VStack(spacing: 6) {
            legend

            GeometryReader { proxy in
                let positions = layeredNodePositions(in: proxy.size)

                ZStack {
                    graphBackground

                    Canvas { context, _ in
                        drawEdges(context: &context, positions: positions)
                    }
                    .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            monitor.selectedTopologyNodeID = nil
                        }
                        .zIndex(1)

                    ForEach(nodes) { node in
                        let isSelected = monitor.selectedTopologyNodeID == node.nodeID
                        let isHovered = monitor.hoveredTopologyNodeID == node.nodeID
                        let isFocused = activeNodeID == nil || isConnectedToActive(node.nodeID)
                        CompactTopologyNode(
                            node: node,
                            isLocal: node.nodeID == localNodeID,
                            isRelayed: relayedNodeIDs.contains(node.nodeID),
                            isActive: isSelected || isHovered,
                            isDimmed: !isFocused,
                            palette: palette
                        )
                        .position(positions[node.nodeID] ?? .zero)
                        .onTapGesture {
                            if monitor.selectedTopologyNodeID == node.nodeID {
                                monitor.selectedTopologyNodeID = nil
                            } else {
                                monitor.selectedTopologyNodeID = node.nodeID
                            }
                        }
                        .onHover { isOver in
                            guard monitor.selectedTopologyNodeID == nil else { return }
                            if isOver {
                                if monitor.hoveredTopologyNodeID != node.nodeID {
                                    monitor.hoveredTopologyNodeID = node.nodeID
                                }
                            } else if monitor.hoveredTopologyNodeID == node.nodeID {
                                monitor.hoveredTopologyNodeID = nil
                            }
                        }
                        .zIndex(isSelected || isHovered ? 4 : 2)
                    }

                    if let inspected = inspectedNode,
                       let nodePosition = positions[inspected.nodeID] {
                        let isPinnedSelection = monitor.selectedTopologyNodeID == inspected.nodeID
                        TopologyNodeDetail(
                            node: inspected,
                            route: route(for: inspected),
                            isLocal: inspected.nodeID == localNodeID,
                            isPinnedSelection: isPinnedSelection,
                            palette: palette,
                            onCopyIP: { monitor.copyToPasteboard($0) }
                        )
                        .position(detailPosition(for: nodePosition, in: proxy.size))
                        // Hover-only tooltips must never intercept cursor hit-testing.
                        .allowsHitTesting(isPinnedSelection)
                        .zIndex(10)
                    }
                }
            }
            .frame(height: canvasHeight)
        }
        .padding(8)
        .background(palette.trackFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 0.5)
        }
    }

    private var inspectedNode: TopologyNode? {
        guard let activeNodeID else { return nil }
        return nodes.first { $0.nodeID == activeNodeID }
    }

    private func isConnectedToActive(_ nodeID: String) -> Bool {
        guard let activeNodeID else { return true }
        if nodeID == activeNodeID { return true }
        return edges.contains {
            ($0.firstNodeID == activeNodeID && $0.secondNodeID == nodeID)
                || ($0.secondNodeID == activeNodeID && $0.firstNodeID == nodeID)
        }
    }

    private var legend: some View {
        HStack(spacing: 11) {
            LegendItem(color: palette.directTint, title: "本机", palette: palette)
            LegendItem(color: palette.moduleTint(for: .nodes), title: "直连", palette: palette)
            LegendItem(color: palette.relayTint, title: "中继路径", palette: palette)
            Spacer()
            Text(monitor.selectedTopologyNodeID != nil ? "已锁定 · 点击空白取消" : "悬浮或点击节点")
                .foregroundStyle(palette.captionText)
        }
        .font(.system(size: 10, weight: .medium))
    }

    private var graphBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(palette.isDark ? Color.black.opacity(0.16) : Color.white.opacity(0.28))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 0.5)
            }
            .allowsHitTesting(false)
    }

    private func layeredNodePositions(in size: CGSize) -> [String: CGPoint] {
        guard !nodes.isEmpty else { return [:] }
        let local = nodes.first(where: { $0.nodeID == localNodeID }) ?? nodes[0]
        let levels = hopLevels(from: local.nodeID)
        let maximumLevel = max(1, levels.values.max() ?? 1)
        let horizontalInset: CGFloat = 52
        let verticalInset: CGFloat = 24
        var groups: [Int: [TopologyNode]] = [:]

        for node in nodes {
            let level = min(levels[node.nodeID] ?? maximumLevel + 1, maximumLevel + 1)
            groups[level, default: []].append(node)
        }

        let actualMaximumLevel = max(1, groups.keys.max() ?? 1)
        var positions: [String: CGPoint] = [:]
        for (level, levelNodes) in groups {
            let sortedNodes = levelNodes.sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            let x = horizontalInset +
                CGFloat(level) / CGFloat(actualMaximumLevel) * max(1, size.width - horizontalInset * 2)
            let availableHeight = max(1, size.height - verticalInset * 2)

            for (index, node) in sortedNodes.enumerated() {
                let y: CGFloat
                if sortedNodes.count == 1 {
                    y = size.height / 2
                } else {
                    y = verticalInset + CGFloat(index) / CGFloat(sortedNodes.count - 1) * availableHeight
                }
                positions[node.nodeID] = CGPoint(x: x, y: y)
            }
        }
        return positions
    }

    private func hopLevels(from localID: String) -> [String: Int] {
        var result = [localID: 0]
        var queue = [localID]

        while !queue.isEmpty {
            let current = queue.removeFirst()
            guard let level = result[current],
                  let node = nodes.first(where: { $0.nodeID == current }) else { continue }

            for neighbor in node.directPeers.map(\.nodeID) where result[neighbor] == nil {
                result[neighbor] = level + 1
                queue.append(neighbor)
            }
        }
        return result
    }

    private func drawEdges(context: inout GraphicsContext, positions: [String: CGPoint]) {
        for (index, edge) in edges.enumerated() {
            guard let start = positions[edge.firstNodeID],
                  let end = positions[edge.secondNodeID] else { continue }

            let isRelayPath = relayEdgeIDs.contains(edge.id)
            let isActiveEdge = activeNodeID.map {
                edge.firstNodeID == $0 || edge.secondNodeID == $0
            } ?? false
            let isDimmed = activeNodeID != nil && !isActiveEdge
            let path = curvedPath(from: start, to: end, curveSign: index.isMultiple(of: 2) ? 1 : -1)

            if (isRelayPath || isActiveEdge) && !isDimmed {
                let glowColor = isRelayPath ? palette.relayTint : palette.moduleTint(for: .nodes)
                context.stroke(
                    path,
                    with: .color(glowColor.opacity(isActiveEdge ? 0.28 : 0.18)),
                    style: StrokeStyle(lineWidth: isActiveEdge ? 6.5 : 5.5, lineCap: .round)
                )
            }

            context.stroke(
                path,
                with: .color(edgeColor(isRelayPath: isRelayPath, isActiveEdge: isActiveEdge, isDimmed: isDimmed)),
                style: StrokeStyle(
                    lineWidth: isRelayPath || isActiveEdge ? 2.1 : 1.2,
                    lineCap: .round,
                    dash: isRelayPath || isActiveEdge ? [] : [3.5, 3.5]
                )
            )

            if isActiveEdge {
                let midpoint = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 8)
                context.draw(
                    Text("\(edge.latencyMS) ms")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundColor(isRelayPath ? palette.relayTint : palette.primaryText),
                    at: midpoint
                )
            }
        }
    }

    private func curvedPath(from start: CGPoint, to end: CGPoint, curveSign: CGFloat) -> Path {
        var path = Path()
        path.move(to: start)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = hypot(dx, dy)
        let offset = min(20, distance * 0.09) * curveSign
        let normalX = distance > 1 ? -dy / distance : 0
        let normalY = distance > 1 ? dx / distance : 1
        let control = CGPoint(
            x: (start.x + end.x) / 2 + normalX * offset,
            y: (start.y + end.y) / 2 + normalY * offset
        )
        path.addQuadCurve(to: end, control: control)
        return path
    }

    private func edgeColor(isRelayPath: Bool, isActiveEdge: Bool, isDimmed: Bool) -> Color {
        if isDimmed { return palette.captionText.opacity(0.14) }
        if isRelayPath { return palette.relayTint.opacity(0.95) }
        if isActiveEdge { return palette.moduleTint(for: .nodes).opacity(0.95) }
        return palette.moduleTint(for: .nodes).opacity(0.45)
    }

    private func detailPosition(for nodePosition: CGPoint, in size: CGSize) -> CGPoint {
        let cardHalfWidth: CGFloat = 94
        let x = min(max(nodePosition.x, cardHalfWidth + 4), size.width - cardHalfWidth - 4)
        let showAbove = nodePosition.y > size.height / 2
        let proposedY = nodePosition.y + (showAbove ? -58 : 58)
        return CGPoint(x: x, y: min(max(proposedY, 44), size.height - 44))
    }

    private func route(for node: TopologyNode) -> RouteInfo? {
        let nodeIP = node.cleanIPv4
        return monitor.routes.first {
            ($0.ipv4.split(separator: "/").first.map(String.init) ?? $0.ipv4) == nodeIP
        }
    }
}

private struct CompactTopologyNode: View {
    let node: TopologyNode
    let isLocal: Bool
    let isRelayed: Bool
    let isActive: Bool
    let isDimmed: Bool
    let palette: PanelPalette

    private var color: Color {
        if isLocal { return palette.directTint }
        if isRelayed { return palette.relayTint }
        return palette.moduleTint(for: .nodes)
    }

    var body: some View {
        HStack(spacing: 4.5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .shadow(color: color.opacity(isActive ? 0.6 : 0.25), radius: 3)
            Text(node.displayName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(width: 88, height: 25)
        .background(
            isActive
                ? color.opacity(palette.isDark ? 0.26 : 0.18)
                : (palette.isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.68))
        )
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .stroke(
                    color.opacity(isActive ? 0.95 : 0.50),
                    lineWidth: isActive ? 1.4 : 0.8
                )
        }
        .shadow(color: color.opacity(isActive ? 0.32 : 0), radius: 6)
        .opacity(isDimmed ? 0.38 : 1.0)
        .contentShape(Capsule())
    }
}

private struct TopologyNodeDetail: View {
    let node: TopologyNode
    let route: RouteInfo?
    let isLocal: Bool
    let isPinnedSelection: Bool
    let palette: PanelPalette
    let onCopyIP: (String) -> Void

    @State private var copied = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(node.displayName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isPinnedSelection {
                    Button {
                        onCopyIP(node.cleanIPv4)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                            copied = false
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "已复制" : "复制IP")
                        }
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(copied ? palette.directTint : palette.accentPrimary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(palette.trackFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(node.ipv4)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(palette.secondaryText)

            HStack(spacing: 5) {
                Text(connectionDescription)
                Text("· \(node.directPeers.count) 直连邻居")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(route?.isRelayed == true ? palette.relayTint : palette.captionText)
        }
        .padding(9)
        .frame(width: 188, alignment: .leading)
        .background(.regularMaterial, in: shape)
        .overlay {
            shape.stroke(palette.cardBorderColor, lineWidth: 0.7)
        }
        .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
    }

    private var connectionDescription: String {
        if isLocal { return "本机" }
        guard let route else { return "路径未知" }
        if route.isRelayed {
            return "经 \(route.nextHopHostname) · \(route.pathLatency) ms"
        }
        return "直连 · \(route.pathLatency) ms"
    }
}

private struct LegendItem: View {
    let color: Color
    let title: String
    let palette: PanelPalette

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title).foregroundStyle(palette.secondaryText)
        }
    }
}
