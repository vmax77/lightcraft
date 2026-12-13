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
    /// The control whose slider is shown (nil = the tab's first).
    @State private var selected: String?
    /// Whether the photo is edited in HDR: the preview and the saved file then carry HDR.
    @State private var hdr = false
    /// The tone curve, refreshed with each render, and whether its square panel is up (it slides up
    /// from the tab bar; tapping the Tone Curve tab again slides it back down).
    @State private var curve: CurveShape?
    @State private var curveOpen = true
    /// The crop, while the Crop tab shows the uncropped image with the crop box.
    @State private var crop: CropState?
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
            // The Crop tab shows the photo uncropped with the crop box; other tabs, cropped.
            .onChange(of: tab) { old, new in
                if old == "crop" || new == "crop" { Task { await render() } }
            }
            .task(id: values) {
                guard engine != nil, values != sent else { return }
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                await render()
            }
        }
    }

    private var editor: some View {
        GeometryReader { geo in
            editorBody(width: geo.size.width)
        }
    }

    /// `width`: the screen's width, for the curve panel (a square as wide as the screen).
    private func editorBody(width: CGFloat) -> some View {
            VStack(spacing: 8) {
                ZStack {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                            .allowedDynamicRange(hdr ? .high : .standard)
                    } else {
                        ContentUnavailableView("Opening…", systemImage: "photo")
                    }
                    if busy { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The curve: a square as wide as the screen, at the bottom of the photo area, so it
                // sits right above the tab bar and never covers the controls. It slides up from there.
                .overlay(alignment: .bottom) {
                    if tab == "toneCurve", curveOpen, let curve {
                        let side = max(width - 16, 100)
                        CurveEditor(curve: curve, values: values) { id, v in
                            values[id] = v
                            selected = id // its chip and slider follow the drag
                        }
                        .frame(width: side, height: side)
                            .padding(.bottom, 4)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .overlay {
                    if tab == "crop", let crop, let preview {
                        CropOverlay(imageSize: preview.size, state: crop) { rect in
                            Task { await setCrop(rect) }
                        }
                    }
                }
                .clipped()

                if let status {
                    Text(status).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                if engine != nil {
                    tabBar
                    controlPanel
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
                        if tab == t.id, t.id == "toneCurve" {
                            withAnimation(.spring(duration: 0.3)) { curveOpen.toggle() }
                        } else {
                            tab = t.id
                            selected = nil
                        }
                    } label: {
                        Label {
                            HStack(spacing: 4) {
                                Text(t.title)
                                if t.id == "toneCurve" && tab == t.id {
                                    Image(systemName: curveOpen ? "chevron.down" : "chevron.up").font(.caption2)
                                }
                            }
                        } icon: {
                            Image(systemName: t.systemImage)
                        }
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

    /// The current tab's groups, each with the controls it shows.
    private var groups: [(title: String?, items: [Control])] {
        let current = EditTab.all.first { $0.id == tab }
        if current?.hdrSwitch == true && !hdr { return [] }
        return (current?.groups ?? []).compactMap { g in
            let items = controls.filter { g.shows($0) }
            return items.isEmpty ? nil : (g.title, items)
        }
    }

    /// One slider at a time: scroll the strip of controls sideways, tap one to show its slider.
    private var controlPanel: some View {
        let all = groups.flatMap(\.items)
        let current = all.first { $0.id == selected } ?? all.first
        let showSwitch = EditTab.all.first { $0.id == tab }?.hdrSwitch == true
        let actions = EditTab.all.first { $0.id == tab }?.actions ?? []
        return VStack(spacing: 10) {
            if !actions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(actions) { a in actionButton(a) }
                    }
                    .padding(.horizontal)
                }
            }
            if showSwitch {
                Toggle("HDR", isOn: Binding(get: { hdr }, set: { on in Task { await setHDR(on) } }))
                    .disabled(busy)
                    .padding(.horizontal)
                if !hdr {
                    Text("Off: the photo is edited and saved in SDR.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: 12) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(g.title ?? " ").font(.caption2).foregroundStyle(.secondary)
                                HStack(spacing: 6) {
                                    ForEach(g.items) { c in chip(c, on: c.id == current?.id).id(c.id) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .onChange(of: selected) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            if let c = current {
                ControlRow(control: c, value: binding(c))
                    .id(c.id) // a fresh row (and number box) for each control
                    .padding(.horizontal)
            }
        }
    }

    @ViewBuilder
    private func actionButton(_ a: TabAction) -> some View {
        let label = Label(a.title, systemImage: a.systemImage)
            .font(.caption)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color(.secondarySystemBackground), in: Capsule())
        if a.menu.isEmpty {
            Button { Task { await run(a) } } label: { label }
                .buttonStyle(.plain).disabled(busy)
        } else {
            Menu {
                ForEach(a.menu) { m in Button(m.title) { Task { await run(m) } } }
            } label: { label }
                .disabled(busy)
        }
    }

    /// Runs a tab button's command, then reads the sliders back and redraws.
    private func run(_ a: TabAction) async {
        guard let engine, !a.command.isEmpty else { return }
        do {
            try await engine.run(a.command, a.params)
            try await loadValues()
            await render()
        } catch {
            status = error.localizedDescription
        }
    }

    private func chip(_ c: Control, on: Bool) -> some View {
        let v = values[c.id] ?? c.default
        return Button {
            selected = c.id
        } label: {
            VStack(spacing: 2) {
                Text(c.label).font(.caption).lineLimit(1)
                Text(c.format(v)).font(.caption2.monospacedDigit())
                    .foregroundStyle(v == c.default ? Color.secondary : Color.accentColor)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(on ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func binding(_ c: Control) -> Binding<Double> {
        Binding(
            get: { values[c.id] ?? c.default },
            set: { values[c.id] = c.clamp($0) }
        )
    }

    private func open(_ a: PHAsset) async {
        busy = true
        preview = nil
        defer { busy = false }
        do {
            selected = nil
            let url = try await PhotoLibrary.copyOriginal(of: a)
            let e = try await Task.detached { try Engine(path: url.path) }.value
            asset = a
            engine = e
            status = url.lastPathComponent
            hdr = try await e.hdrEnabled()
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
            curve = try? await engine.curve()
            let jpeg: Data
            if tab == "crop" {
                jpeg = try await engine.renderUncropped(longEdge: Int(previewEdge), quality: 90, hdr: hdr)
                crop = try? await engine.crop()
            } else {
                jpeg = try await engine.render(longEdge: Int(previewEdge), quality: 90, hdr: hdr)
                crop = nil
            }
            if target == values { preview = Self.image(jpeg, hdr: hdr) }
        } catch {
            status = error.localizedDescription
        }
    }

    /// Applies a crop box drag; the image doesn't change (the crop tool shows the photo uncropped).
    private func setCrop(_ rect: [Double]) async {
        guard let engine else { return }
        do {
            try await engine.setCrop(rect)
            crop = try await engine.crop()
        } catch {
            status = error.localizedDescription
            crop = try? await engine.crop() // put the box back where the engine has it
        }
    }

    /// Decodes the preview; in HDR, with its gain map so HDR screens show the highlights.
    private static func image(_ jpeg: Data, hdr: Bool) -> UIImage? {
        guard hdr else { return UIImage(data: jpeg) }
        var config = UIImageReader.Configuration()
        config.prefersHighDynamicRange = true
        return UIImageReader(configuration: config).image(data: jpeg)
    }

    private func setHDR(_ on: Bool) async {
        guard let engine else { return }
        do {
            try await engine.setHDR(on)
            hdr = on
            try await loadValues()
            await render()
        } catch {
            status = error.localizedDescription
        }
    }

    private func reset() async {
        guard let engine else { return }
        do {
            try await engine.reset()
            hdr = try await engine.hdrEnabled()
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
            let jpeg = try await engine.render(longEdge: nil, quality: 92, hdr: hdr)
            var changed: [String: Double] = [:]
            for c in controls where values[c.id] != nil && values[c.id] != c.default {
                changed[c.id] = values[c.id]
            }
            try await PhotoLibrary.saveEdit(to: asset, jpeg: jpeg, settings: changed)
            status = "Saved to Photos."
        } catch {
            status = error.localizedDescription
        }
    }
}
