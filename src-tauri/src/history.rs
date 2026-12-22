//! "What changed since it was fine?": scan snapshots, the timeline and "PC was fine here". Read-only except for
//! the history file itself; nothing here changes a setting. See `pcopti_core::history` for what is and is not known.

use crate::{blocking, journal_path};
use pcopti_core::history::{self, Event, History, ResetTweak, Snapshot};
use pcopti_core::journal::Journal;
use pcopti_core::scan::FactFile;
use pcopti_win::winreg_impl::WinRegistry;
use serde::Serialize;

pub(crate) fn history_path() -> std::path::PathBuf {
    journal_path().with_file_name("scan-history.json")
}

/// Remembers this scan. A history file that cannot be read is left as it is (and this scan is not added),
/// rather than overwritten.
pub(crate) fn remember_scan(file: &FactFile, report: &pcopti_core::scan::Report) {
    let path = history_path();
    let Ok(mut h) = History::try_load(&path) else { return };
    h.push(history::snapshot_of(file, &pcopti_win::now_local()).with_findings(report));
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    let _ = h.save(&path);
}

fn load() -> Result<History, String> {
    History::try_load(&history_path())
}

fn journal() -> Result<Journal, String> {
    Journal::try_load(&journal_path())
}

#[tauri::command]
pub async fn get_timeline() -> Result<Vec<Event>, String> {
    blocking(|| Ok(history::timeline(&load()?, &journal()?))).await
}

/// What is new since the scan before the newest one: drivers and Windows changes, and what Lathe changed or put
/// back. Alerts join this list once the alerts center is in. Read-only.
#[tauri::command]
pub async fn get_whats_new() -> Result<pcopti_core::whats_new::Strip, String> {
    blocking(|| {
        let h = load()?;
        let since = h.snapshots.get(1).and_then(|s| pcopti_win::local_to_epoch(&s.taken_at).map(|e| (s.taken_at.as_str(), e)));
        Ok(pcopti_core::whats_new::compose(&h, &journal()?, &[], since))
    })
    .await
}

#[derive(Serialize)]
pub struct SinceFine {
    since: String,
    changes: Vec<Event>,
}

#[tauri::command]
pub async fn get_since_fine() -> Result<Option<SinceFine>, String> {
    blocking(|| Ok(history::since_fine(&load()?).map(|(since, changes)| SinceFine { since, changes }))).await
}

#[tauri::command]
pub async fn get_reset_tweaks() -> Result<Vec<ResetTweak>, String> {
    blocking(|| Ok(history::reset_tweaks(&load()?, &journal()?, &WinRegistry))).await
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotRow {
    taken_at: String,
    fine: bool,
}

#[tauri::command]
pub async fn get_history_snapshots() -> Result<Vec<SnapshotRow>, String> {
    blocking(|| Ok(load()?.snapshots.iter().map(|s: &Snapshot| SnapshotRow { taken_at: s.taken_at.clone(), fine: s.fine }).collect())).await
}

/// Compares two saved scans by their `takenAt` times (the earlier one first or second, either works).
#[tauri::command]
pub async fn compare_scans(a: String, b: String) -> Result<pcopti_core::scan_compare::Comparison, String> {
    blocking(move || {
        let h = load()?;
        let find = |t: &str| h.snapshots.iter().find(|s| s.taken_at == t).ok_or_else(|| "That scan is no longer in the history.".to_string());
        let (x, y) = (find(&a)?, find(&b)?);
        let (earlier, later) = if x.taken_at <= y.taken_at { (x, y) } else { (y, x) };
        Ok(pcopti_core::scan_compare::compare(earlier, later))
    })
    .await
}

#[tauri::command]
pub async fn mark_fine(taken_at: String) -> Result<(), String> {
    blocking(move || {
        let mut h = load()?;
        if !h.mark_fine(&taken_at) {
            return Err("That scan is no longer in the history.".into());
        }
        h.save(&history_path())
    })
    .await
}

#[tauri::command]
pub async fn clear_fine() -> Result<(), String> {
    blocking(|| {
        let mut h = load()?;
        h.clear_fine();
        h.save(&history_path())
    })
    .await
}
