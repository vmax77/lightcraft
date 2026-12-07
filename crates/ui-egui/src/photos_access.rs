//! When macOS doesn't let LightCraft read an Apple Photos library (issue #1622): instead of a
//! toast that goes, a dialog says what to allow and where, and opens that page of System
//! Settings (`applePhotos.openPrivacySettings {access}`, also for agents). Nothing is allowed
//! for the person: they turn it on themselves.

use lightcraft_engine::Access;
use serde_json::{Value, json};

use crate::LightcraftApp;

/// The System Settings pages, by access. The desktop app opens these, and only these, besides
/// `https://` links.
pub const SETTINGS_URLS: [(Access, &str); 2] = [
    (Access::LibraryFiles, "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"),
    (Access::Photos, "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos"),
];

pub fn settings_url(access: Access) -> &'static str {
    SETTINGS_URLS.iter().find(|(a, _)| *a == access).map_or(SETTINGS_URLS[0].1, |(_, url)| url)
}

/// Whether `url` is one of [`SETTINGS_URLS`].
pub fn is_settings_url(url: &str) -> bool {
    SETTINGS_URLS.iter().any(|(_, u)| *u == url)
}

/// Show the dialog for `access` (`error`: what macOS said), unless another dialog is open, which
/// a refused read must not replace: then a toast says it.
pub fn offer(app: &mut LightcraftApp, ctx: &egui::Context, access: Access, error: String) {
    if app.ui.dialog.is_none() || matches!(app.ui.dialog, Some(crate::state::Dialog::PhotosAccess { .. })) {
        app.ui.dialog = Some(crate::state::Dialog::PhotosAccess { access: access.name().to_string(), error });
    } else {
        app.toast(ctx, error);
    }
}

/// Say `text`, why a save, sync or iCloud download through PhotoKit failed: in the dialog when the
/// person turned off LightCraft's access to Photos, else in a toast.
pub fn photos_failed(app: &mut LightcraftApp, ctx: &egui::Context, text: String) {
    if Access::photos_turned_off() {
        offer(app, ctx, Access::Photos, text);
    } else {
        app.toast(ctx, text);
    }
}

/// `applePhotos.openPrivacySettings {access?: "libraryFiles" | "photos"}`: open that page of
/// System Settings (default: libraryFiles).
pub fn open_settings(app: &mut LightcraftApp, p: &Value) -> Result<Value, String> {
    let name = p.get("access").and_then(Value::as_str).unwrap_or(Access::LibraryFiles.name());
    let access = Access::from_name(name).ok_or_else(|| format!("unknown access `{name}`: libraryFiles or photos"))?;
    if !cfg!(target_os = "macos") {
        return Err("the privacy settings for Apple Photos are on macOS only".into());
    }
    let url = settings_url(access);
    let open = app.services.open_url.as_mut().ok_or("can't open System Settings here")?;
    open(url)?;
    Ok(json!({"access": access.name(), "url": url}))
}

/// The dialog's words: what happened, then where to allow it, in steps.
pub fn body(ui: &mut egui::Ui, access: &str, error: &str) {
    let t = crate::theme::Tokens::get(ui.ctx());
    let photos = Access::from_name(access) == Some(Access::Photos);
    let (head, steps, promise): (&str, [&str; 3], &str) = if photos {
        (
            "macOS didn't allow LightCraft to use your Photos library.",
            ["Click Open System Settings: it opens Privacy & Security › Photos.", "Set LightCraft to Full Access.", "Come back and try again."],
            "LightCraft changes a photo in Photos only when you save an edit to it.",
        )
    } else {
        (
            "macOS didn't allow LightCraft to read this Photos library.",
            [
                "Click Open System Settings: it opens Privacy & Security › Full Disk Access.",
                "Turn on LightCraft. If it isn't in the list, add it with the + button.",
                "If macOS asks, quit and reopen LightCraft. Then open All Photos again.",
            ],
            "Reading the library changes nothing in it.",
        )
    };
    ui.add(egui::Label::new(egui::RichText::new(crate::i18n::tr(head)).strong()).wrap());
    ui.add_space(4.0);
    for (i, step) in steps.iter().enumerate() {
        ui.add(egui::Label::new(format!("{}. {}", i + 1, crate::i18n::tr(step))).wrap());
    }
    ui.add_space(4.0);
    ui.add(egui::Label::new(egui::RichText::new(crate::i18n::tr(promise)).color(t.text_dim)).wrap());
    if !error.is_empty() {
        ui.add(egui::Label::new(egui::RichText::new(error).small().color(t.text_dim)).wrap());
    }
}
