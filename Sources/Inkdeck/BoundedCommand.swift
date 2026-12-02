import Darwin
import Foundation
import os

enum BoundedCommand {
    struct Result {
        let data: Data
        let status: Int32
    }

    enum Failure: LocalizedError, Equatable {
        case timedOut
        case outputTooLarge

        var errorDescription: String? {
            switch self {
            case .timedOut: return L10n.text("Команда заняла слишком много времени.")
            case .outputTooLarge: return L10n.text("Команда вернула слишком много данных.")
            }
        }
    }

    /// Runs an executable with a hard deadline and a hard cap on stdout bytes.
    /// Output is drained while the process runs, so the pipe cannot block it.
    static func run(_ executable: URL, arguments: [String],
                    timeout: TimeInterval, maximumOutput: Int) throws -> Result {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let reader = output.fileHandleForReading
        defer { try? reader.close() }

        let killed = OSAllocatedUnfairLock(initialState: false)
        let deadline = DispatchTime.now() + .milliseconds(Int(timeout * 1000))
        try process.run()
        let timer = DispatchWorkItem {
            guard process.isRunning else { return }
            killed.withLock { $0 = true }
            kill(process.processIdentifier, SIGKILL)
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline, execute: timer)
        defer {
            timer.cancel()
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }

        var data = Data()
        while let chunk = try reader.read(upToCount: 65_536), !chunk.isEmpty {
            guard chunk.count <= maximumOutput - data.count else { throw Failure.outputTooLarge }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard !killed.withLock({ $0 }) else { throw Failure.timedOut }
        return Result(data: data, status: process.terminationStatus)
    }
}
