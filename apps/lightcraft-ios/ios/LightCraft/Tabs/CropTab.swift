extension EditTab {
    /// Desktop: the Crop tool (aspect ratio, straighten, rotate and flip) and its Transform sliders.
    static let crop = EditTab(id: "crop", title: "Crop", systemImage: "crop", groups: [
        Group(title: nil, section: "geometry", only: ["crop.angle"]),
        Group(title: "Transform", section: "geometry", exclude: ["crop.angle"]),
    ], actions: [
        TabAction(title: "Aspect", systemImage: "aspectratio", menu: [
            ("Original", "original"), ("Free", "free"), ("1:1", "1x1"), ("4:5", "4x5"), ("5:7", "5x7"),
            ("2:3", "2x3"), ("4:3", "4x3"), ("16:9", "16x9"),
        ].map { TabAction(title: $0.0, systemImage: "", command: "crop.aspect", params: ["aspect": $0.1]) }),
        TabAction(title: "Turn Aspect", systemImage: "rectangle.portrait.rotate", command: "crop.rotateAspect"),
        TabAction(title: "Auto Straighten", systemImage: "level", command: "crop.autoStraighten"),
        TabAction(title: "Rotate Left", systemImage: "rotate.left", command: "photo.rotateLeft"),
        TabAction(title: "Rotate Right", systemImage: "rotate.right", command: "photo.rotateRight"),
        TabAction(title: "Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right", command: "photo.flipHorizontal"),
        TabAction(title: "Reset Crop", systemImage: "arrow.counterclockwise", command: "crop.reset"),
    ])
}
