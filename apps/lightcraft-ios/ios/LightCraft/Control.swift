import Foundation

/// One develop slider, as `develop.controls` lists it (the same specs the desktop app's sliders use).
struct Control: Decodable, Identifiable, Hashable {
    let id: String
    let label: String
    /// The engine's section name, e.g. "light", "curve", "mixer".
    let section: String
    let min: Double
    let max: Double
    let `default`: Double
    let step: Double
    let decimals: Int
    let value: Double?

    func format(_ v: Double) -> String {
        let s = String(format: "%.\(decimals)f", v)
        return v > 0 && min < 0 ? "+" + s : s
    }

    func clamp(_ v: Double) -> Double { Swift.min(Swift.max(v, min), max) }
}

/// A button of a tab that runs an engine command (e.g. Rotate Left), or a menu of them (`menu`).
struct TabAction: Hashable, Identifiable {
    let title: String
    let systemImage: String
    var command = ""
    var params: [String: String] = [:]
    var menu: [TabAction] = []
    var id: String { title }
}

/// A tab of the edit panel, following the desktop app's sections. Each group is one engine section,
/// shown under its own title (nil = no title).
struct EditTab: Identifiable, Hashable {
    struct Group: Hashable {
        let title: String?
        let section: String
        /// Controls of the section left out on iPhone (e.g. AI Denoise, not in this build).
        var exclude: Set<String> = []
        /// When set, only these controls of the section.
        var only: Set<String>? = nil

        func shows(_ c: Control) -> Bool {
            c.section == section && !exclude.contains(c.id) && (only?.contains(c.id) ?? true)
        }
    }

    let id: String
    let title: String
    let systemImage: String
    let groups: [Group]
    /// The tab starts with the HDR on/off switch, and shows its groups only while HDR is on.
    var hdrSwitch = false
    /// Buttons shown above the tab's controls.
    var actions: [TabAction] = []

    /// The tabs, in the desktop app's order. Each tab is defined in Tabs/<Name>Tab.swift.
    static let all: [EditTab] = [.light, .toneCurve, .hdr, .calibration, .crop]
}
