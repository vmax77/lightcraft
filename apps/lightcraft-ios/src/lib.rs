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
    /// The largest crop the photo allows at its current straighten angle, in the straightened
    /// frame (`[x0, y0, x1, y1]`): what [`Editor::render_uncropped`] last showed.
    frame: [f64; 4],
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
        Ok(Editor { session, id: PhotoId(id), frame: [0.0, 0.0, 1.0, 1.0] })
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

    /// The parametric tone curve as the renderer builds it, sampled at `samples` + 1 even points
    /// from 0 to 1 (2..=1024), and its three region splits, as JSON: `{"y": [...], "splits": [...]}`.
    pub fn curve(&self, samples: u32) -> Result<String, String> {
        let d = self.session.develop_of(self.id).ok_or("the photo has no settings")?;
        let model = lightcraft_engine::pipeline::ParametricCurve::new(&d.curve);
        let n = samples.clamp(2, 1024);
        let y: Vec<f64> = (0..=n).map(|i| model.at(f64::from(i) / f64::from(n))).collect();
        serde_json::to_string(&json!({"y": y, "splits": model.splits})).map_err(|e| e.to_string())
    }

    fn crop_rect(&self) -> Result<([f64; 4], f64), String> {
        let d = self.session.develop_of(self.id).ok_or("the photo has no settings")?;
        let g = &d.crop.geometry;
        Ok(([g.rect.x0, g.rect.y0, g.rect.x1, g.rect.y1], g.angle))
    }

    /// Render the photo for the crop tool: straightened but not cropped (the largest crop the
    /// angle allows), with export options as for [`Editor::render`]. The crop is put back
    /// afterwards; [`Editor::crop`] then gives where it sits in this image.
    pub fn render_uncropped(&mut self, params: &str) -> Result<Vec<u8>, String> {
        let (rect, angle) = self.crop_rect()?;
        self.command("crop.set", &json!({"rect": [0.0, 0.0, 1.0, 1.0]}).to_string())?;
        let frame = self.crop_rect().map(|(r, _)| r);
        let out = self.render(params);
        // put the crop back whatever happened above
        let back = self.command("crop.set", &json!({"rect": rect, "angle": angle}).to_string());
        self.frame = frame?;
        back?;
        out
    }

    /// The crop as JSON: `{"rect": [x0, y0, x1, y1], "frame": [...], "angle": degrees,
    /// "aspect": [w, h] or null}`. `rect` and `frame` are in the straightened frame; `frame` is the
    /// area [`Editor::render_uncropped`] showed, so `rect` relative to `frame` places the crop box
    /// on that image.
    pub fn crop(&self) -> Result<String, String> {
        let d = self.session.develop_of(self.id).ok_or("the photo has no settings")?;
        let (rect, angle) = self.crop_rect()?;
        let aspect = d.crop.aspect.map(|(w, h)| json!([w, h])).unwrap_or(serde_json::Value::Null);
        serde_json::to_string(&json!({"rect": rect, "frame": self.frame, "angle": angle, "aspect": aspect})).map_err(|e| e.to_string())
    }

    /// Render the photo with its current settings as a JPEG. `long_edge` 0 means full size.
    pub fn render_jpeg(&mut self, long_edge: u32, quality: u8) -> Result<Vec<u8>, String> {
        let mut p = json!({"format": "jpg", "quality": quality.clamp(1, 100)});
        if long_edge > 0 {
            p["longEdge"] = json!(long_edge.min(MAX_LONG_EDGE));
        }
        self.export(&p)
    }

    /// Render the photo with export options given as JSON, as `app.export` takes them (e.g.
    /// `{"format": "jpg", "longEdge": 1600, "hdr": true}`: a JPEG with an HDR gain map when the photo
    /// is edited in HDR). The format defaults to JPEG.
    pub fn render(&mut self, params: &str) -> Result<Vec<u8>, String> {
        let mut p: serde_json::Value =
            if params.trim().is_empty() { json!({}) } else { serde_json::from_str(params).map_err(|e| format!("render: bad options: {e}"))? };
        let obj = p.as_object_mut().ok_or("render: the options must be a JSON object")?;
        obj.entry("format").or_insert(json!("jpg"));
        if let Some(n) = obj.get("longEdge").and_then(serde_json::Value::as_u64) {
            obj.insert("longEdge".into(), json!(n.min(u64::from(MAX_LONG_EDGE))));
        }
        self.export(&p)
    }

    fn export(&mut self, p: &serde_json::Value) -> Result<Vec<u8>, String> {
        let o = ExportOptions::from_params(p).map_err(|e| e.to_string())?;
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
    fn hdr_render_adds_a_gain_map_only_in_hdr() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-earthrise.jpg");
        let mut ed = Editor::open(path).unwrap();
        let has_gain_map = |b: &[u8]| b.windows(5).any(|w| w == b"hdrgm") || b.windows(9).any(|w| w == b"urn:iso:s");
        let sdr = ed.render(r#"{"longEdge": 256, "hdr": true}"#).unwrap();
        assert!(!has_gain_map(&sdr), "not edited in HDR: a plain JPEG");
        ed.command("develop.hdr", r#"{"enabled": true}"#).unwrap();
        ed.command("develop.set", r#"{"control": "light.exposure", "value": 1.5}"#).unwrap();
        let hdr = ed.render(r#"{"longEdge": 256, "hdr": true}"#).unwrap();
        assert_eq!(hdr.get(..2), Some(&[0xFF, 0xD8][..]), "a JPEG");
        assert!(has_gain_map(&hdr), "edited in HDR: the JPEG carries a gain map");
        assert!(ed.render("[1]").is_err());
    }

    #[test]
    fn curve_follows_the_region_sliders() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-earthrise.jpg");
        let mut ed = Editor::open(path).unwrap();
        let mid = |ed: &Editor| {
            let v: serde_json::Value = serde_json::from_str(&ed.curve(8).unwrap()).unwrap();
            assert_eq!(v["y"].as_array().unwrap().len(), 9);
            assert_eq!(v["splits"].as_array().unwrap().len(), 3);
            v["y"][4].as_f64().unwrap()
        };
        let flat = mid(&ed);
        assert!((flat - 0.5).abs() < 0.01, "no edit: the identity curve");
        let id = lightcraft_engine::pipeline::PARAM_AMOUNTS[1];
        ed.command("develop.set", &json!({"control": id, "value": 60}).to_string()).unwrap();
        assert!(mid(&ed) > flat + 0.01, "{id} +60 lifts the middle of the curve");
    }

    #[test]
    fn uncropped_render_shows_the_whole_frame_and_keeps_the_crop() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../docs/images/ba-earthrise.jpg");
        let mut ed = Editor::open(path).unwrap();
        ed.command("crop.set", r#"{"rect": [0.25, 0.25, 0.75, 0.75]}"#).unwrap();
        let cropped = ed.render(r#"{"longEdge": 400}"#).unwrap();
        let full = ed.render_uncropped(r#"{"longEdge": 400}"#).unwrap();
        assert_ne!(cropped, full, "the crop tool's image is not the cropped one");
        let v: serde_json::Value = serde_json::from_str(&ed.crop().unwrap()).unwrap();
        let rect: Vec<f64> = v["rect"].as_array().unwrap().iter().map(|x| x.as_f64().unwrap()).collect();
        assert!((rect[0] - 0.25).abs() < 1e-6 && (rect[2] - 0.75).abs() < 1e-6, "the crop is kept: {rect:?}");
        assert_eq!(v["frame"], json!([0.0, 0.0, 1.0, 1.0]), "no straighten: the whole photo");
        assert_eq!(cropped, ed.render(r#"{"longEdge": 400}"#).unwrap(), "the normal render is cropped again");
    }

    #[test]
    fn open_refuses_a_missing_file() {
        assert!(Editor::open("/nonexistent/lightcraft-ios-test.jpg").is_err());
    }
}
