//! Save backup: the commands the Games hub calls. Copy-only; see `pcopti_core::saves` for the rules
//! (never deletes a save, never follows a link, a restore keeps a before-restore copy) and
//! `pcopti_core::saves_manifest` for how a game's save folders are found.
//!
//! The list of where games keep their saves is downloaded only when the user asks. Backups go to
//! `%LOCALAPPDATA%\PC-Opti\save-backups\<game>\<time>\` (local, not the roaming profile: saves can be big).

use crate::{blocking, scanned_game};
use pcopti_core::saves::{self, Note};
use pcopti_core::saves_manifest::Manifest;
use serde::Serialize;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

static MANIFEST: Mutex<Option<Arc<Manifest>>> = Mutex::new(None);
/// One backup or restore at a time.
static WORKING: Mutex<()> = Mutex::new(());

fn local_dir() -> PathBuf {
    std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("PC-Opti")
}
fn manifest_path() -> PathBuf {
    local_dir().join("save-locations").join("manifest.yaml")
}
fn backups_root() -> PathBuf {
    local_dir().join("save-backups")
}

/// The list, read once and kept. `None` when it has not been downloaded.
fn manifest() -> Result<Option<Arc<Manifest>>, String> {
    if let Some(m) = MANIFEST.lock().map_err(|_| "busy".to_string())?.as_ref() {
        return Ok(Some(m.clone()));
    }
    let path = manifest_path();
    let text = match std::fs::read_to_string(&path) {
        Ok(t) => t,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(format!("The save-location list could not be read: {e}")),
    };
    let m = Arc::new(Manifest::parse(&text)?);
    *MANIFEST.lock().map_err(|_| "busy".to_string())? = Some(m.clone());
    Ok(Some(m))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ListStatus {
    downloaded: bool,
    games: usize,
    /// Unix seconds the list was last fetched, if downloaded.
    updated_at: Option<u64>,
    /// Shown by the screen next to the download button.
    credit: &'static str,
}

fn status_now() -> Result<ListStatus, String> {
    let m = manifest()?;
    let updated_at = std::fs::metadata(manifest_path()).and_then(|m| m.modified()).ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map(|d| d.as_secs());
    Ok(ListStatus { downloaded: m.is_some(), games: m.map_or(0, |m| m.len()), updated_at, credit: "Save locations come from the Ludusavi manifest (MIT licence, by mtkennerly), compiled from PCGamingWiki. Downloaded when you ask, never changed." })
}

#[tauri::command]
pub async fn saves_status() -> Result<ListStatus, String> {
    blocking(status_now).await
}

/// Downloads (or refreshes) the list. Only the user's click should call this.
#[tauri::command]
pub async fn saves_download() -> Result<ListStatus, String> {
    blocking(|| {
        pcopti_win::saves::refresh(&manifest_path())?;
        *MANIFEST.lock().map_err(|_| "busy".to_string())? = None;
        status_now()
    })
    .await
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Folder {
    path: String,
    files: usize,
    bytes: u64,
    /// Set when this one folder could not be looked at (too big, unreadable). The other folders still show.
    problem: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Backup {
    dir_name: String,
    pub(crate) taken_at: String,
    /// "manual" or "before-restore".
    kind: String,
    files: usize,
    bytes: u64,
}

fn backup_of(dir_name: String, n: &Note) -> Backup {
    Backup { dir_name, taken_at: n.taken_at.clone(), kind: n.kind.clone(), files: n.files.len(), bytes: n.files.iter().map(|f| f.size).sum() }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameSaves {
    /// The list has been downloaded.
    pub(crate) list_downloaded: bool,
    /// The game is in the list.
    pub(crate) known: bool,
    pub(crate) folders: Vec<Folder>,
    pub(crate) backups: Vec<Backup>,
    /// The game's program is running now, so a backup or restore would be refused.
    pub(crate) running: bool,
}

/// Whether the game may be running. When the list of programs cannot be read this says yes, the same as the
/// backup and restore commands, which refuse in that case.
fn is_running(exe: &str) -> bool {
    !exe.trim().is_empty() && pcopti_win::procs::running_exes().map(|r| r.contains(&exe.trim().to_ascii_lowercase())).unwrap_or(true)
}

fn folders_of(g: &pcopti_core::games::FoundGame, m: &Manifest) -> Result<Vec<PathBuf>, String> {
    Ok(m.locate(g, &pcopti_win::saves::env()))
}

/// What Lathe found for one game: its save folders and the backups so far.
#[tauri::command]
pub async fn saves_for_game(id: String) -> Result<GameSaves, String> {
    blocking(move || {
        let g = scanned_game(&id)?;
        let backups = saves::list(&backups_root(), &g.name).into_iter().map(|l| backup_of(l.dir_name, &l.note)).collect();
        let Some(m) = manifest()? else {
            return Ok(GameSaves { list_downloaded: false, known: false, folders: vec![], backups, running: false });
        };
        let known = m.find(&g).is_some();
        let mut folders = Vec::new();
        for p in folders_of(&g, &m)? {
            let path = p.display().to_string();
            match saves::preview(std::slice::from_ref(&p)) {
                Ok(pv) => folders.push(Folder { path, files: pv.files, bytes: pv.bytes, problem: None }),
                Err(e) => folders.push(Folder { path, files: 0, bytes: 0, problem: Some(e) }),
            }
        }
        Ok(GameSaves { list_downloaded: true, known, folders, backups, running: is_running(&g.exe) })
    })
    .await
}

fn guard(g: &pcopti_core::games::FoundGame) -> Result<(), String> {
    let running = pcopti_win::procs::running_exes().ok();
    saves::may_touch(&g.name, &g.exe, running.as_ref())
}

/// Copies the game's save folders into a new backup.
#[tauri::command]
pub async fn saves_backup(id: String) -> Result<Backup, String> {
    blocking(move || {
        let _w = WORKING.lock().map_err(|_| "Another backup is running".to_string())?;
        let g = scanned_game(&id)?;
        guard(&g)?;
        let m = manifest()?.ok_or("Download the save-location list first.")?;
        let folders = folders_of(&g, &m)?;
        if folders.is_empty() {
            return Err(format!("Lathe did not find a save folder for {} on this PC.", g.name));
        }
        let (dir, note) = saves::backup_named(&g.name, &folders, &backups_root(), &pcopti_win::now_local())?;
        Ok(backup_of(dir, &note))
    })
    .await
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RestoreResult {
    files: usize,
    /// The folder name of the copy of what was there before, so the screen can offer to undo.
    safety_backup: Option<String>,
}

/// Puts a backup back. What is there now is copied to a "before-restore" backup first.
#[tauri::command]
pub async fn saves_restore(id: String, backup: String) -> Result<RestoreResult, String> {
    blocking(move || {
        let _w = WORKING.lock().map_err(|_| "Another backup is running".to_string())?;
        let g = scanned_game(&id)?;
        guard(&g)?;
        let m = manifest()?.ok_or("Download the save-location list first.")?;
        // Where the game keeps its saves now, from a fresh look: never from the backup's own note.
        let current = m.locate_for_restore(&g, &pcopti_win::saves::env());
        let r = saves::restore(&backups_root(), &g.name, &backup, &current, &pcopti_win::now_local())?;
        Ok(RestoreResult { files: r.files, safety_backup: r.safety_backup })
    })
    .await
}
