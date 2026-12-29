import Foundation
import SwiftUI

enum ServiceHealth: Equatable, Sendable {
    case checking
    case running
    case degraded
    case stopped
    case notInstalled

    var title: String {
        switch self {
        case .checking: return "正在检查"
        case .running: return "运行正常"
        case .degraded: return "服务异常"
        case .stopped: return "已停止"
        case .notInstalled: return "未安装"
        }
    }

    var shortLabel: String {
        switch self {
        case .checking: return "检查中"
        case .running: return "运行中"
        case .degraded: return "异常"
        case .stopped: return "已停止"
        case .notInstalled: return "未安装"
        }
    }

    var detail: String {
        switch self {
        case .checking: return "正在获取 EasyTier 状态"
        case .running: return "EasyTier 服务和 RPC 均可用"
        case .degraded: return "服务已运行，但无法读取网络状态"
        case .stopped: return "EasyTier 系统服务当前未运行"
        case .notInstalled: return "未找到 EasyTier 系统服务"
        }
    }

    var symbolName: String {
        switch self {
        case .checking: return "circle.dotted"
        case .running: return "network"
        case .degraded: return "exclamationmark.triangle.fill"
        case .stopped: return "pause.circle.fill"
        case .notInstalled: return "questionmark.circle.fill"
        }
    }

    var severity: MonitorSeverity {
        switch self {
        case .running: return .calm
        case .degraded: return .warning
        case .stopped: return .critical
        case .checking, .notInstalled: return .neutral
        }
    }
}

enum MonitorSeverity: Equatable, Sendable {
    case neutral
    case calm
    case warning
    case critical
}

enum ServiceDomain: Equatable, Sendable {
    case systemDaemon(label: String)
    case userAgent(uid: UInt32, label: String)
    case rpcDirect

    var launchctlTarget: String? {
        switch self {
        case .systemDaemon(let label): return "system/\(label)"
        case .userAgent(let uid, let label): return "gui/\(uid)/\(label)"
        case .rpcDirect: return nil
        }
    }

    var plistPath: String? {
        switch self {
        case .systemDaemon(let label):
            return "/Library/LaunchDaemons/\(label).plist"
        case .userAgent(_, let label):
            return NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist"
        case .rpcDirect:
            return nil
        }
    }

    var requiresAdminPrivileges: Bool {
        if case .systemDaemon = self { return true }
        return false
    }

    var displayName: String {
        switch self {
        case .systemDaemon: return "系统守护进程 (LaunchDaemon)"
        case .userAgent: return "用户代理 (LaunchAgent)"
        case .rpcDirect: return "外部进程 (RPC 直连)"
        }
    }

    var shortName: String {
        switch self {
        case .systemDaemon: return "LaunchDaemon"
        case .userAgent: return "LaunchAgent"
        case .rpcDirect: return "外部 RPC"
        }
    }
}

struct Peer: Codable, Identifiable, Equatable, Sendable {
    let cidr: String
    let ipv4: String
    let hostname: String
    let cost: String
    let latMS: String
    let lossRate: String
    let rxBytes: String
    let txBytes: String
    let tunnelProto: String
    let natType: String
    let id: String
    let version: String

    enum CodingKeys: String, CodingKey {
        case cidr, ipv4, hostname, cost, id, version
        case latMS = "lat_ms"
        case lossRate = "loss_rate"
        case rxBytes = "rx_bytes"
        case txBytes = "tx_bytes"
        case tunnelProto = "tunnel_proto"
        case natType = "nat_type"
    }

    var isLocal: Bool { cost.caseInsensitiveCompare("Local") == .orderedSame }
    var isRelay: Bool { cost.lowercased().contains("relay") }

    var cleanIPv4: String {
        let stripped = ipv4.split(separator: "/").first.map(String.init) ?? ipv4
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed
    }

    var displayHostname: String {
        let trimmed = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != "-" { return trimmed }
        if !cleanIPv4.isEmpty, cleanIPv4 != "-" { return cleanIPv4 }
        return "节点 \(id.suffix(6))"
    }

    var connectionLabel: String {
        if isLocal { return "本机" }
        if isRelay { return "中继" }
        return "直连"
    }

    var connectionSymbol: String {
        if isLocal { return "laptopcomputer" }
        if isRelay { return "arrow.triangle.branch" }
        return "bolt.horizontal.fill"
    }

    var numericLatency: Double? { Double(latMS) }
    var rxByteCount: UInt64? { ByteCountParser.parse(rxBytes) }
    var txByteCount: UInt64? { ByteCountParser.parse(txBytes) }
    var numericLossPercent: Double? {
        let trimmed = lossRate
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%", with: "")
        return Double(trimmed)
    }

    var cleanNATType: String {
        let trimmed = natType.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "-") ? "—" : trimmed
    }

    var cleanVersion: String {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "-") ? "—" : trimmed
    }

    var cleanCIDR: String {
        let trimmed = cidr.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty || trimmed == "-") ? "—" : trimmed
    }
}

struct PeerTrafficRate: Equatable, Sendable {
    var rxBytesPerSec: Double = 0
    var txBytesPerSec: Double = 0

    var totalBytesPerSec: Double { rxBytesPerSec + txBytesPerSec }
}

struct ServiceSnapshot: Equatable, Sendable {
    var isInstalled = false
    var isRunning = false
    var serviceDomain: ServiceDomain?
    var pid: Int?
    var peers: [Peer] = []
    var topologyNodes: [TopologyNode] = []
    var routes: [RouteInfo] = []
    var cliPath: String?
    var errorMessage: String?
    var topologyError: String?
}

struct TopologyNode: Codable, Identifiable, Equatable, Sendable {
    let nodeID: String
    let hostname: String
    let ipv4: String
    let directPeers: [DirectPeer]

    var id: String { nodeID }

    var cleanIPv4: String {
        let stripped = ipv4.split(separator: "/").first.map(String.init) ?? ipv4
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayName: String {
        let trimmedHostname = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHostname.isEmpty, trimmedHostname != "-" {
            return trimmedHostname
        }

        if !cleanIPv4.isEmpty, cleanIPv4 != "-" {
            return cleanIPv4
        }

        let suffix = String(nodeID.suffix(6))
        return suffix.isEmpty ? "未知节点" : "节点 \(suffix)"
    }

    enum CodingKeys: String, CodingKey {
        case nodeID = "node_id"
        case hostname, ipv4
        case directPeers = "direct_peers"
    }
}

struct DirectPeer: Codable, Equatable, Sendable {
    let nodeID: String
    let hostname: String
    let ipv4: String
    let latencyMS: Int

    enum CodingKeys: String, CodingKey {
        case nodeID = "node_id"
        case hostname, ipv4
        case latencyMS = "latency_ms"
    }
}

struct RouteInfo: Codable, Equatable, Sendable {
    let ipv4: String
    let hostname: String
    let nextHopIPv4: String
    let nextHopHostname: String
    let pathLength: Int
    let pathLatency: Int

    enum CodingKeys: String, CodingKey {
        case ipv4, hostname
        case nextHopIPv4 = "next_hop_ipv4"
        case nextHopHostname = "next_hop_hostname"
        case pathLength = "path_len"
        case pathLatency = "path_latency"
    }

    var isRelayed: Bool { pathLength > 1 }
}

struct TopologyEdge: Identifiable, Equatable, Sendable {
    let firstNodeID: String
    let secondNodeID: String
    let latencyMS: Int

    var id: String { [firstNodeID, secondNodeID].sorted().joined(separator: "|") }
}

enum TopologySanitizer {
    /// `peer-center` can temporarily retain incomplete or stale global nodes.
    /// The local `peer` response is the source of truth for currently reachable
    /// nodes shown by this status application.
    static func currentNodes(_ nodes: [TopologyNode], activePeers: [Peer]) -> [TopologyNode] {
        let activeIDs = Set(activePeers.map(\.id))
        let validNodes = nodes.filter { node in
            let hostname = node.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
            return activeIDs.contains(node.nodeID) && !hostname.isEmpty && hostname != "-"
        }
        let validIDs = Set(validNodes.map(\.nodeID))

        return validNodes.map { node in
            TopologyNode(
                nodeID: node.nodeID,
                hostname: node.hostname,
                ipv4: node.ipv4,
                directPeers: node.directPeers.filter { validIDs.contains($0.nodeID) }
            )
        }
    }
}

enum ServiceControlAction: String, Sendable {
    case start
    case stop
    case restart

    var progressTitle: String {
        switch self {
        case .start: return "正在启动…"
        case .stop: return "正在停止…"
        case .restart: return "正在重启…"
        }
    }
}

enum ByteCountParser {
    private static let unitMultipliers: [String: Double] = [
        "b": 1,
        "byte": 1,
        "bytes": 1,
        "k": 1_000,
        "kb": 1_000,
        "kib": 1_024,
        "m": 1_000_000,
        "mb": 1_000_000,
        "mib": 1_048_576,
        "g": 1_000_000_000,
        "gb": 1_000_000_000,
        "gib": 1_073_741_824,
        "t": 1_000_000_000_000,
        "tb": 1_000_000_000_000,
        "tib": 1_099_511_627_776,
    ]

    static func parse(_ raw: String) -> UInt64? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed != "—" else { return nil }

        var numberString = ""
        var unitString = ""
        var seenDigitOrDot = false

        for char in trimmed {
            if !seenDigitOrDot, char.isWhitespace { continue }
            if unitString.isEmpty && (char.isNumber || char == "." || char == ",") {
                seenDigitOrDot = true
                if char != "," { numberString.append(char) }
            } else if !char.isWhitespace {
                unitString.append(char)
            }
        }

        guard let value = Double(numberString), value.isFinite, value >= 0 else { return nil }
        let normalizedUnit = unitString.lowercased()
        let multiplier = normalizedUnit.isEmpty ? 1.0 : unitMultipliers[normalizedUnit]
        guard let multiplier else { return nil }
        let bytes = value * multiplier
        guard bytes >= 0, bytes <= Double(UInt64.max) else { return nil }
        return UInt64(bytes.rounded())
    }
}

enum RateFormatter {
    static func format(bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return "—" }
        if bytesPerSecond < 0.5 { return "0 B/s" }
        if bytesPerSecond < 1_000 {
            return "\(Int(bytesPerSecond.rounded())) B/s"
        }
        let kb = bytesPerSecond / 1_000
        if kb < 1_000 {
            return kb < 100
                ? String(format: "%.1f KB/s", kb)
                : String(format: "%.0f KB/s", kb)
        }
        let mb = kb / 1_000
        if mb < 1_000 {
            return mb < 100
                ? String(format: "%.2f MB/s", mb)
                : String(format: "%.1f MB/s", mb)
        }
        let gb = mb / 1_000
        return String(format: "%.2f GB/s", gb)
    }

    static func compactMenuBarRate(bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond >= 0 else { return "--" }
        if bytesPerSecond < 1_000 {
            return "\(Int(bytesPerSecond.rounded()))B"
        }
        let kb = bytesPerSecond / 1_000
        if kb < 1_000 {
            return kb < 10 ? String(format: "%.1fK", kb) : String(format: "%.0fK", kb)
        }
        let mb = kb / 1_000
        if mb < 1_000 {
            return mb < 10 ? String(format: "%.1fM", mb) : String(format: "%.0fM", mb)
        }
        let gb = mb / 1_000
        return String(format: "%.1fG", gb)
    }

    static func formatTotalBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value < 1_000 { return "\(bytes) B" }
        let kb = value / 1_000
        if kb < 1_000 { return String(format: "%.1f KB", kb) }
        let mb = kb / 1_000
        if mb < 1_000 { return String(format: "%.2f MB", mb) }
        let gb = mb / 1_000
        return String(format: "%.2f GB", gb)
    }
}
