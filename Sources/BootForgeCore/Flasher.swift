import Foundation

public struct FlashRequest: Sendable {
    public let image: URL
    public let disk: ExternalDisk
    public let label: String
    public init(image: URL, disk: ExternalDisk, label: String) {
        self.image = image; self.disk = disk; self.label = label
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

/// The drive was written completely in both cases.
public enum FlashOutcome: Sendable, Equatable { case ejected, needsManualEject }

/// Orchestrates one write. Order matters for safety: everything that can fail without
/// touching the drive (image checks, size checks, identity re-check) runs before the erase.
public struct Flasher: Sendable {
    public static let wimPartSizeMB = 3800
    let system: any SystemOperations
    let ejectRetryDelay: Duration

    public init(system: any SystemOperations, ejectRetryDelay: Duration = .seconds(3)) {
        self.system = system
        self.ejectRetryDelay = ejectRetryDelay
    }

    @discardableResult
    public func run(_ request: FlashRequest, progress: @escaping @Sendable (FlashProgress) -> Void) async throws -> FlashOutcome {
        let label = VolumeLabel.sanitize(request.label)
        guard !label.isEmpty else { throw FlashError.invalidLabel }

        progress(.init(stage: .checkingImage, fraction: nil))
        // An image the user already has open is used as is, and left open afterwards.
        if let mount = try await system.existingMount(of: request.image) {
            return try await write(request, label: label, from: mount, progress: progress)
        }
        // Attach and detach run in their own tasks, which Stop doesn't cancel: the image must never stay mounted.
        let system = self.system
        let mount = try await Task { try await system.attachImage(request.image) }.value
        let result: Result<FlashOutcome, Error>
        do {
            result = .success(try await write(request, label: label, from: mount, progress: progress))
        } catch {
            result = .failure(error)
        }
        await Task { try? await system.detachImage(mount) }.value
        return try result.get()
    }

    private func write(_ request: FlashRequest, label: String, from mount: URL,
                       progress: @escaping @Sendable (FlashProgress) -> Void) async throws -> FlashOutcome {
        try Task.checkCancellation()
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
        try await system.eraseDisk(request.disk.id, label: label)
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
            let base = done
            progress(.init(stage: .splitting, fraction: Double(base) / total))
            try await system.splitWim(from: mount.appending(path: wim.relativePath),
                                      to: volume.appending(path: "sources/install.swm"),
                                      partSizeMB: Self.wimPartSizeMB) { written in
                // Each part has its own header, so the parts add up to slightly more than the original.
                progress(.init(stage: .splitting, fraction: Double(base + min(written, wim.size)) / total))
            }
        }

        progress(.init(stage: .ejecting, fraction: 1))
        return await eject(request.disk.id) ? .ejected : .needsManualEject
    }

    /// All data is written by now, so a busy volume (e.g. Spotlight) is not a failed write. Not cancellable.
    private func eject(_ id: String) async -> Bool {
        let system = self.system, delay = ejectRetryDelay
        return await Task {
            if (try? await system.ejectDisk(id)) != nil { return true }
            try? await Task.sleep(for: delay)
            return (try? await system.ejectDisk(id)) != nil
        }.value
    }
}
