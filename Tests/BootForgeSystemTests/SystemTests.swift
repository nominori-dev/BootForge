import BootForgeCore
@testable import BootForgeSystem
import Foundation
import Testing

/// Touches only temporary files; never a real drive.
struct SystemTests {
    @Test func cancelledTaskDoesNotLaunchOrCrash() async {
        let job = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await Shell.run("/bin/echo", ["hi"])
        }
        await #expect(throws: CancellationError.self) { try await job.value }
    }

    @Test func cancellingStopsRunningCommand() async throws {
        let start = ContinuousClock.now
        let job = Task { try await Shell.run("/bin/sleep", ["30"]) }
        try await Task.sleep(for: .milliseconds(200))
        job.cancel()
        await #expect(throws: CancellationError.self) { try await job.value }
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func returnsAllOutput() async throws {
        for _ in 0..<20 {
            #expect(try await Shell.run("/usr/bin/seq", ["1", "50000"]).count == 288_894)
        }
    }

    /// Regression: `Process.waitUntilExit()` sometimes never returned for short commands.
    @Test(.timeLimit(.minutes(1))) func neverMissesProcessExit() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask { for _ in 0..<50 { try await Shell.run("/usr/bin/true", []) } }
            }
            try await group.waitForAll()
        }
    }

    @Test func missingToolFails() async {
        await #expect(throws: (any Error).self) { try await Shell.run("/does/not/exist", []) }
    }

    @Test func reportsFailure() async {
        await #expect(throws: CommandError.self) { try await Shell.run("/bin/ls", ["/does-not-exist"]) }
    }

    @Test func unreadableFolderFailsListing() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        let locked = root.appending(path: "locked")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? fm.removeItem(at: root)
        }
        try Data("a".utf8).write(to: root.appending(path: "a.txt"))
        #expect(try await LiveSystem().listFiles(at: root) == [FileEntry(relativePath: "a.txt", size: 1)])
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        await #expect(throws: (any Error).self) { try await LiveSystem().listFiles(at: root) }
    }

    @Test func addsUpWimPartsOnly() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let first = root.appending(path: "install.swm")
        #expect(LiveSystem.sizeOfParts(first) == 0)
        for (name, size) in [("install.swm", 5), ("install2.swm", 7), ("install3.swm", 1), ("boot.wim", 100)] {
            try Data(count: size).write(to: root.appending(path: name))
        }
        #expect(LiveSystem.sizeOfParts(first) == 13)
    }

    @Test func findsImageThatIsAlreadyMounted() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
        try fm.createDirectory(at: root.appending(path: "files"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data("a".utf8).write(to: root.appending(path: "files/a.txt"))
        let image = root.appending(path: "test.iso")
        try await Shell.run(LiveSystem.hdiutil, ["makehybrid", "-udf", "-udf-volume-name", "BFTEST", "-o", image.path,
                                                 root.appending(path: "files").path])
        let system = LiveSystem()
        #expect(try await system.existingMount(of: image) == nil)
        let mount = try await system.attachImage(image)
        let found = try? await system.existingMount(of: image)
        try await system.detachImage(mount)
        #expect(found?.path == mount.path)
    }
}
