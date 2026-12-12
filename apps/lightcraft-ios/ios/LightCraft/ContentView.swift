import Photos
import SwiftUI

struct ContentView: View {
    /// The library grid is the main page; it is shown until a photo is opened, and again from Library.
    @State private var showLibrary = true
    @State private var asset: PHAsset?
    @State private var engine: Engine?
    @State private var preview: UIImage?
    @State private var controls: [Control] = []
    /// Slider values by control id, as shown.
    @State private var values: [String: Double] = [:]
    /// Values the engine has, so only changes are sent.
    @State private var sent: [String: Double] = [:]
    @State private var tab = EditTab.all.first?.id ?? ""
    /// The one slider unlocked by a long press (nil = all locked, the list scrolls).
    @State private var activeControl: String?
    @State private var busy = false
    @State private var status: String?

    /// Long edge of the on-screen preview, in pixels.
    private let previewEdge: UInt32 = 1600

    var body: some View {
        NavigationStack {
            Group {
                if showLibrary {
                    LibraryGrid { a in
                        showLibrary = false
                        Task { await open(a) }
                    }
                } else {
                    editor
                }
            }
            .navigationTitle(showLibrary ? "Library" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !showLibrary {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showLibrary = true
                        } label: {
                            Label("Library", systemImage: "square.grid.3x3")
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Reset") { Task { await reset() } }
                            .disabled(engine == nil || busy)
                        Button("Save") { Task { await save() } }
                            .disabled(engine == nil || busy)
                    }
                }
            }
            // Re-render when the sliders settle: `task(id:)` cancels the previous wait.
            .task(id: values) {
                guard engine != nil, values != sent else { return }
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                await render()
            }
        }
    }

    private var editor: some View {
            VStack(spacing: 8) {
                ZStack {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                    } else {
                        ContentUnavailableView("Opening…", systemImage: "photo")
                    }
                    if busy { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                if engine != nil {
                    tabBar
                    controlList.frame(maxHeight: 280)
                }
            }
            .padding(.vertical, 8)
            .scrollDismissesKeyboard(.immediately)
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(EditTab.all) { t in
                    Button {
                        tab = t.id
                        activeControl = nil
                    } label: {
                        Label(t.title, systemImage: t.systemImage)
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(tab == t.id ? Color.accentColor.opacity(0.2) : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
    }

    private var controlList: some View {
        let current = EditTab.all.first { $0.id == tab }
        return List {
            ForEach(current?.groups ?? [], id: \.self) { group in
                let items = controls.filter { $0.section == group.section && !group.exclude.contains($0.id) }
                if !items.isEmpty {
                    Section(group.title ?? "") {
                        ForEach(items) { c in slider(c) }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func slider(_ c: Control) -> some View {
        ControlRow(control: c, value: Binding(
            get: { values[c.id] ?? c.default },
            set: { values[c.id] = c.clamp($0) }
        ), active: activeControl == c.id) {
            // A long press on the unlocked row locks it again.
            activeControl = activeControl == c.id ? nil : c.id
        }
    }

    private func open(_ a: PHAsset) async {
        busy = true
        preview = nil
        defer { busy = false }
        do {
            activeControl = nil
            let url = try await PhotoLibrary.copyOriginal(of: a)
            let e = try await Task.detached { try Engine(path: url.path) }.value
            asset = a
            engine = e
            status = url.lastPathComponent
            try await loadValues()
            await render()
        } catch {
            status = error.localizedDescription
        }
    }

    /// Reads every slider's current value from the engine.
    private func loadValues() async throws {
        guard let engine else { return }
        let list = try await engine.controls()
        let v = Dictionary(list.map { ($0.id, $0.value ?? $0.default) }, uniquingKeysWith: { a, _ in a })
        controls = list
        sent = v
        values = v
    }

    private func render() async {
        guard let engine else { return }
        let target = values
        do {
            for (id, v) in target where sent[id] != v {
                try await engine.setControl(id, v)
                sent[id] = v
            }
            let jpeg = try await engine.renderJPEG(longEdge: previewEdge)
            if target == values { preview = UIImage(data: jpeg) }
        } catch {
            status = error.localizedDescription
        }
    }

    private func reset() async {
        guard let engine else { return }
        do {
            try await engine.reset()
            try await loadValues()
            await render()
        } catch {
            status = error.localizedDescription
        }
    }

    private func save() async {
        guard let engine, let asset else { return }
        busy = true
        defer { busy = false }
        await render()
        do {
            let jpeg = try await engine.renderJPEG(longEdge: 0, quality: 92)
            let changed = values.filter { id, v in controls.first { $0.id == id }?.default != v }
            try await PhotoLibrary.saveEdit(to: asset, jpeg: jpeg, settings: changed)
            status = "Saved to Photos."
        } catch {
            status = error.localizedDescription
        }
    }
}
