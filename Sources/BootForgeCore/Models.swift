import Foundation

/// A whole, external, physical drive that passed `DiskSafetyPolicy`.
/// All stored fields form the drive's fingerprint: it is re-checked right before erasing.
public struct ExternalDisk: Identifiable, Hashable, Sendable {
    public let id: String            // BSD name, e.g. "disk4"
    public let name: String          // Media name reported by the drive
    public let size: Int64           // Bytes
    public let busProtocol: String   // "USB" or "Secure Digital"
    public let registryName: String  // IORegistry entry name
    public let registryEntryID: UInt64  // Unique per connection: tells identical models apart

    public init(id: String, name: String, size: Int64, busProtocol: String, registryName: String,
                registryEntryID: UInt64) {
        self.id = id; self.name = name; self.size = size
        self.busProtocol = busProtocol; self.registryName = registryName
        self.registryEntryID = registryEntryID
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

public enum PartitionScheme: String, CaseIterable, Identifiable, Sendable {
    case mbr, gpt
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .mbr: "MBR (recommended)"
        case .gpt: "GPT"
        }
    }
    /// Value passed to `diskutil eraseDisk`.
    public var diskutilName: String {
        switch self {
        case .mbr: "MBRFormat"
        case .gpt: "GPTFormat"
        }
    }
}

/// A regular file inside the mounted installation image.
public struct FileEntry: Hashable, Sendable {
    public let relativePath: String
    public let size: Int64
    public init(relativePath: String, size: Int64) {
        self.relativePath = relativePath; self.size = size
    }
}

/// Raw properties of a disk as reported by `diskutil info -plist`.
/// Only decoding lives here; running diskutil is the System layer's job.
public struct DiskRecord: Decodable, Sendable {
    public var deviceIdentifier: String
    public var mediaName: String?
    public var size: Int64
    public var wholeDisk: Bool
    public var `internal`: Bool
    public var osInternalMedia: Bool?
    public var virtualOrPhysical: String?
    public var busProtocol: String?
    public var removableMedia: Bool?
    public var ejectable: Bool?
    public var writableMedia: Bool?
    public var ioRegistryEntryName: String?
    /// Not part of diskutil's output (so not in `CodingKeys`); the System layer fills it in.
    public var registryEntryID: UInt64?

    enum CodingKeys: String, CodingKey {
        case deviceIdentifier = "DeviceIdentifier", mediaName = "MediaName", size = "Size"
        case wholeDisk = "WholeDisk", `internal` = "Internal", osInternalMedia = "OSInternalMedia"
        case virtualOrPhysical = "VirtualOrPhysical", busProtocol = "BusProtocol"
        case removableMedia = "RemovableMedia", ejectable = "Ejectable"
        case writableMedia = "WritableMedia", ioRegistryEntryName = "IORegistryEntryName"
    }

    public init(deviceIdentifier: String, mediaName: String? = nil, size: Int64, wholeDisk: Bool = true,
                internal: Bool = false, osInternalMedia: Bool? = false, virtualOrPhysical: String? = "Physical",
                busProtocol: String? = "USB", removableMedia: Bool? = true, ejectable: Bool? = true,
                writableMedia: Bool? = true, ioRegistryEntryName: String? = nil,
                registryEntryID: UInt64? = 1) {
        self.deviceIdentifier = deviceIdentifier; self.mediaName = mediaName; self.size = size
        self.wholeDisk = wholeDisk; self.internal = `internal`; self.osInternalMedia = osInternalMedia
        self.virtualOrPhysical = virtualOrPhysical; self.busProtocol = busProtocol
        self.removableMedia = removableMedia; self.ejectable = ejectable
        self.writableMedia = writableMedia; self.ioRegistryEntryName = ioRegistryEntryName
        self.registryEntryID = registryEntryID
    }
}
