import Foundation

struct CommandResult: Sendable, Equatable {
    let status: Int32
    let standardOutput: String
    let standardError: String

    var combinedOutput: String {
        [standardOutput, standardError]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

enum CommandRunner {
    static func run(_ executable: String, arguments: [String], timeout: TimeInterval = 8) async -> CommandResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                execute(executable, arguments: arguments, timeout: timeout) { result in
                    continuation.resume(returning: result)
                }
            }
        }
    }

    private static func execute(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        completion: @escaping @Sendable (CommandResult) -> Void
    ) {
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()

        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        final class ExecutionState: @unchecked Sendable {
            let lock = NSLock()
            var finished = false
            var timedOut = false
            var stdoutData = Data()
            var stderrData = Data()
        }

        let state = ExecutionState()
        let ioGroup = DispatchGroup()
        let completionGroup = DispatchGroup()

        let finishOnce: @Sendable (CommandResult) -> Void = { result in
            state.lock.lock()
            let alreadyFinished = state.finished
            state.finished = true
            state.lock.unlock()
            if !alreadyFinished {
                completion(result)
            }
        }

        completionGroup.enter() // process exit
        process.terminationHandler = { _ in
            completionGroup.leave()
        }

        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            completionGroup.leave()
            finishOnce(CommandResult(status: -1, standardOutput: "", standardError: error.localizedDescription))
            return
        }

        // Drain stdout/stderr concurrently before process exit so outputs >64KB never deadlock the pipe.
        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            state.lock.lock()
            state.stdoutData = data
            state.lock.unlock()
            ioGroup.leave()
        }

        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            state.lock.lock()
            state.stderrData = data
            state.lock.unlock()
            ioGroup.leave()
        }

        let timeoutWork = DispatchWorkItem {
            state.lock.lock()
            let shouldTerminate = !state.finished
            if shouldTerminate { state.timedOut = true }
            state.lock.unlock()

            if shouldTerminate {
                if process.isRunning {
                    process.terminate()
                }
                finishOnce(CommandResult(status: -2, standardOutput: "", standardError: "命令执行超时"))
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + max(0.1, timeout), execute: timeoutWork)

        completionGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
            ioGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
                timeoutWork.cancel()
                state.lock.lock()
                let timedOut = state.timedOut
                let outData = state.stdoutData
                let errData = state.stderrData
                state.lock.unlock()

                if timedOut {
                    finishOnce(CommandResult(status: -2, standardOutput: "", standardError: "命令执行超时"))
                    return
                }

                let output = String(data: outData, encoding: .utf8) ?? ""
                let error = String(data: errData, encoding: .utf8) ?? ""
                finishOnce(
                    CommandResult(
                        status: process.terminationStatus,
                        standardOutput: output.trimmingCharacters(in: .whitespacesAndNewlines),
                        standardError: error.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                )
            }
        }
    }
}
