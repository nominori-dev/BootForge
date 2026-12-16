import Foundation

public enum FlashError: LocalizedError, Equatable, Sendable {
    case notWindowsMedia
    case fileTooLargeForFAT32(String)
    case wimSplitterMissing
    case driveTooSmall(needed: Int64, available: Int64)
    case driveChanged
    case volumeNotFound
    case invalidLabel

    public var errorDescription: String? {
        switch self {
        case .notWindowsMedia:
            "The selected file doesn’t look like a Windows installation image."
        case .fileTooLargeForFAT32(let path):
            "“\(path)” is larger than 4 GB and can’t be stored on a FAT32 drive."
        case .wimSplitterMissing:
            "This image contains an install.wim larger than 4 GB. Install wimlib (for example “brew install wimlib”) so BootForge can split it, then try again."
        case let .driveTooSmall(needed, available):
            "The drive is too small. The image needs \(Self.format(needed)), but the drive holds \(Self.format(available))."
        case .driveChanged:
            "The selected drive changed or was disconnected. Nothing was erased. Select the drive again."
        case .volumeNotFound:
            "The drive was erased, but its new volume couldn’t be found."
        case .invalidLabel:
            "Enter a volume label using letters, numbers, “_” or “-”."
        }
    }

    private static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
