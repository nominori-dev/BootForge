@testable import BootForgeCore
import Testing

struct WindowsMediaTests {
    let base = [
        FileEntry(relativePath: "bootmgr", size: 400_000),
        FileEntry(relativePath: "efi/boot/bootx64.efi", size: 2_000_000),
        FileEntry(relativePath: "sources/boot.wim", size: 500_000_000),
    ]

    @Test func smallWimIsCopiedAsIs() throws {
        let layout = try WindowsMediaInspector.inspect(base + [FileEntry(relativePath: "sources/install.wim", size: 3_000_000_000)])
        #expect(layout.wimToSplit == nil)
        #expect(layout.filesToCopy.count == 4)
    }

    @Test func largeWimIsSplit() throws {
        let wim = FileEntry(relativePath: "Sources/Install.wim", size: 6_000_000_000)
        let layout = try WindowsMediaInspector.inspect(base + [wim])
        #expect(layout.wimToSplit == wim)
        #expect(layout.totalBytes == base.reduce(0) { $0 + $1.size } + wim.size)
    }

    @Test func rejectsNonWindowsImage() {
        #expect(throws: FlashError.notWindowsMedia) {
            try WindowsMediaInspector.inspect([FileEntry(relativePath: "casper/vmlinuz", size: 10)])
        }
    }

    @Test func rejectsOtherOversizedFiles() {
        let files = base + [FileEntry(relativePath: "sources/install.esd", size: 5_000_000_000)]
        #expect(throws: FlashError.fileTooLargeForFAT32("sources/install.esd")) {
            try WindowsMediaInspector.inspect(files)
        }
    }

    @Test func sanitizesVolumeLabel() {
        #expect(VolumeLabel.sanitize("Win 11 24h2 english") == "WIN_11_24H2")
        #expect(VolumeLabel.sanitize("") == "")
    }
}
