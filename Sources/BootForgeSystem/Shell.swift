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
        let command = Command(executable, arguments)
        let result = try await withTaskCancellationHandler {
            try await command.run()
        } onCancel: {
            command.cancel()
        }
        try Task.checkCancellation()
        guard result.status == 0 else {
            throw CommandError(command: ([executable] + arguments.prefix(1)).joined(separator: " "),
                               status: result.status,
                               output: String(decoding: result.err.isEmpty ? result.out : result.err, as: UTF8.self))
        }
        return result.out
    }

    static func plist<T: Decodable>(_ type: T.Type, _ executable: String, _ arguments: [String]) async throws -> T {
        try PropertyListDecoder().decode(T.self, from: try await run(executable, arguments))
    }
}

/// One process launch. `@unchecked Sendable`: launching and cancelling are serialised by `lock`.
private final class Command: @unchecked Sendable {
    struct Result: Sendable { let status: Int32; let out: Data; let err: Data }

    private let process = Process()
    private let stdout = Pipe(), stderr = Pipe()
    private let exited = DispatchGroup()
    private let lock = NSLock()
    private var launched = false
    private var cancelled = false

    init(_ executable: String, _ arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = stdout
        process.standardError = stderr
    }

    /// `Process.terminate()` raises an exception if the process was never launched, hence the flags.
    func cancel() {
        lock.withLock {
            cancelled = true
            if launched { process.terminate() }
        }
    }

    func run() async throws -> Result {
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            // Not `waitUntilExit()`: off the main thread it can miss the exit and then wait forever.
            exited.enter()
            process.terminationHandler = { [exited] _ in exited.leave() }
            do { try process.run() } catch { exited.leave(); throw error }
            launched = true
        }
        // Read each pipe to EOF in exactly one place, off the cooperative thread pool.
        async let out = Self.readAll(stdout)
        async let err = Self.readAll(stderr)
        let (outData, errData) = await (out, err)
        await withCheckedContinuation { continuation in
            exited.notify(queue: .global()) { continuation.resume() }
        }
        return Result(status: process.terminationStatus, out: outData, err: errData)
    }

    private static func readAll(_ pipe: Pipe) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: pipe.fileHandleForReading.readDataToEndOfFile())
            }
        }
    }
}
