extension EditTab {
    /// Desktop: Color section, with Color Mixer (B&W Mixer for black and white) and Color Grading in its flyouts.
    static let color = EditTab(id: "color", title: "Color", systemImage: "paintpalette", groups: [
        Group(title: nil, section: "color"),
        Group(title: "Color Mixer", section: "mixer"),
        Group(title: "B&W Mixer", section: "bwMix"),
        Group(title: "Color Grading", section: "grading"),
    ])
}
