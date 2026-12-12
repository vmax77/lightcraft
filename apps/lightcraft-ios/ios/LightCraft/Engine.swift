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
