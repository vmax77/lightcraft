extension EditTab {
    /// Desktop: the Tone Curve flyout of the Light section (its region sliders; the curve editor itself
    /// is not on iPhone yet).
    static let toneCurve = EditTab(id: "toneCurve", title: "Tone Curve", systemImage: "point.topleft.down.to.point.bottomright.curvepath", groups: [
        Group(title: nil, section: "curve"),
    ])
}
