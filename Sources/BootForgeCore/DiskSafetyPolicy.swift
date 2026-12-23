import Foundation

public enum DiskRejection: Error, Equatable, Sendable {
    case notWholeDisk, internalDisk, virtualDisk, unsupportedBus(String), notRemovable
    case readOnly, startupDisk, unsupportedSize, unidentified
}

/// Decides which disks BootForge may ever offer for erasing. Deliberately conservative:
/// only whole, external, physical, writable USB / SD-card media that does not hold the running system.
/// Thunderbolt, NVMe, SATA and disk images are never listed, so external SSDs used for
/// backups or booting are out of reach.
public enum DiskSafetyPolicy {
    public static let allowedBusProtocols: Set<String> = ["USB", "Secure Digital"]
    public static let minimumSize: Int64 = 4_000_000_000        // ~4 GB: smallest useful installer drive
    public static let maximumSize: Int64 = 2_000_000_000_000    // 2 TB: MBR limit; bigger is almost certainly not a stick

    public static func evaluate(_ r: DiskRecord, startupDisks: Set<String>) -> Result<ExternalDisk, DiskRejection> {
        guard r.wholeDisk else { return .failure(.notWholeDisk) }
        guard !r.internal, r.osInternalMedia != true else { return .failure(.internalDisk) }
        guard r.virtualOrPhysical != "Virtual" else { return .failure(.virtualDisk) }
        let bus = r.busProtocol ?? "Unknown"
        guard allowedBusProtocols.contains(bus) else { return .failure(.unsupportedBus(bus)) }
        guard r.removableMedia == true || r.ejectable == true else { return .failure(.notRemovable) }
        guard r.writableMedia != false else { return .failure(.readOnly) }
        guard !startupDisks.contains(r.deviceIdentifier) else { return .failure(.startupDisk) }
        guard (minimumSize...maximumSize).contains(r.size) else { return .failure(.unsupportedSize) }
        guard let entryID = r.registryEntryID else { return .failure(.unidentified) }
        return .success(ExternalDisk(
            id: r.deviceIdentifier,
            name: r.mediaName?.trimmingCharacters(in: .whitespaces).nonEmpty ?? "USB Drive",
            size: r.size,
            busProtocol: bus,
            registryName: r.ioRegistryEntryName ?? "",
            registryEntryID: entryID))
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
