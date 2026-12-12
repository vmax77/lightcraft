extension EditTab {
    /// Desktop: the HDR switch at the top of the Light section, its Headroom slider, and the
    /// SDR Rendition flyout (how the photo looks on SDR screens and in SDR files).
    static let hdr = EditTab(id: "hdr", title: "HDR", systemImage: "sun.max.trianglebadge.exclamationmark", groups: [
        Group(title: "HDR", section: "light", only: ["hdr.maxEv"]),
        Group(title: "SDR Rendition", section: "light", only: hdrControls.subtracting(["hdr.maxEv"])),
    ], hdrSwitch: true)
}
