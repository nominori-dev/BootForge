// swift-tools-version: 6.0
import PackageDescription

// Layering (dependencies point downward only):
//   BootForge        – SwiftUI app: views + AppModel, wires Core to System.
//   BootForgeSystem  – the only place that touches diskutil, hdiutil, DiskArbitration and raw file I/O.
//   BootForgeCore    – pure business logic + safety policy; no processes, no I/O. Fully unit-tested.
let package = Package(
    name: "BootForge",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BootForgeCore"),
        .target(name: "BootForgeSystem", dependencies: ["BootForgeCore"]),
        .executableTarget(name: "BootForge", dependencies: ["BootForgeCore", "BootForgeSystem"]),
        .testTarget(name: "BootForgeCoreTests", dependencies: ["BootForgeCore"]),
        .testTarget(name: "BootForgeSystemTests", dependencies: ["BootForgeSystem"]),
    ]
)
