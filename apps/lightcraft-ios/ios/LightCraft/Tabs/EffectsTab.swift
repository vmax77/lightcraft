extension EditTab {
    /// Desktop: Effects section, with its Vignette and Grain groups.
    static let effects = EditTab(id: "effects", title: "Effects", systemImage: "sparkles", groups: [
        Group(title: nil, section: "effects"),
        Group(title: "Vignette", section: "vignette"),
        Group(title: "Grain", section: "grain"),
    ])
}
