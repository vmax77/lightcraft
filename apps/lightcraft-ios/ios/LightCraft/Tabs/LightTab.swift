extension EditTab {
    /// The HDR controls, which the engine lists in the Light section: they live in the HDR tab.
    static let hdrControls: Set<String> = [
        "hdr.maxEv", "hdr.sdrBrightness", "hdr.sdrContrast", "hdr.sdrHighlights",
        "hdr.sdrShadows", "hdr.sdrWhites", "hdr.sdrClarity",
    ]

    /// Desktop: Light section (its Tone Curve flyout is the Tone Curve tab here).
    static let light = EditTab(id: "light", title: "Light", systemImage: "sun.max", groups: [
        Group(title: nil, section: "light", exclude: hdrControls),
    ])
}
