import Photos
import PhotosUI
import SwiftUI

struct ContentView: View {
    @State private var pick: PhotosPickerItem?
    @State private var asset: PHAsset?
    @State private var engine: Engine?
    @State private var preview: UIImage?
    @State private var exposure = 0.0
    @State private var busy = false
    @State private var status: String?

    /// Long edge of the on-screen preview, in pixels.
    private let previewEdge: UInt32 = 1600

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                    } else {
                        ContentUnavailableView("No photo", systemImage: "photo", description: Text("Pick a photo to edit."))
                    }
                    if busy { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if engine != nil {
                    VStack(alignment: .leading) {
                        Text("Exposure \(exposure, format: .number.precision(.fractionLength(2)))")
                            .font(.subheadline.monospacedDigit())
                        Slider(value: $exposure, in: -5...5, step: 0.05)
                    }
                    .padding(.horizontal)
                }
                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical)
            .navigationTitle("LightCraft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    PhotosPicker(selection: $pick, matching: .images, photoLibrary: .shared()) {
                        Label("Open", systemImage: "photo.on.rectangle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { Task { await save() } }
                        .disabled(engine == nil || busy)
                }
            }
            .onChange(of: pick) { _, item in
                Task { await open(item) }
            }
            // Re-render when the slider settles: `task(id:)` cancels the previous wait.
            .task(id: exposure) {
                guard engine != nil else { return }
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                await render()
            }
        }
    }

    private func open(_ item: PhotosPickerItem?) async {
        guard let id = item?.itemIdentifier else { return }
        busy = true
        defer { busy = false }
        do {
            guard await PhotoLibrary.requestAccess() else {
                status = "Allow access to Photos in Settings to edit photos."
                return
            }
            let a = try PhotoLibrary.asset(id: id)
            let url = try await PhotoLibrary.copyOriginal(of: a)
            let e = try await Task.detached { try Engine(path: url.path) }.value
            asset = a
            engine = e
            exposure = 0
            status = url.lastPathComponent
            await render()
        } catch {
            status = error.localizedDescription
        }
    }

    private func render() async {
        guard let engine else { return }
        let value = exposure
        do {
            try await engine.setExposure(value)
            let jpeg = try await engine.renderJPEG(longEdge: previewEdge)
            if value == exposure { preview = UIImage(data: jpeg) }
        } catch {
            status = error.localizedDescription
        }
    }

    private func save() async {
        guard let engine, let asset else { return }
        busy = true
        defer { busy = false }
        do {
            try await engine.setExposure(exposure)
            let jpeg = try await engine.renderJPEG(longEdge: 0, quality: 92)
            try await PhotoLibrary.saveEdit(to: asset, jpeg: jpeg, exposure: exposure)
            status = "Saved to Photos."
        } catch {
            status = error.localizedDescription
        }
    }
}
