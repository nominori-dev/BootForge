import BootForgeCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var choosingImage = false
    @State private var confirmingErase = false
    /// The drive the erase alert names. Fixed when the alert opens, whatever happens to the list meanwhile.
    @State private var diskToErase: ExternalDisk?
    @State private var confirmingStop = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                driveSection
                imageSection
                formatSection
                Section {
                    Toggle("I understand that all data on the selected drive will be permanently erased.",
                           isOn: $model.acknowledged)
                        .disabled(model.selectedDisk == nil || model.imageURL == nil)
                }
            }
            .formStyle(.grouped)
            .frame(height: 439)   // fixed size: every section visible, window not resizable (zoom disabled)
            .disabled(model.isRunning)

            footer
        }
        .frame(width: 520)
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.isoImage]) { result in
            if case .success(let url) = result { model.imageURL = url }
        }
        .alert(eraseTitle, isPresented: $confirmingErase, presenting: diskToErase) { disk in
            Button("Cancel", role: .cancel) {}
            Button("Erase and Write", role: .destructive) { model.start(disk) }
        } message: { disk in
            Text("All data on “\(disk.name)” (\(disk.formattedSize), \(disk.id)) will be permanently erased and replaced with the contents of “\(model.imageURL?.lastPathComponent ?? "")”. This can’t be undone.")
        }
        .alert("Stop writing to the drive?", isPresented: $confirmingStop) {
            Button("Continue Writing", role: .cancel) {}
            Button("Stop", role: .destructive) { model.cancel() }
        } message: {
            Text("The drive will be left incomplete and must be written again before it can be used.")
        }
        .alert(resultTitle, isPresented: resultShown) {
            Button("OK") { model.dismissResult() }
        } message: {
            Text(resultMessage)
        }
        .task { await model.refresh() }
    }

    // MARK: Sections

    private var driveSection: some View {
        Section {
            HStack {
                Picker("Drive", selection: $model.selectedDiskID) {
                    Text(model.disks.isEmpty ? "No USB drives found" : "Choose a drive").tag(String?.none)
                    ForEach(model.disks) { disk in
                        Text("\(disk.name) — \(disk.formattedSize) (\(disk.id))").tag(Optional(disk.id))
                    }
                }
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Refresh the list of drives")
                    .accessibilityLabel("Refresh drives")
            }
        } header: {
            Text("Drive")
        } footer: {
            Text("Only external USB drives are shown, including SD cards in a USB reader. Internal disks and the startup disk are never listed.")
                .foregroundStyle(.secondary)
        }
    }

    private var imageSection: some View {
        Section("Windows Installation Image") {
            LabeledContent("Image") {
                HStack {
                    Text(model.imageURL?.lastPathComponent ?? "None")
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(model.imageURL == nil ? .secondary : .primary)
                    Button("Choose…") { choosingImage = true }
                }
            }
        }
    }

    private var formatSection: some View {
        Section("Format") {
            TextField("Volume label", text: $model.label)
                .onChange(of: model.label) { _, new in
                    let clean = VolumeLabel.sanitize(new)
                    if clean != new { model.label = clean }
                }
            LabeledContent("File system", value: "FAT32")
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if case .running(let progress) = model.phase {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(progress.stage.rawValue)
                        Spacer()
                        if let fraction = progress.fraction {
                            Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                    if let fraction = progress.fraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                }
                Button("Stop…") { confirmingStop = true }
            } else {
                Text("BootForge is not affiliated with Microsoft. Use only images you are licensed to install.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)   // never truncate the notice
                Spacer()
                Button("Write…") {
                    diskToErase = model.selectedDisk
                    confirmingErase = true
                }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canStart)
            }
        }
        .padding()
    }

    // MARK: Text

    private var eraseTitle: String {
        "Erase “\(diskToErase?.name ?? "drive")”?"
    }

    private var resultShown: Binding<Bool> {
        Binding(
            get: { model.hasResult },
            set: { if !$0 { model.dismissResult() } })
    }

    private var resultTitle: String {
        if case .finished = model.phase { "Your drive is ready" } else { "The drive couldn’t be written" }
    }

    private var resultMessage: String {
        switch model.phase {
        case .finished(.ejected): "The drive was ejected and can be removed."
        case .finished(.needsManualEject): "All files were written, but the drive is still in use. Eject it in Finder before you unplug it."
        case .failed(let message): message
        default: ""
        }
    }
}

private extension UTType {
    static let isoImage = UTType("public.iso-image") ?? .diskImage
}
