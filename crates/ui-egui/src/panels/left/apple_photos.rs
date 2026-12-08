//! The Apple Photos section (issue #1622): All Photos, Favourites and the library's albums and
//! folders. A row shows its photos as proxies in the grid (`applePhotos.show`, read on a worker);
//! the albums are listed once the library has been read.

use lightcraft_engine::photos_browse::{PhotosAlbumRow, PhotosView};

use super::rows::{MAX_DEPTH, Said, SideEvent, SideRow, SideSpec, set_tree_open, side_list, tree_inside, tree_open};
use super::{LibrarySource, LightcraftApp, json};

/// How many rows the section has (for its empty hint): All Photos and Favourites, then the
/// top-level albums and folders.
pub(super) fn apple_photos_row_count(app: &LightcraftApp) -> usize {
    2 + app.session.photos_browse.as_ref().map_or(0, |b| b.albums.iter().filter(|a| a.parent.is_none()).count())
}

/// The section's rows, and what choosing each does (by its key).
#[derive(Default)]
struct Built {
    rows: Vec<SideRow>,
    picks: Vec<(String, Pick)>,
}

/// What a row of the section shows when chosen.
enum Pick {
    Show(serde_json::Value),
    /// A folder is no view of its own: its row folds it, like the library's album folders.
    Fold(egui::Id),
}

pub(super) fn apple_photos_rows(app: &mut LightcraftApp, ui: &mut egui::Ui) {
    let shown = (app.session.source == LibrarySource::ApplePhotos)
        .then(|| app.session.photos_browse.as_ref().map(|b| (b.view.clone(), b.members.len())))
        .flatten();
    let reading = app.photos_task.is_some();
    let count_of = |view: &PhotosView| shown.as_ref().filter(|(v, _)| v == view && !reading).map(|(_, n)| *n);
    let mut built = Built::default();
    for (id, icon, label, view, params) in [
        ("applePhotos:all", "image", "All Photos", PhotosView::All, json!({"view": "all"})),
        ("applePhotos:favourites", "star", "Favourites", PhotosView::Favourites, json!({"view": "favourites"})),
    ] {
        built.rows.push(SideRow::new(id, icon, crate::i18n::tr(label)).count(count_of(&view)));
        built.picks.push((id.to_string(), Pick::Show(params)));
    }
    let albums = app.session.photos_browse.as_ref().map(|b| b.albums.clone()).unwrap_or_default();
    flatten(ui, &albums, None, 0, &count_of, &mut built, None);
    let Built { rows, picks } = built;
    let selected = shown.as_ref().map(|(v, _)| match v {
        PhotosView::All => "applePhotos:all".to_string(),
        PhotosView::Favourites => "applePhotos:favourites".to_string(),
        PhotosView::Album { uuid } => format!("applePhotos:album:{uuid}"),
    });
    let spec = SideSpec::new("applePhotos", crate::i18n::tr("Apple Photos"), app.ui.show_counts).selected(selected.as_deref());
    for event in side_list(ui, spec, rows).events {
        let (key, open) = match &event {
            SideEvent::Activate(key) => (key, None),
            SideEvent::Open { key, open } => (key, Some(*open)),
            SideEvent::Menu { .. } => continue,
        };
        match picks.iter().find(|(k, _)| k == key).map(|(_, pick)| pick) {
            Some(Pick::Show(params)) if open.is_none() => run_show(app, ui, params.clone()),
            Some(Pick::Fold(id)) => {
                let now = open.unwrap_or_else(|| !tree_open(ui, *id, false, None));
                set_tree_open(ui, *id, now);
            }
            _ => {}
        }
    }
}

fn run_show(app: &mut LightcraftApp, ui: &egui::Ui, params: serde_json::Value) {
    if let Err(e) = app.run("applePhotos.show", params) {
        app.toast(ui.ctx(), e);
    }
}

/// The rows of the albums and folders inside `parent` (`None`: the top level), in the library's
/// order, and of what the open folders hold. `above`: what holds for these rows from the folders
/// above them ([`tree_inside`]).
fn flatten(
    ui: &egui::Ui,
    all: &[PhotosAlbumRow],
    parent: Option<&str>,
    depth: usize,
    count_of: &dyn Fn(&PhotosView) -> Option<usize>,
    built: &mut Built,
    above: Option<Said>,
) {
    if depth > MAX_DEPTH {
        return;
    }
    for album in all.iter().filter(|a| a.parent.as_deref() == parent) {
        let title = if album.title.is_empty() { crate::i18n::tr("Untitled").to_string() } else { album.title.clone() };
        if album.folder {
            let id = format!("applePhotos:folder:{}", album.uuid);
            let open_id = egui::Id::unique(("applePhotos-folder-open", album.uuid.as_str()));
            let has_children = all.iter().any(|a| a.parent.as_deref() == Some(album.uuid.as_str()));
            let open = has_children && tree_open(ui, open_id, false, above);
            let mut row = SideRow::new(id.clone(), "folder", title).depth(depth);
            if has_children {
                row = row.group(open, format!("applePhotosToggle:{}", album.uuid));
            }
            built.rows.push(row);
            built.picks.push((id, Pick::Fold(open_id)));
            if open {
                flatten(ui, all, Some(&album.uuid), depth + 1, count_of, built, tree_inside(ui, open_id, above));
            }
        } else {
            let id = format!("applePhotos:album:{}", album.uuid);
            let count = count_of(&PhotosView::Album { uuid: album.uuid.clone() });
            built.rows.push(SideRow::new(id.clone(), "bookmark", title).count(count).depth(depth));
            built.picks.push((id, Pick::Show(json!({"album": album.uuid}))));
        }
    }
}
