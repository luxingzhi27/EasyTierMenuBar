import Darwin
import Foundation

struct EasyTierService: Sendable {
    let serviceLabel: String
    let rpcPortal: String
    let customCLIPath: String

    init(serviceLabel: String, rpcPortal: String, customCLIPath: String = "") {
        self.serviceLabel = serviceLabel
        self.rpcPortal = rpcPortal
        self.customCLIPath = customCLIPath
    }

    func snapshot(includeTopology: Bool = true) async -> ServiceSnapshot {
        let uid = getuid()
        async let systemCheck = CommandRunner.run("/bin/launchctl", arguments: ["print", "system/\(serviceLabel)"])
        async let userCheck = CommandRunner.run("/bin/launchctl", arguments: ["print", "gui/\(uid)/\(serviceLabel)"])

        let (systemResult, userResult) = await (systemCheck, userCheck)
        let resolvedDomain = resolveDomain(
            uid: uid,
            systemResult: systemResult,
            userResult: userResult
        )

        let cliPath = findCLI()

        // Even if no LaunchDaemon/LaunchAgent exists, allow probing a manually started EasyTier RPC instance.
        if resolvedDomain == nil {
            if let cliPath {
                let peerProbe = await CommandRunner.run(
                    cliPath,
                    arguments: ["--rpc-portal", rpcPortal, "--output", "json", "peer"],
                    timeout: 4
                )
                if peerProbe.status == 0,
                   let data = peerProbe.standardOutput.data(using: .utf8),
                   let peers = try? JSONDecoder().decode([Peer].self, from: data) {
                    return await buildRunningSnapshot(
                        domain: .rpcDirect,
                        pid: nil,
                        cliPath: cliPath,
                        peers: peers,
                        includeTopology: includeTopology
                    )
                }
            }

            return ServiceSnapshot(
                isInstalled: false,
                cliPath: cliPath,
                errorMessage: "未检测到服务 \(serviceLabel)（/Library/LaunchDaemons 或 ~/Library/LaunchAgents），且 \(rpcPortal) 无响应"
            )
        }

        let activeDomain = resolvedDomain!
        let launchctlOutput: String
        let launchctlStatus: Int32
        switch activeDomain {
        case .systemDaemon:
            launchctlStatus = systemResult.status
            launchctlOutput = systemResult.standardOutput
        case .userAgent:
            launchctlStatus = userResult.status
            launchctlOutput = userResult.standardOutput
        case .rpcDirect:
            launchctlStatus = -1
            launchctlOutput = ""
        }

        guard launchctlStatus == 0 else {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: false,
                serviceDomain: activeDomain,
                cliPath: cliPath
            )
        }

        let running = value(named: "state", in: launchctlOutput) == "running"
        let pid = value(named: "pid", in: launchctlOutput).flatMap(Int.init)
        guard running else {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: false,
                serviceDomain: activeDomain,
                pid: pid,
                cliPath: cliPath
            )
        }

        guard let cliPath else {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: true,
                serviceDomain: activeDomain,
                pid: pid,
                errorMessage: "未找到 easytier-cli，请在设置中指定路径"
            )
        }

        let peerResult = await CommandRunner.run(
            cliPath,
            arguments: ["--rpc-portal", rpcPortal, "--output", "json", "peer"],
            timeout: 8
        )

        guard peerResult.status == 0,
              let data = peerResult.standardOutput.data(using: .utf8) else {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: true,
                serviceDomain: activeDomain,
                pid: pid,
                cliPath: cliPath,
                errorMessage: conciseError(peerResult.combinedOutput.isEmpty ? "无法连接 RPC \(rpcPortal)" : peerResult.combinedOutput)
            )
        }

        do {
            let peers = try JSONDecoder().decode([Peer].self, from: data)
            return await buildRunningSnapshot(
                domain: activeDomain,
                pid: pid,
                cliPath: cliPath,
                peers: peers,
                includeTopology: includeTopology
            )
        } catch {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: true,
                serviceDomain: activeDomain,
                pid: pid,
                cliPath: cliPath,
                errorMessage: "EasyTier 返回了无法识别的节点数据"
            )
        }
    }

    private func buildRunningSnapshot(
        domain: ServiceDomain,
        pid: Int?,
        cliPath: String,
        peers: [Peer],
        includeTopology: Bool
    ) async -> ServiceSnapshot {
        guard includeTopology else {
            return ServiceSnapshot(
                isInstalled: true,
                isRunning: true,
                serviceDomain: domain,
                pid: pid,
                peers: peers,
                cliPath: cliPath
            )
        }

        async let topologyCommand = CommandRunner.run(
            cliPath,
            arguments: ["--rpc-portal", rpcPortal, "--output", "json", "peer-center"],
            timeout: 8
        )
        async let routeCommand = CommandRunner.run(
            cliPath,
            arguments: ["--rpc-portal", rpcPortal, "--output", "json", "route"],
            timeout: 8
        )

        let (topologyResult, routeResult) = await (topologyCommand, routeCommand)
        let decodedTopologyNodes = decode([TopologyNode].self, from: topologyResult)
        let topologyNodes = decodedTopologyNodes.map {
            TopologySanitizer.currentNodes($0, activePeers: peers)
        }
        let routes = decode([RouteInfo].self, from: routeResult)

        let topologyError: String?
        if decodedTopologyNodes == nil {
            topologyError = "当前 EasyTier 实例未返回全局拓扑信息"
        } else if routes == nil {
            topologyError = "可显示直连拓扑，但中继路径信息不可用"
        } else {
            topologyError = nil
        }

        return ServiceSnapshot(
            isInstalled: true,
            isRunning: true,
            serviceDomain: domain,
            pid: pid,
            peers: peers,
            topologyNodes: topologyNodes ?? [],
            routes: routes ?? [],
            cliPath: cliPath,
            topologyError: topologyError
        )
    }

    func perform(_ action: ServiceControlAction, domain: ServiceDomain?) async -> Result<Void, ServiceActionError> {
        guard serviceLabel.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            return .failure(ServiceActionError(message: "服务名称包含不支持的字符"))
        }

        let targetDomain = domain ?? defaultPreferredDomain()
        switch targetDomain {
        case .rpcDirect:
            return .failure(ServiceActionError(message: "当前 EasyTier 由外部进程托管，请在原启动终端中控制"))

        case .userAgent(let uid, let label):
            let domainTarget = "gui/\(uid)/\(label)"
            let plistPath = NSHomeDirectory() + "/Library/LaunchAgents/\(label).plist"
            let args: [String]
            switch action {
            case .start:
                let check = await CommandRunner.run("/bin/launchctl", arguments: ["print", domainTarget])
                args = check.status == 0 ? ["kickstart", domainTarget] : ["bootstrap", "gui/\(uid)", plistPath]
            case .stop:
                args = ["bootout", domainTarget]
            case .restart:
                let check = await CommandRunner.run("/bin/launchctl", arguments: ["print", domainTarget])
                args = check.status == 0 ? ["kickstart", "-k", domainTarget] : ["bootstrap", "gui/\(uid)", plistPath]
            }
            let result = await CommandRunner.run("/bin/launchctl", arguments: args, timeout: 15)
            if result.status == 0 {
                return .success(())
            }
            let message = result.combinedOutput
            return .failure(ServiceActionError(message: conciseError(message.isEmpty ? "用户代理操作失败" : message)))

        case .systemDaemon(let label):
            let domainTarget = "system/\(label)"
            let plistPath = "/Library/LaunchDaemons/\(label).plist"
            let shellCommand: String

            switch action {
            case .start:
                shellCommand = "if /bin/launchctl print \(domainTarget) >/dev/null 2>&1; then " +
                    "/bin/launchctl kickstart \(domainTarget); else " +
                    "/bin/launchctl bootstrap system \(plistPath); fi"
            case .stop:
                shellCommand = "/bin/launchctl bootout \(domainTarget)"
            case .restart:
                shellCommand = "if /bin/launchctl print \(domainTarget) >/dev/null 2>&1; then " +
                    "/bin/launchctl kickstart -k \(domainTarget); else " +
                    "/bin/launchctl bootstrap system \(plistPath); fi"
            }

            let script = "do shell script \"\(shellCommand)\" with administrator privileges"
            let result = await CommandRunner.run("/usr/bin/osascript", arguments: ["-e", script], timeout: 60)

            if result.status == 0 {
                return .success(())
            }

            let message = result.combinedOutput
            if message.localizedCaseInsensitiveContains("User canceled") || message.contains("-128") {
                return .failure(ServiceActionError(message: "已取消管理员授权"))
            }
            return .failure(ServiceActionError(message: conciseError(message.isEmpty ? "服务操作执行失败" : message)))
        }
    }

    func findCLI() -> String? {
        let fm = FileManager.default
        let trimmedCustom = customCLIPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = NSString(string: trimmedCustom).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        let home = NSHomeDirectory()
        var candidates = [
            home + "/.local/bin/easytier-cli",
            home + "/.cargo/bin/easytier-cli",
            "/opt/homebrew/bin/easytier-cli",
            "/usr/local/bin/easytier-cli",
            "/usr/bin/easytier-cli",
        ]

        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = String(dir) + "/easytier-cli"
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }

        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private func defaultPreferredDomain() -> ServiceDomain {
        let userPlist = NSHomeDirectory() + "/Library/LaunchAgents/\(serviceLabel).plist"
        if FileManager.default.fileExists(atPath: userPlist) {
            return .userAgent(uid: getuid(), label: serviceLabel)
        }
        return .systemDaemon(label: serviceLabel)
    }

    private func resolveDomain(
        uid: UInt32,
        systemResult: CommandResult,
        userResult: CommandResult
    ) -> ServiceDomain? {
        let fm = FileManager.default
        let systemPlistExists = fm.fileExists(atPath: "/Library/LaunchDaemons/\(serviceLabel).plist")
        let userPlistExists = fm.fileExists(atPath: NSHomeDirectory() + "/Library/LaunchAgents/\(serviceLabel).plist")

        if systemResult.status == 0 {
            return .systemDaemon(label: serviceLabel)
        }
        if userResult.status == 0 {
            return .userAgent(uid: uid, label: serviceLabel)
        }
        if systemPlistExists {
            return .systemDaemon(label: serviceLabel)
        }
        if userPlistExists {
            return .userAgent(uid: uid, label: serviceLabel)
        }
        return nil
    }

    private func value(named key: String, in launchctlOutput: String) -> String? {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let pattern = #"(?m)^\s*"# + escapedKey + #"\s*=\s*([^\s;]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(
                in: launchctlOutput,
                range: NSRange(launchctlOutput.startIndex..., in: launchctlOutput)
              ),
              let range = Range(match.range(at: 1), in: launchctlOutput) else {
            return nil
        }
        return String(launchctlOutput[range])
    }

    private func conciseError(_ text: String) -> String {
        let firstLine = text
            .split(whereSeparator: \Character.isNewline)
            .first
            .map(String.init) ?? "未知错误"
        return String(firstLine.prefix(180))
    }

    private func decode<T: Decodable>(_ type: T.Type, from result: CommandResult) -> T? {
        guard result.status == 0,
              let data = result.standardOutput.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }
}

struct ServiceActionError: Error, Sendable {
    let message: String
}
