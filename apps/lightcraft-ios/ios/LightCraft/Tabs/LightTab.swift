extension EditTab {
    /// Desktop: Light section, with Tone Curve in its flyout.
    static let light = EditTab(id: "light", title: "Light", systemImage: "sun.max", groups: [
        Group(title: nil, section: "light"),
        Group(title: "Tone Curve", section: "curve"),
    ])
}
