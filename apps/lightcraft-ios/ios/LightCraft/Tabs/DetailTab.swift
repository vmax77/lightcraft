extension EditTab {
    /// Desktop: Detail section (sharpening and noise reduction). AI Denoise is left out of the iPhone build.
    static let detail = EditTab(id: "detail", title: "Detail", systemImage: "scope", groups: [
        Group(title: nil, section: "detail", exclude: ["enhance.denoise"]),
    ])
}
