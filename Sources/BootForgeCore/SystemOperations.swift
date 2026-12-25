import Foundation

/// The boundary between business logic and the operating system.
/// `BootForgeSystem.LiveSystem` implements it with diskutil / hdiutil / file I/O; tests use a fake.
public protocol SystemOperations: Sendable {
    /// BSD names of external physical whole disks.
    func externalWholeDisks() async throws -> [String]
    func diskRecord(_ id: String) async throws -> DiskRecord
    /// Whole disks that back the running system volume — never eligible.
    func startupWholeDisks() async throws -> Set<String>

    /// Mount point of the image if it is already open, e.g. in Finder. It can't be attached twice.
    func existingMount(of image: URL) async throws -> URL?
    /// Attaches the image read-only, hidden from Finder. Returns its mount point.
    func attachImage(_ image: URL) async throws -> URL
    func detachImage(_ mountPoint: URL) async throws
    func listFiles(at root: URL) async throws -> [FileEntry]

    func eraseDisk(_ id: String, label: String) async throws
    func mountedVolume(onDisk id: String, label: String) async throws -> URL
    /// Copies one file; `progress` receives the bytes written so far for this file.
    func copyFile(from: URL, to: URL, progress: @escaping @Sendable (Int64) -> Void) async throws
    var canSplitWim: Bool { get }
    /// Splits into `to`, `…2.swm`, `…3.swm` and so on; `progress` receives the bytes written so far for all parts.
    func splitWim(from: URL, to: URL, partSizeMB: Int, progress: @escaping @Sendable (Int64) -> Void) async throws
    func ejectDisk(_ id: String) async throws
}
