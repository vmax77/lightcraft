//! What kind of error a command returned, for code that decides on it (#1046).
//!
//! A frontend that reacts to an error (offers a model download, says "cancelled" in its own words
//! instead of showing a failure) matches [`EngineError::kind`], never the message: messages are
//! for people, get reworded, and will be translated.

use crate::EngineError;

/// A model a feature needs and LightCraft downloads only when the person agrees.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum AiModel {
    /// YuNet, which finds faces (`faces.detect`; installed in Settings ▸ Faces).
    FaceDetector,
    /// SAM 3, behind Object and Describe masks (`segment.model.download`).
    Sam3,
}

/// What macOS (or the system) didn't allow LightCraft to reach, so a frontend can say where to
/// allow it.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Access {
    /// Reading a Photos library's files (`Photos.sqlite`, its originals): System Settings ›
    /// Privacy & Security › Full Disk Access.
    LibraryFiles,
    /// PhotoKit, for saving edits and downloading from iCloud: System Settings › Privacy &
    /// Security › Photos.
    Photos,
}

impl Access {
    /// Its name in commands and results (`applePhotos.openPrivacySettings {access}`).
    pub fn name(self) -> &'static str {
        match self {
            Self::LibraryFiles => "libraryFiles",
            Self::Photos => "photos",
        }
    }

    pub fn from_name(name: &str) -> Option<Self> {
        [Self::LibraryFiles, Self::Photos].into_iter().find(|a| a.name() == name)
    }

    /// Whether the person turned off LightCraft's access to Photos (Privacy & Security › Photos),
    /// so a save, sync or iCloud download that failed through PhotoKit failed for that, and a
    /// frontend can say where to turn it back on. Never asks; false where there is no PhotoKit, and
    /// when a policy forbids access (nothing the person can change).
    #[cfg(not(target_arch = "wasm32"))]
    pub fn photos_turned_off() -> bool {
        lightcraft_photokit::access().is_ok_and(|a| a == lightcraft_photokit::Access::Denied)
    }

    #[cfg(target_arch = "wasm32")]
    pub fn photos_turned_off() -> bool {
        false
    }
}

/// The kind of an [`EngineError`] (or of an error a frontend raised itself: [`ErrorKind::Other`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum ErrorKind {
    UnknownCommand,
    Disabled,
    BadParams,
    Catalog,
    NotSaved,
    LibraryInUse,
    LightroomCatalog,
    /// The work was cancelled: not a failure.
    Cancelled,
    /// The feature needs this model, which is not installed (or still downloading).
    ModelMissing(AiModel),
    /// The system didn't allow this access; the person can allow it in its settings.
    NoAccess(Access),
    Other,
}

impl EngineError {
    /// What kind of error this is: decide on this, not on the message.
    pub fn kind(&self) -> ErrorKind {
        match self {
            Self::UnknownCommand(_) => ErrorKind::UnknownCommand,
            Self::Disabled(..) => ErrorKind::Disabled,
            Self::BadParams { .. } => ErrorKind::BadParams,
            Self::Catalog(_) => ErrorKind::Catalog,
            Self::NotSaved(_) => ErrorKind::NotSaved,
            Self::LibraryInUse(_) => ErrorKind::LibraryInUse,
            Self::LightroomCatalog { .. } => ErrorKind::LightroomCatalog,
            Self::Cancelled(_) => ErrorKind::Cancelled,
            Self::ModelMissing { model, .. } => ErrorKind::ModelMissing(*model),
            Self::NoAccess { access, .. } => ErrorKind::NoAccess(*access),
            Self::Other(_) => ErrorKind::Other,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_kind_does_not_depend_on_the_message() {
        let cancelled = EngineError::Cancelled("Lightroom-Import abgebrochen".into());
        assert_eq!(cancelled.kind(), ErrorKind::Cancelled);
        assert_eq!(cancelled.to_string(), "Lightroom-Import abgebrochen", "the message is shown as is");
        let missing = EngineError::ModelMissing { model: AiModel::Sam3, msg: "any wording".into() };
        assert_eq!(missing.kind(), ErrorKind::ModelMissing(AiModel::Sam3));
        assert_eq!(missing.to_string(), "any wording");
        // an `Other` whose text reads like a cancellation or a missing model is still `Other`
        assert_eq!(EngineError::Other("The SAM 3 model is not installed; cancelled".into()).kind(), ErrorKind::Other);
        let refused = EngineError::NoAccess { access: Access::LibraryFiles, msg: "any wording".into() };
        assert_eq!(refused.kind(), ErrorKind::NoAccess(Access::LibraryFiles));
        assert_eq!(Access::from_name(Access::Photos.name()), Some(Access::Photos));
    }
}
