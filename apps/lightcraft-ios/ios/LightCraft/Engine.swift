import Foundation

/// An error from the Rust engine, with its message.
struct EngineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    /// Takes the engine's last error on this thread (or a fallback).
    static func last(_ fallback: String) -> EngineError {
        guard let p = lc_last_error() else { return EngineError(message: fallback) }
        defer { lc_string_free(p) }
        return EngineError(message: String(cString: p))
    }
}

/// One photo opened in the Rust engine. An actor, so calls never overlap (the engine needs that).
actor Engine {
    private let editor: OpaquePointer

    init(path: String) throws {
        guard let e = path.withCString({ lc_editor_open($0) }) else {
            throw EngineError.last("Could not open the photo.")
        }
        editor = e
    }

    deinit {
        lc_editor_free(editor)
    }

    func setExposure(_ stops: Double) throws {
        guard lc_editor_set_exposure(editor, stops) else {
            throw EngineError.last("Could not set Exposure.")
        }
    }

    /// Runs an engine command by id (as the CLI and MCP do) and returns its JSON result.
    func command(_ id: String, _ params: [String: Any] = [:]) throws -> Data {
        let json = try JSONSerialization.data(withJSONObject: params)
        let text = String(decoding: json, as: UTF8.self)
        let out = id.withCString { idp in text.withCString { pp in lc_editor_command(editor, idp, pp) } }
        guard let out else { throw EngineError.last("\(id) failed.") }
        defer { lc_string_free(out) }
        return Data(String(cString: out).utf8)
    }

    /// Runs a command with string parameters (callable from outside the actor).
    func run(_ id: String, _ params: [String: String]) throws {
        _ = try command(id, params)
    }

    /// Every slider, with its range, default and current value.
    func controls() throws -> [Control] {
        try JSONDecoder().decode([Control].self, from: command("develop.controls"))
    }

    func setControl(_ id: String, _ value: Double) throws {
        _ = try command("develop.set", ["control": id, "value": value])
    }

    func reset() throws {
        _ = try command("develop.reset")
    }

    /// Renders a JPEG through the export path: `longEdge` nil = full size; `hdr` adds an HDR gain
    /// map when the photo is edited in HDR.
    func render(longEdge: Int?, quality: Int, hdr: Bool) throws -> Data {
        var params: [String: Any] = ["format": "jpg", "quality": quality, "hdr": hdr]
        if let longEdge { params["longEdge"] = longEdge }
        let json = try JSONSerialization.data(withJSONObject: params)
        let text = String(decoding: json, as: UTF8.self)
        var len = 0
        guard let bytes = text.withCString({ lc_editor_render(editor, $0, &len) }) else {
            throw EngineError.last("Could not render the photo.")
        }
        defer { lc_bytes_free(bytes, len) }
        return Data(bytes: bytes, count: len)
    }

    /// The tone curve as the renderer builds it (for the overlay).
    func curve(samples: UInt32 = 128) throws -> CurveShape {
        guard let out = lc_editor_curve(editor, samples) else { throw EngineError.last("Could not read the curve.") }
        defer { lc_string_free(out) }
        return try JSONDecoder().decode(CurveShape.self, from: Data(String(cString: out).utf8))
    }

    /// Renders the crop tool's image: straightened, not cropped (same options as `render`).
    func renderUncropped(longEdge: Int?, quality: Int, hdr: Bool) throws -> Data {
        var params: [String: Any] = ["format": "jpg", "quality": quality, "hdr": hdr]
        if let longEdge { params["longEdge"] = longEdge }
        let text = String(decoding: try JSONSerialization.data(withJSONObject: params), as: UTF8.self)
        var len = 0
        guard let bytes = text.withCString({ lc_editor_render_uncropped(editor, $0, &len) }) else {
            throw EngineError.last("Could not render the photo.")
        }
        defer { lc_bytes_free(bytes, len) }
        return Data(bytes: bytes, count: len)
    }

    func crop() throws -> CropState {
        guard let out = lc_editor_crop(editor) else { throw EngineError.last("Could not read the crop.") }
        defer { lc_string_free(out) }
        return try JSONDecoder().decode(CropState.self, from: Data(String(cString: out).utf8))
    }

    /// Sets the crop rectangle ([x0, y0, x1, y1] in the straightened frame).
    func setCrop(_ rect: [Double]) throws {
        _ = try command("crop.set", ["rect": rect])
    }

    /// Whether the photo is edited in HDR (`develop.hdr`).
    func hdrEnabled() throws -> Bool {
        let any = try JSONSerialization.jsonObject(with: command("develop.get"))
        let hdr = (any as? [String: Any])?["hdr"] as? [String: Any]
        return (hdr?["enabled"] as? Bool) ?? false
    }

    func setHDR(_ on: Bool) throws {
        _ = try command("develop.hdr", ["enabled": on])
    }

    /// JPEG bytes, `longEdge` pixels on the longest side (0 = full size).
    func renderJPEG(longEdge: UInt32, quality: UInt8 = 90) throws -> Data {
        var len = 0
        guard let bytes = lc_editor_render_jpeg(editor, longEdge, quality, &len) else {
            throw EngineError.last("Could not render the photo.")
        }
        defer { lc_bytes_free(bytes, len) }
        return Data(bytes: bytes, count: len)
    }
}
