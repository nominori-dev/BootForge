import Foundation

public struct CommandError: LocalizedError {
    public let command: String
    public let status: Int32
    public let output: String
    public var errorDescription: String? {
        "\(command) failed (exit \(status)): \(output.trimmingCharacters(in: .whitespacesAndNewlines))"
    }
}

/// Runs a command-line tool without a shell (no string interpolation into a shell → no injection).
/// Task cancellation terminates the process.
enum Shell {
    @discardableResult
    static func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let out = Buffer(), err = Buffer()
        stdout.fileHandleForReading.readabilityHandler = { out.append($0.availableData) }
        stderr.fileHandleForReading.readabilityHandler = { err.append($0.availableData) }

        let box = ProcessBox(process)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do { try process.run() } catch { continuation.resume(throwing: error) }
            }
        } onCancel: {
            box.process.terminate()
        }
        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        out.append(stdout.fileHandleForReading.readDataToEndOfFile())
        err.append(stderr.fileHandleForReading.readDataToEndOfFile())

        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: err.data.isEmpty ? out.data : err.data, as: UTF8.self)
            throw CommandError(command: ([executable] + arguments.prefix(1)).joined(separator: " "),
                               status: process.terminationStatus, output: message)
        }
        return out.data
    }

    static func plist<T: Decodable>(_ type: T.Type, _ executable: String, _ arguments: [String]) async throws -> T {
        try PropertyListDecoder().decode(T.self, from: try await run(executable, arguments))
    }
}

private final class Buffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    func append(_ data: Data) { lock.withLock { storage.append(data) } }
    var data: Data { lock.withLock { storage } }
}

private final class ProcessBox: @unchecked Sendable {
    let process: Process
    init(_ process: Process) { self.process = process }
}
