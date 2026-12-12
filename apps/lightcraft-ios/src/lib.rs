//! LightCraft iOS bridge (fork-only proof of concept).
//!
//! The SwiftUI app in `apps/lightcraft-ios/ios` calls this crate through the C interface in
//! [`ffi`] (declared in `include/lightcraft.h`). The work goes through the same engine
//! commands as `lightcraft-cli render`: import one file, `develop.set`, then
//! `lightcraft_engine::export`. The API here is safe; only `ffi` uses `unsafe`.
#![deny(clippy::unwrap_used, clippy::expect_used, clippy::panic, clippy::unimplemented, clippy::todo, clippy::unreachable)]

pub mod ffi;

use lightcraft_engine::Session;
use lightcraft_engine::catalog::PhotoId;
use lightcraft_engine::export::{ExportOptions, export_photo};
use serde_json::json;

/// Exposure range of the slider, in stops (the develop control's own range).
pub const EXPOSURE_RANGE: (f64, f64) = (-5.0, 5.0);
/// Longest edge of a rendered JPEG when the caller asks for none (0) or for more.
pub const MAX_LONG_EDGE: u32 = 16_384;

/// One photo opened for editing.
pub struct Editor {
    session: Session,
    id: PhotoId,
}

impl Editor {
    /// Open the photo at `path` (a raw, JPEG, HEIC, TIFF, ... file the engine reads).
    pub fn open(path: &str) -> Result<Editor, String> {
        if path.is_empty() {
            return Err("no file given".into());
        }
        let mut session = Session::new().with_fs().with_system_clock();
        let r = session.execute("library.import", &json!({"paths": [path]})).map_err(|e| e.to_string())?;
        let id = r["imported"][0].as_u64().ok_or_else(|| format!("{path}: not a readable photo"))?;
        session.execute("library.select", &json!({"ids": [id], "active": id})).map_err(|e| e.to_string())?;
        Ok(Editor { session, id: PhotoId(id) })
    }

    /// Set Exposure (stops, clamped to [`EXPOSURE_RANGE`]; not finite means 0).
    pub fn set_exposure(&mut self, stops: f64) -> Result<(), String> {
        let v = if stops.is_finite() { stops.clamp(EXPOSURE_RANGE.0, EXPOSURE_RANGE.1) } else { 0.0 };
        self.session.execute("develop.set", &json!({"control": "light.exposure", "value": v})).map(|_| ()).map_err(|e| e.to_string())
    }

    /// Run an engine command by id with JSON `params` (as the CLI, MCP and control channel do) on
    /// the open photo, and return its result as JSON. Examples: `develop.controls` (every slider with
    /// range, default and current value), `develop.set` `{"control": id, "value": v}`, `develop.reset`.
    pub fn command(&mut self, id: &str, params: &str) -> Result<String, String> {
        let p: serde_json::Value =
            if params.trim().is_empty() { json!({}) } else { serde_json::from_str(params).map_err(|e| format!("{id}: bad parameters: {e}"))? };
        let r = self.session.execute(id, &p).map_err(|e| e.to_string())?;
        serde_json::to_string(&r).map_err(|e| e.to_string())
    }

    /// Render the photo with its current settings as a JPEG. `long_edge` 0 means full size.
    pub fn render_jpeg(&mut self, long_edge: u32, quality: u8) -> Result<Vec<u8>, String> {
        let mut p = json!({"format": "jpg", "quality": quality.clamp(1, 100)});
        if long_edge > 0 {
            p["longEdge"] = json!(long_edge.min(MAX_LONG_EDGE));
        }
        let o = ExportOptions::from_params(&p).map_err(|e| e.to_string())?;
        export_photo(&mut self.session, self.id, &o, 1).map(|e| e.bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_refuses_an_empty_path() {
        assert!(Editor::open("").is_err());
    }

    #[test]
    fn renders_a_jpeg_and_exposure_changes_it() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-earthrise.jpg");
        let mut ed = Editor::open(path).unwrap();
        let before = ed.render_jpeg(256, 90).unwrap();
        assert_eq!(before.get(..2), Some(&[0xFF, 0xD8][..]), "a JPEG");
        ed.set_exposure(2.0).unwrap();
        let after = ed.render_jpeg(256, 90).unwrap();
        assert_ne!(before, after, "Exposure +2 changes the render");
        ed.set_exposure(f64::NAN).unwrap();
    }

    #[test]
    fn commands_list_controls_set_one_and_reset() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-earthrise.jpg");
        let mut ed = Editor::open(path).unwrap();
        let value_of = |ed: &mut Editor, id: &str| {
            let list: serde_json::Value = serde_json::from_str(&ed.command("develop.controls", "").unwrap()).unwrap();
            list.as_array().unwrap().iter().find(|c| c["id"] == id).map(|c| c["value"].as_f64().unwrap())
        };
        assert_eq!(value_of(&mut ed, "effects.clarity"), Some(0.0));
        ed.command("develop.set", r#"{"control": "effects.clarity", "value": 40}"#).unwrap();
        assert_eq!(value_of(&mut ed, "effects.clarity"), Some(40.0));
        ed.command("develop.reset", "").unwrap();
        assert_eq!(value_of(&mut ed, "effects.clarity"), Some(0.0));
        assert!(ed.command("develop.set", "{not json").is_err());
        assert!(ed.command("no.such.command", "").is_err());
    }

    #[test]
    fn open_refuses_a_missing_file() {
        assert!(Editor::open("/nonexistent/lightcraft-ios-test.jpg").is_err());
    }
}
