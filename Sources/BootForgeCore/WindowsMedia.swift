import Foundation

/// What must be written to the drive. Files are copied byte-for-byte; the only transformation is
/// splitting an oversized `install.wim` into `.swm` parts with wimlib — a format Windows Setup reads natively —
/// because FAT32 cannot hold files of 4 GiB or more. No file is added, patched or removed.
public struct MediaLayout: Equatable, Sendable {
    public let filesToCopy: [FileEntry]
    public let wimToSplit: FileEntry?
    public var totalBytes: Int64 { filesToCopy.reduce(0) { $0 + $1.size } + (wimToSplit?.size ?? 0) }
}

public enum WindowsMediaInspector {
    public static let fat32MaxFileSize: Int64 = 4_294_967_295

    /// Only checks that the image has the structure of Windows installation media; never reads file contents.
    public static func inspect(_ files: [FileEntry]) throws -> MediaLayout {
        let paths = Set(files.map { $0.relativePath.lowercased() })
        let hasBootWim = paths.contains("sources/boot.wim")
        let hasInstallImage = ["sources/install.wim", "sources/install.esd", "sources/install.swm"].contains(where: paths.contains)
        let hasUEFILoader = ["efi/boot/bootx64.efi", "efi/boot/bootaa64.efi"].contains(where: paths.contains)
        guard hasBootWim, hasInstallImage, hasUEFILoader else { throw FlashError.notWindowsMedia }

        var copy: [FileEntry] = []
        var split: FileEntry?
        for file in files {
            if file.size <= fat32MaxFileSize {
                copy.append(file)
            } else if file.relativePath.lowercased() == "sources/install.wim" {
                split = file
            } else {
                throw FlashError.fileTooLargeForFAT32(file.relativePath)
            }
        }
        return MediaLayout(filesToCopy: copy, wimToSplit: split)
    }
}

/// FAT32 volume labels: at most 11 characters, upper-case, conservative character set.
public enum VolumeLabel {
    public static let fallback = "WINSETUP"

    public static func sanitize(_ input: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return String(input.uppercased().map { allowed.contains($0) ? $0 : "_" }.prefix(11))
    }
}
