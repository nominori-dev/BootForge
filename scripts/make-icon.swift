// Regenerates Resources/AppIcon.icns and AppIcon.png from the master, Resources/AppIcon.svg.
// Run from the repo root after editing the SVG:  swift scripts/make-icon.swift
import AppKit

let master = NSImage(contentsOfFile: "Resources/AppIcon.svg")!

func png(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    master.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
// No 16 / 32 pt images: macOS 26 puts a grey plate behind them, but scales the larger ones down cleanly.
for points in [128, 256, 512] {
    try png(points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
    try png(points * 2).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
try png(1024).write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))

let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
iconutil.waitUntilExit()
precondition(iconutil.terminationStatus == 0, "iconutil failed")
