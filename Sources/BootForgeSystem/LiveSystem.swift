import BootForgeCore
import DiskArbitration
import Foundation
import IOKit

/// Production implementation of `SystemOperations`. Thin wrappers only: no decisions are made here.
/// No root privileges are needed — macOS lets the console user erase external drives.
public struct LiveSystem: SystemOperations {
    static let diskutil = "/usr/sbin/diskutil"
    static let hdiutil = "/usr/bin/hdiutil"
    static let wimlibCandidates = ["/opt/homebrew/bin/wimlib-imagex", "/usr/local/bin/wimlib-imagex"]

    public init() {}

    // MARK: Disks

    public func externalWholeDisks() async throws -> [String] {
        struct List: Decodable { let WholeDisks: [String] }
        return try await Shell.plist(List.self, Self.diskutil, ["list", "-plist", "external", "physical"]).WholeDisks
    }

    public func diskRecord(_ id: String) async throws -> DiskRecord {
        let entryID = Self.registryEntryID(id)
        var record = try await Shell.plist(DiskRecord.self, Self.diskutil, ["info", "-plist", id])
        // Read on both sides of diskutil: if the media was swapped in between, leave the identity empty.
        record.registryEntryID = entryID == Self.registryEntryID(id) ? entryID : nil
        return record
    }

    /// The kernel's ID for this attachment of the media. Never reused until restart, unlike "disk4".
    private static func registryEntryID(_ id: String) -> UInt64? {
        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, id) else { return nil }
        let media = DADiskCopyIOMedia(disk)
        guard media != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(media) }
        var entryID: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(media, &entryID) == KERN_SUCCESS ? entryID : nil
    }

    public func startupWholeDisks() async throws -> Set<String> {
        struct Store: Decodable { let APFSPhysicalStore: String }
        struct Info: Decodable { let ParentWholeDisk: String; let APFSPhysicalStores: [Store]? }
        let root = try await Shell.plist(Info.self, Self.diskutil, ["info", "-plist", "/"])
        var disks: Set<String> = [root.ParentWholeDisk]
        for store in root.APFSPhysicalStores ?? [] {
            disks.insert(try await Shell.plist(Info.self, Self.diskutil, ["info", "-plist", store.APFSPhysicalStore]).ParentWholeDisk)
        }
        return disks
    }

    /// Always MBR: with GPT, diskutil puts its own empty EFI partition first, and PCs that only look there find no boot device.
    public func eraseDisk(_ id: String, label: String) async throws {
        try await Shell.run(Self.diskutil, ["eraseDisk", "FAT32", label, "MBRFormat", "/dev/\(id)"])
    }

    public func mountedVolume(onDisk id: String, label: String) async throws -> URL {
        struct Partition: Decodable { let DeviceIdentifier: String; let VolumeName: String?; let MountPoint: String? }
        struct Disk: Decodable { let Partitions: [Partition]? }
        struct List: Decodable { let AllDisksAndPartitions: [Disk] }
        func partitions() async throws -> [Partition] {
            try await Shell.plist(List.self, Self.diskutil, ["list", "-plist", id]).AllDisksAndPartitions.first?.Partitions ?? []
        }
        guard let target = try await partitions().first(where: { $0.VolumeName?.uppercased() == label }) else {
            throw FlashError.volumeNotFound
        }
        if let mount = target.MountPoint { return URL(fileURLWithPath: mount) }
        try await Shell.run(Self.diskutil, ["mount", target.DeviceIdentifier])
        guard let mount = try await partitions().first(where: { $0.DeviceIdentifier == target.DeviceIdentifier })?.MountPoint
        else { throw FlashError.volumeNotFound }
        return URL(fileURLWithPath: mount)
    }

    public func ejectDisk(_ id: String) async throws {
        try await Shell.run(Self.diskutil, ["eject", id])
    }

    // MARK: Image

    private struct Entity: Decodable { let mountPoint: String?; enum CodingKeys: String, CodingKey { case mountPoint = "mount-point" } }

    public func existingMount(of image: URL) async throws -> URL? {
        struct Image: Decodable {
            let path: String?; let entities: [Entity]?
            enum CodingKeys: String, CodingKey { case path = "image-path", entities = "system-entities" }
        }
        struct Info: Decodable { let images: [Image] }
        let wanted = image.resolvingSymlinksInPath().path
        return try await Shell.plist(Info.self, Self.hdiutil, ["info", "-plist"]).images
            .first { $0.path.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == wanted }?
            .entities?.compactMap(\.mountPoint).first.map { URL(fileURLWithPath: $0) }
    }

    public func attachImage(_ image: URL) async throws -> URL {
        struct Result: Decodable { let entities: [Entity]; enum CodingKeys: String, CodingKey { case entities = "system-entities" } }
        let result = try await Shell.plist(Result.self, Self.hdiutil,
                                           ["attach", "-readonly", "-nobrowse", "-noautoopen", "-plist", image.path])
        guard let mount = result.entities.compactMap(\.mountPoint).first else { throw FlashError.notWindowsMedia }
        return URL(fileURLWithPath: mount)
    }

    public func detachImage(_ mountPoint: URL) async throws {
        if (try? await Shell.run(Self.hdiutil, ["detach", mountPoint.path])) == nil {
            try await Shell.run(Self.hdiutil, ["detach", "-force", mountPoint.path])
        }
    }

    // MARK: Files

    public func listFiles(at root: URL) async throws -> [FileEntry] {
        try Self.enumerateFiles(at: root)
    }

    private static func enumerateFiles(at root: URL) throws -> [FileEntry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        // Without a handler, unreadable folders are skipped silently and the drive would be incomplete.
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, errorHandler: {
            failure = $1
            return false
        }) else { throw CocoaError(.fileReadUnknown) }
        let base = root.standardizedFileURL.path + "/"
        var files: [FileEntry] = []
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true else { continue }
            files.append(FileEntry(relativePath: String(url.standardizedFileURL.path.dropFirst(base.count)),
                                   size: Int64(values.fileSize ?? 0)))
        }
        if let failure { throw failure }
        return files
    }

    public func copyFile(from source: URL, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? input.close(); try? output.close() }
        var written: Int64 = 0
        while let chunk = try input.read(upToCount: 8 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            try output.write(contentsOf: chunk)
            written += Int64(chunk.count)
            progress(written)
        }
        try output.synchronize()
    }

    public var canSplitWim: Bool { wimlib != nil }

    public func splitWim(from source: URL, to destination: URL, partSizeMB: Int,
                         progress: @escaping @Sendable (Int64) -> Void) async throws {
        guard let wimlib else { throw FlashError.wimSplitterMissing }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        // wimlib reports progress only as terminal text, so watch the parts grow instead.
        let watcher = Task {
            while true {
                try await Task.sleep(for: .milliseconds(500))
                progress(Self.sizeOfParts(destination))
            }
        }
        let result: Result<Data, Error>
        do {
            result = .success(try await Shell.run(wimlib, ["split", source.path, destination.path, String(partSizeMB)]))
        } catch {
            result = .failure(error)
        }
        watcher.cancel()
        _ = await watcher.result   // no late report once this returns
        _ = try result.get()
    }

    /// Total size of `install.swm`, `install2.swm`, `install3.swm`…
    static func sizeOfParts(_ first: URL) -> Int64 {
        let stem = first.deletingPathExtension().path
        var total: Int64 = 0
        var path = first.path, number = 1
        while let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64 {
            total += size
            number += 1
            path = "\(stem)\(number).\(first.pathExtension)"
        }
        return total
    }

    private var wimlib: String? {
        Self.wimlibCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
