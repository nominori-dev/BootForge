@testable import BootForgeCore
import Foundation
import Testing

/// Records every operation so tests can assert what did — and did not — touch the drive.
final class FakeSystem: SystemOperations, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [String] = []
    var calls: [String] { lock.withLock { _calls } }
    func log(_ call: String) { lock.withLock { _calls.append(call) } }

    var record = DiskRecord(deviceIdentifier: "disk4", mediaName: "Stick", size: 32_000_000_000)
    var files: [FileEntry] = [
        FileEntry(relativePath: "efi/boot/bootx64.efi", size: 1_000),
        FileEntry(relativePath: "sources/boot.wim", size: 1_000),
        FileEntry(relativePath: "sources/install.wim", size: 6_000_000_000),
    ]
    var canSplitWim = true
    var openMount: URL?
    var ejectFailures = 0
    var onCopy: @Sendable () -> Void = {}

    func externalWholeDisks() async throws -> [String] { [record.deviceIdentifier] }
    func diskRecord(_ id: String) async throws -> DiskRecord { record }
    func startupWholeDisks() async throws -> Set<String> { ["disk0"] }
    func existingMount(of image: URL) async throws -> URL? { openMount }
    func attachImage(_ image: URL) async throws -> URL { log("attach"); return URL(fileURLWithPath: "/Volumes/ISO") }
    func detachImage(_ mountPoint: URL) async throws { try Task.checkCancellation(); log("detach") }
    func listFiles(at root: URL) async throws -> [FileEntry] { files }
    func eraseDisk(_ id: String, label: String) async throws { log("erase \(id) \(label)") }
    func mountedVolume(onDisk id: String, label: String) async throws -> URL { URL(fileURLWithPath: "/Volumes/\(label)") }
    func copyFile(from: URL, to: URL, progress: @escaping @Sendable (Int64) -> Void) async throws { log("copy \(from.lastPathComponent)"); onCopy() }
    func splitWim(from: URL, to: URL, partSizeMB: Int, progress: @escaping @Sendable (Int64) -> Void) async throws {
        log("split \(to.lastPathComponent)")
        [3_000_000_000, 6_000_000_500].forEach(progress)   // the parts end up slightly larger than the original
    }
    func ejectDisk(_ id: String) async throws {
        log("eject \(id)")
        if ejectFailures > 0 { ejectFailures -= 1; throw CocoaError(.fileWriteUnknown) }
    }
}

struct FlasherTests {
    let disk = ExternalDisk(id: "disk4", name: "Stick", size: 32_000_000_000, busProtocol: "USB", registryName: "", registryEntryID: 1)

    @discardableResult
    func run(_ system: FakeSystem, label: String = "win11") async throws -> FlashOutcome {
        let request = FlashRequest(image: URL(fileURLWithPath: "/tmp/win.iso"), disk: disk, label: label)
        return try await Flasher(system: system, ejectRetryDelay: .zero).run(request) { _ in }
    }

    @Test func writesInSafeOrder() async throws {
        let system = FakeSystem()
        try await run(system)
        #expect(system.calls == ["attach", "erase disk4 WIN11", "copy bootx64.efi", "copy boot.wim",
                                 "split install.swm", "eject disk4", "detach"])
    }

    @Test func reportsProgressWhileSplitting() async throws {
        let (updates, continuation) = AsyncStream.makeStream(of: FlashProgress.self)
        let request = FlashRequest(image: URL(fileURLWithPath: "/tmp/win.iso"), disk: disk, label: "W")
        try await Flasher(system: FakeSystem(), ejectRetryDelay: .zero).run(request) { continuation.yield($0) }
        continuation.finish()
        var fractions: [Double] = []
        for await update in updates where update.stage == .splitting { fractions.append(try #require(update.fraction)) }
        #expect(fractions == [2_000 / 6_000_002_000, 3_000_002_000 / 6_000_002_000, 1])
    }

    @Test func neverErasesWhenDriveChanged() async {
        let system = FakeSystem()
        system.record.mediaName = "Different Drive"
        await #expect(throws: FlashError.driveChanged) { try await run(system) }
        #expect(!system.calls.contains { $0.hasPrefix("erase") })
        #expect(system.calls.last == "detach")
    }

    @Test func neverErasesIdenticalReplacementDrive() async {
        let system = FakeSystem()
        system.record.registryEntryID = 2   // same model, size and BSD name; different stick
        await #expect(throws: FlashError.driveChanged) { try await run(system) }
        #expect(!system.calls.contains { $0.hasPrefix("erase") })
    }

    @Test func stoppingStillDetachesImage() async {
        let system = FakeSystem()
        system.onCopy = { withUnsafeCurrentTask { $0?.cancel() } }
        let job = Task { try await run(system) }
        await #expect(throws: CancellationError.self) { try await job.value }
        #expect(system.calls == ["attach", "erase disk4 WIN11", "copy bootx64.efi", "detach"])
    }

    @Test func leavesImageOpenedByUserMounted() async throws {
        let system = FakeSystem()
        system.openMount = URL(fileURLWithPath: "/Volumes/ISO")
        try await run(system)
        #expect(!system.calls.contains("attach") && !system.calls.contains("detach"))
    }

    @Test(arguments: [(0, FlashOutcome.ejected), (1, .ejected), (2, .needsManualEject)])
    func busyDriveIsNotAFailedWrite(failures: Int, expected: FlashOutcome) async throws {
        let system = FakeSystem()
        system.ejectFailures = failures
        #expect(try await run(system) == expected)
    }

    @Test func neverErasesNonWindowsImage() async {
        let system = FakeSystem()
        system.files = [FileEntry(relativePath: "readme.txt", size: 1)]
        await #expect(throws: FlashError.notWindowsMedia) { try await run(system) }
        #expect(!system.calls.contains { $0.hasPrefix("erase") })
    }

    @Test func neverErasesWithoutWimSplitter() async {
        let system = FakeSystem()
        system.canSplitWim = false
        await #expect(throws: FlashError.wimSplitterMissing) { try await run(system) }
        #expect(!system.calls.contains { $0.hasPrefix("erase") })
    }

    @Test func neverErasesDriveThatIsTooSmall() async {
        let system = FakeSystem()
        system.record.size = 6_000_000_000   // image needs ~6 GB, 95% of this drive is less
        let small = ExternalDisk(id: "disk4", name: "Stick", size: 6_000_000_000, busProtocol: "USB", registryName: "", registryEntryID: 1)
        let request = FlashRequest(image: URL(fileURLWithPath: "/tmp/win.iso"), disk: small, label: "W")
        await #expect(throws: FlashError.driveTooSmall(needed: 6_000_002_000, available: 6_000_000_000)) {
            try await Flasher(system: system).run(request) { _ in }
        }
        #expect(!system.calls.contains { $0.hasPrefix("erase") })
    }

    @Test func rejectsEmptyLabel() async {
        let system = FakeSystem()
        await #expect(throws: FlashError.invalidLabel) { try await run(system, label: "") }
        #expect(system.calls.isEmpty)
    }
}
