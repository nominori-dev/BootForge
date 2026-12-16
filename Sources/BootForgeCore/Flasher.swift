import Foundation

public struct FlashRequest: Sendable {
    public let image: URL
    public let disk: ExternalDisk
    public let scheme: PartitionScheme
    public let label: String
    public init(image: URL, disk: ExternalDisk, scheme: PartitionScheme, label: String) {
        self.image = image; self.disk = disk; self.scheme = scheme; self.label = label
    }
}

public enum FlashStage: String, Sendable {
    case checkingImage = "Checking image…"
    case verifyingDrive = "Verifying drive…"
    case erasing = "Erasing drive…"
    case copying = "Copying files…"
    case splitting = "Splitting install.wim…"
    case ejecting = "Ejecting drive…"
}

public struct FlashProgress: Sendable, Equatable {
    public let stage: FlashStage
    public let fraction: Double?   // nil = indeterminate
    public init(stage: FlashStage, fraction: Double?) { self.stage = stage; self.fraction = fraction }
}

/// Orchestrates one write. Order matters for safety: everything that can fail without
/// touching the drive (image checks, size checks, identity re-check) runs before the erase.
public struct Flasher: Sendable {
    public static let wimPartSizeMB = 3800
    let system: any SystemOperations

    public init(system: any SystemOperations) { self.system = system }

    public func run(_ request: FlashRequest, progress: @escaping @Sendable (FlashProgress) -> Void) async throws {
        let label = VolumeLabel.sanitize(request.label)
        guard !label.isEmpty else { throw FlashError.invalidLabel }

        progress(.init(stage: .checkingImage, fraction: nil))
        let mount = try await system.attachImage(request.image)
        do {
            try await write(request, label: label, from: mount, progress: progress)
            try? await system.detachImage(mount)
        } catch {
            try? await system.detachImage(mount)
            throw error
        }
    }

    private func write(_ request: FlashRequest, label: String, from mount: URL,
                       progress: @escaping @Sendable (FlashProgress) -> Void) async throws {
        let layout = try WindowsMediaInspector.inspect(try await system.listFiles(at: mount))
        if layout.wimToSplit != nil, !system.canSplitWim { throw FlashError.wimSplitterMissing }
        let usable = request.disk.size * 95 / 100   // headroom for partition table and FAT
        guard layout.totalBytes <= usable else {
            throw FlashError.driveTooSmall(needed: layout.totalBytes, available: request.disk.size)
        }

        progress(.init(stage: .verifyingDrive, fraction: nil))
        try await DiskScanner(system: system).reverify(request.disk)
        try Task.checkCancellation()

        // ---- Point of no return: the drive is erased from here on. ----
        progress(.init(stage: .erasing, fraction: nil))
        try await system.eraseDisk(request.disk.id, label: label, scheme: request.scheme)
        let volume = try await system.mountedVolume(onDisk: request.disk.id, label: label)

        let total = Double(max(layout.totalBytes, 1))
        var done: Int64 = 0
        for file in layout.filesToCopy {
            try Task.checkCancellation()
            let base = done
            try await system.copyFile(from: mount.appending(path: file.relativePath),
                                      to: volume.appending(path: file.relativePath)) { written in
                progress(.init(stage: .copying, fraction: Double(base + written) / total))
            }
            done += file.size
        }

        if let wim = layout.wimToSplit {
            try Task.checkCancellation()
            progress(.init(stage: .splitting, fraction: Double(done) / total))
            try await system.splitWim(from: mount.appending(path: wim.relativePath),
                                      to: volume.appending(path: "sources/install.swm"),
                                      partSizeMB: Self.wimPartSizeMB)
        }

        progress(.init(stage: .ejecting, fraction: 1))
        try await system.ejectDisk(request.disk.id)
    }
}
