import Darwin
import Foundation

public struct ProcessRunResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdoutData: Data
    public let stderrData: Data
    public let timedOut: Bool

    public var stdout: String {
        String(decoding: stdoutData, as: UTF8.self)
    }

    public var stderr: String {
        String(decoding: stderrData, as: UTF8.self)
    }

    public var combinedOutput: String {
        let out = stdout
        let err = stderr
        if out.isEmpty { return err }
        if err.isEmpty { return out }
        return out + "\n" + err
    }

    public init(exitCode: Int32, stdoutData: Data, stderrData: Data, timedOut: Bool = false) {
        self.exitCode = exitCode
        self.stdoutData = stdoutData
        self.stderrData = stderrData
        self.timedOut = timedOut
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

private final class BoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func setTrue() {
        lock.withLock { flag = true }
    }

    var value: Bool {
        lock.withLock { flag }
    }
}

/// Safe synchronous subprocess runner that drains stdout and stderr concurrently
/// BEFORE calling `waitUntilExit()`, eliminating macOS 64 KB pipe buffer deadlocks.
public enum ProcessRunner {
    public nonisolated static func runSync(
        executable: URL,
        arguments: [String] = [],
        workingDirectory: URL? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval? = nil
    ) throws -> ProcessRunResult {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments
        if let workingDirectory {
            proc.currentDirectoryURL = workingDirectory
        }
        if let environment {
            proc.environment = environment
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let outBox = DataBox()
        let errBox = DataBox()
        let timedOutBox = BoolBox()
        let group = DispatchGroup()
        let drainQueue = DispatchQueue(label: "com.hakuplay.processrunner.drain", attributes: .concurrent)

        let exitSemaphore = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        try proc.run()

        // Close parent's copies of write ends so readers observe EOF cleanly when the child exits.
        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()

        group.enter()
        drainQueue.async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            try? outPipe.fileHandleForReading.close()
            group.leave()
        }

        group.enter()
        drainQueue.async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            try? errPipe.fileHandleForReading.close()
            group.leave()
        }

        if let timeoutSeconds, timeoutSeconds > 0 {
            let deadline = DispatchTime.now() + timeoutSeconds
            if exitSemaphore.wait(timeout: deadline) == .timedOut {
                timedOutBox.setTrue()
                let pid = proc.processIdentifier
                if proc.isRunning {
                    proc.terminate()
                }
                if exitSemaphore.wait(timeout: .now() + 1.0) == .timedOut, pid > 0 {
                    Darwin.kill(pid, SIGKILL)
                    _ = exitSemaphore.wait(timeout: .now() + 1.0)
                }
            }
        } else {
            exitSemaphore.wait()
        }

        proc.waitUntilExit()
        _ = group.wait(timeout: .now() + 5.0)

        return ProcessRunResult(
            exitCode: proc.terminationStatus,
            stdoutData: outBox.data,
            stderrData: errBox.data,
            timedOut: timedOutBox.value
        )
    }

    public nonisolated static func runSync(
        executablePath: String,
        arguments: [String] = [],
        workingDirectory: URL? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval? = nil
    ) throws -> ProcessRunResult {
        try runSync(
            executable: URL(fileURLWithPath: executablePath),
            arguments: arguments,
            workingDirectory: workingDirectory,
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )
    }
}
