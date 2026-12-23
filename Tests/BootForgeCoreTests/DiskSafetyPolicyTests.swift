@testable import BootForgeCore
import Testing

struct DiskSafetyPolicyTests {
    let usb = DiskRecord(deviceIdentifier: "disk4", mediaName: "SanDisk Ultra", size: 32_000_000_000)

    @Test func acceptsUSBStick() throws {
        let disk = try DiskSafetyPolicy.evaluate(usb, startupDisks: ["disk0"]).get()
        #expect(disk.id == "disk4")
        #expect(disk.name == "SanDisk Ultra")
    }

    @Test func rejectsInternalDisk() {
        var r = usb; r.internal = true
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.internalDisk))
        r.internal = false; r.osInternalMedia = true
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.internalDisk))
    }

    @Test func rejectsStartupDisk() {
        #expect(DiskSafetyPolicy.evaluate(usb, startupDisks: ["disk4"]) == .failure(.startupDisk))
    }

    @Test func rejectsDiskWithoutIdentity() {
        var r = usb; r.registryEntryID = nil
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.unidentified))
    }

    @Test func rejectsPartitionsAndDiskImages() {
        var r = usb; r.wholeDisk = false
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.notWholeDisk))
        r = usb; r.virtualOrPhysical = "Virtual"
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.virtualDisk))
    }

    @Test(arguments: ["Thunderbolt", "PCI-Express", "SATA", "Apple Fabric", "Disk Image"])
    func rejectsNonUSBBuses(bus: String) {
        var r = usb; r.busProtocol = bus
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.unsupportedBus(bus)))
    }

    @Test func rejectsReadOnlyAndOddSizes() {
        var r = usb; r.writableMedia = false
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.readOnly))
        r = usb; r.size = 1_000_000_000
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.unsupportedSize))
        r = usb; r.size = 4_000_000_000_000
        #expect(DiskSafetyPolicy.evaluate(r, startupDisks: []) == .failure(.unsupportedSize))
    }
}
