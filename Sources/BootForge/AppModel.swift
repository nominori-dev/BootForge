import BootForgeCore
import BootForgeSystem
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case idle
        case running(FlashProgress)
        case finished
        case failed(String)
    }

    private(set) var disks: [ExternalDisk] = []
    var selectedDiskID: String? { didSet { if oldValue != selectedDiskID { acknowledged = false } } }
    var imageURL: URL? { didSet { if oldValue != imageURL { acknowledged = false } } }
    var scheme: PartitionScheme = .mbr
    var label = VolumeLabel.fallback
    /// The user's explicit "I understand this erases the drive" — reset whenever the drive or image changes.
    var acknowledged = false
    var phase: Phase = .idle

    private let scanner: DiskScanner
    private let flasher: Flasher
    private var job: Task<Void, Never>?
    private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var watcher: DiskWatcher?

    init(system: any SystemOperations) {
        scanner = DiskScanner(system: system)
        flasher = Flasher(system: system)
        watcher = DiskWatcher { [weak self] in self?.scheduleRefresh() }
    }

    var selectedDisk: ExternalDisk? { disks.first { $0.id == selectedDiskID } }
    var isRunning: Bool { if case .running = phase { true } else { false } }
    var hasResult: Bool {
        switch phase { case .finished, .failed: true; default: false }
    }
    var canStart: Bool {
        !isRunning && selectedDisk != nil && imageURL != nil && acknowledged && !VolumeLabel.sanitize(label).isEmpty
    }

    func refresh() async {
        guard !isRunning else { return }   // the drive list must not shift under a running write
        disks = (try? await scanner.scan()) ?? []
        if selectedDisk == nil { selectedDiskID = disks.count == 1 ? disks.first?.id : nil }
    }

    func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    /// Call only after the user confirmed the erase dialog.
    func start() {
        guard canStart, let disk = selectedDisk, let imageURL else { return }
        let request = FlashRequest(image: imageURL, disk: disk, scheme: scheme, label: label)
        acknowledged = false
        phase = .running(.init(stage: .checkingImage, fraction: nil))
        job = Task {
            do {
                try await flasher.run(request) { progress in
                    Task { @MainActor [weak self] in
                        if case .running = self?.phase { self?.phase = .running(progress) }
                    }
                }
                phase = .finished
            } catch is CancellationError {
                phase = .failed("Writing was stopped. The drive is incomplete; write it again before using it.")
            } catch {
                phase = .failed(error.localizedDescription)
            }
            job = nil
            await refresh()
        }
    }

    func cancel() { job?.cancel() }
    func dismissResult() { phase = .idle }
}
