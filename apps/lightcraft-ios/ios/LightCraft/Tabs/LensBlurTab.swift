extension EditTab {
    /// Desktop: Lens Blur section. Without a depth map the engine estimates depth from the subject.
    static let lensBlur = EditTab(id: "lensBlur", title: "Lens Blur", systemImage: "camera.filters", groups: [
        Group(title: nil, section: "lensBlur"),
    ])
}
