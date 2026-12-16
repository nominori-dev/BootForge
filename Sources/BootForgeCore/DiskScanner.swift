import Foundation

public struct DiskScanner: Sendable {
    let system: any SystemOperations
    public init(system: any SystemOperations) { self.system = system }

    /// External drives that are safe to offer. Everything else is silently hidden.
    public func scan() async throws -> [ExternalDisk] {
        let startup = try await system.startupWholeDisks()
        var disks: [ExternalDisk] = []
        for id in try await system.externalWholeDisks() {
            guard let record = try? await system.diskRecord(id) else { continue }
            if case .success(let disk) = DiskSafetyPolicy.evaluate(record, startupDisks: startup) {
                disks.append(disk)
            }
        }
        return disks
    }

    /// Re-reads the drive and fails unless it is still eligible and identical to what the user confirmed.
    public func reverify(_ disk: ExternalDisk) async throws {
        let startup = try await system.startupWholeDisks()
        guard let record = try? await system.diskRecord(disk.id),
              case .success(let current) = DiskSafetyPolicy.evaluate(record, startupDisks: startup),
              current == disk
        else { throw FlashError.driveChanged }
    }
}
