//! Upgrade swapper, the part that changes files: copy a verified file over a game's upscaler file after backing
//! the old one up, and put the backup back later. Every step is checked, and a failure puts things back.
//! The callers (the commands) have already re-scanned, re-checked the signature and the known list, and that the
//! game is closed; this module re-checks the hashes, because a file can change between the scan and the click.

use pcopti_core::upscalers::{plan_undo, BackupManifest, UndoRefusal};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};

/// What is stored next to a backup. Everything the Restore list and an undo need.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StoredBackup {
    pub id: String,
    pub game_name: String,
    /// Exe that starts the game, to tell whether it is running before a restore.
    #[serde(default)]
    pub game_exe: String,
    pub file: String,
    pub time: String,
    pub backed_up_version: String,
    pub target_path: String,
    pub manifest: BackupManifest,
    #[serde(default)]
    pub restored: bool,
}

const MANIFEST: &str = "manifest.json";

fn sha256_of(path: &Path) -> Result<String, String> {
    use std::io::Read;
    let mut f = std::fs::File::open(path).map_err(|e| format!("Could not read {}: {e}", path.display()))?;
    let mut h = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Whether the path or any folder above it, up to `root`, is a link or junction.
fn goes_through_link(root: &Path, path: &Path) -> bool {
    let mut cur = Some(path);
    while let Some(p) = cur {
        if p == root {
            return false;
        }
        match std::fs::symlink_metadata(p) {
            Ok(m) => {
                #[cfg(windows)]
                let link = {
                    use std::os::windows::fs::MetadataExt;
                    m.file_attributes() & 0x400 != 0
                };
                #[cfg(not(windows))]
                let link = m.file_type().is_symlink();
                if link {
                    return true;
                }
            }
            Err(_) => return true,
        }
        cur = p.parent();
    }
    true // never reached `root`: the path is not inside it
}

/// Copies `from` to `to` through a temporary file next to `to`, so `to` is never half-written, and checks the hash.
fn copy_checked(from: &Path, to: &Path, expect_sha: &str) -> Result<(), String> {
    let tmp = to.with_extension("lathe-tmp");
    let _ = std::fs::remove_file(&tmp);
    std::fs::copy(from, &tmp).map_err(|e| format!("Could not copy the file: {e}"))?;
    let got = sha256_of(&tmp).inspect_err(|_| { let _ = std::fs::remove_file(&tmp); })?;
    if !got.eq_ignore_ascii_case(expect_sha) {
        let _ = std::fs::remove_file(&tmp);
        return Err("The copied file did not match what was checked. Nothing was changed.".into());
    }
    std::fs::rename(&tmp, to).map_err(|e| {
        let _ = std::fs::remove_file(&tmp);
        format!("Could not replace the file (is the game still open?): {e}")
    })
}

pub struct SwapInput<'a> {
    pub game_id: &'a str,
    pub game_name: &'a str,
    pub game_exe: &'a str,
    pub install_dir: &'a Path,
    pub rel_path: &'a str,
    pub source: &'a Path,
    pub expect_source_sha: &'a str,
    pub expect_target_sha: &'a str,
    pub from_version: &'a str,
    pub backup_dir: &'a Path,
    pub time: &'a str,
}

/// Backs up the game's file, then replaces it. On any failure after the backup, the original is put back.
pub fn swap(i: &SwapInput) -> Result<StoredBackup, String> {
    // Only plain names below the game's folder: no "..", no drive or root, so the path cannot climb out.
    if !Path::new(i.rel_path).components().all(|c| matches!(c, std::path::Component::Normal(_))) || i.rel_path.is_empty() {
        return Err("The file is outside the game's folder, so Lathe leaves it alone.".into());
    }
    let target = i.install_dir.join(i.rel_path);
    if goes_through_link(i.install_dir, &target) {
        return Err("The file is behind a link or outside the game's folder, so Lathe leaves it alone.".into());
    }
    if std::fs::metadata(&target).map(|m| m.permissions().readonly()).unwrap_or(true) {
        return Err("The file is read-only or missing, so Lathe leaves it alone.".into());
    }
    // Both files must still be the ones that were checked.
    if !sha256_of(&target)?.eq_ignore_ascii_case(i.expect_target_sha) {
        return Err("The game's file changed since the scan. Scan again.".into());
    }
    if !sha256_of(i.source)?.eq_ignore_ascii_case(i.expect_source_sha) {
        return Err("The newer file changed since the scan. Scan again.".into());
    }
    let id = format!("{}-{}", pcopti_core::upscalers::safe_dir_name(i.game_id), i.time.replace([':', '-', 'T', 'Z'], ""));
    let dir = i.backup_dir.join(&id);
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not make the backup folder: {e}"))?;
    let file_name = target.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let backup_file = dir.join(&file_name);
    let fail = |msg: String| {
        let _ = std::fs::remove_dir_all(&dir);
        Err(msg)
    };
    if let Err(e) = copy_checked(&target, &backup_file, i.expect_target_sha) {
        return fail(format!("The backup failed, so nothing was changed. {e}"));
    }
    let stored = StoredBackup {
        id,
        game_name: i.game_name.to_string(),
        game_exe: i.game_exe.to_string(),
        file: file_name,
        time: i.time.to_string(),
        backed_up_version: i.from_version.to_string(),
        target_path: target.to_string_lossy().into_owned(),
        manifest: BackupManifest {
            game_id: i.game_id.to_string(),
            rel_path: i.rel_path.to_string(),
            backup_file: backup_file.to_string_lossy().into_owned(),
            original_sha256: i.expect_target_sha.to_ascii_lowercase(),
            written_sha256: i.expect_source_sha.to_ascii_lowercase(),
        },
        restored: false,
    };
    // The manifest is written before the game's file changes, so a crash leaves a backup that can be restored.
    let text = serde_json::to_string_pretty(&stored).map_err(|e| e.to_string())?;
    if let Err(e) = std::fs::write(dir.join(MANIFEST), text) {
        return fail(format!("Could not save the backup note, so nothing was changed. {e}"));
    }
    if let Err(e) = copy_checked(i.source, &target, i.expect_source_sha) {
        // Nothing was replaced when the rename failed; if it was, the hash check below catches it.
        if sha256_of(&target).map(|h| !h.eq_ignore_ascii_case(i.expect_target_sha)).unwrap_or(true) {
            let _ = copy_checked(&backup_file, &target, i.expect_target_sha);
        }
        return Err(e);
    }
    Ok(stored)
}

/// Why a backup cannot be restored right now, as plain words, or `None` when it can.
pub fn restore_blocker(b: &StoredBackup, game_running: bool) -> Option<String> {
    if b.restored {
        return Some("Already restored.".into());
    }
    let current = match sha256_of(Path::new(&b.target_path)) {
        Ok(h) => h,
        Err(_) => return Some("The file is missing, so there is nothing to put back over.".into()),
    };
    match plan_undo(&b.manifest, &current, game_running) {
        Ok(()) => None,
        Err(UndoRefusal::ChangedSince) => Some("The game updated this file since.".into()),
        Err(UndoRefusal::GameRunning) => Some("Close the game first.".into()),
    }
}

/// Puts the backed-up file back, if it is still the file Lathe wrote.
pub fn restore(b: &StoredBackup, game_running: bool, backup_root: &Path) -> Result<(), String> {
    if let Some(why) = restore_blocker(b, game_running) {
        return Err(why);
    }
    let backup = Path::new(&b.manifest.backup_file);
    if !backup.starts_with(backup_root) {
        return Err("This backup note does not point into Lathe's backup folder, so it was ignored.".into());
    }
    copy_checked(backup, Path::new(&b.target_path), &b.manifest.original_sha256)?;
    let mut done = b.clone();
    done.restored = true;
    if let Some(dir) = backup.parent() {
        let _ = serde_json::to_string_pretty(&done).map(|t| std::fs::write(dir.join(MANIFEST), t));
    }
    Ok(())
}

/// Every stored backup under `root`, newest first. Unreadable notes are skipped.
pub fn list(root: &Path) -> Vec<StoredBackup> {
    let mut out: Vec<StoredBackup> = Vec::new();
    let Ok(games) = std::fs::read_dir(root) else { return out };
    for g in games.flatten() {
        let Ok(backups) = std::fs::read_dir(g.path()) else { continue };
        for b in backups.flatten() {
            if let Ok(text) = std::fs::read_to_string(b.path().join(MANIFEST)) {
                if let Ok(s) = serde_json::from_str::<StoredBackup>(&text) {
                    out.push(s);
                }
            }
        }
    }
    out.sort_by(|a, b| b.time.cmp(&a.time));
    out
}

/// Re-reads everything for the one game and file the user clicked, plans again from fresh facts, and swaps.
/// The game must be closed; the plan, the signatures and both hashes are checked again here.
pub fn apply(games: &[pcopti_core::games::FoundGame], game_id: &str, file: &str, running_exes: &std::collections::HashSet<String>) -> Result<StoredBackup, String> {
    let gathered = crate::upscalers::gather(games)?;
    let plan = pcopti_core::upscaler_view::plan_for(&gathered, &crate::upscalers::known_files()?, running_exes, game_id, file)?;
    let game = games.iter().find(|g| g.id == game_id).ok_or("That game is not in the scan. Scan again.")?;
    let from = String::from(plan.from_version.clone());
    let dir = backups_dir().join(pcopti_core::upscalers::safe_dir_name(game_id));
    let time = chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string();
    swap(&SwapInput {
        game_id,
        game_name: &game.name,
        game_exe: &game.exe,
        install_dir: Path::new(&game.install_dir),
        rel_path: &plan.rel_path,
        source: Path::new(&plan.source_path),
        expect_source_sha: &plan.to_sha256,
        expect_target_sha: &plan.from_sha256,
        from_version: &from,
        backup_dir: &dir,
        time: &time,
    })
}

pub fn backups_dir() -> PathBuf {
    PathBuf::from(crate::upscalers::backup_root())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-apply-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }
    fn sha(b: &[u8]) -> String {
        Sha256::digest(b).iter().map(|x| format!("{x:02x}")).collect()
    }
    struct Rig {
        root: PathBuf,
        game: PathBuf,
        source: PathBuf,
        backups: PathBuf,
        bdir: PathBuf,
    }
    fn rig(name: &str) -> Rig {
        let root = temp(name);
        let game = root.join("game");
        std::fs::create_dir_all(game.join("bin")).unwrap();
        std::fs::write(game.join("bin/nvngx_dlss.dll"), b"old dll").unwrap();
        let source = root.join("other_nvngx_dlss.dll");
        std::fs::write(&source, b"new dll").unwrap();
        Rig { backups: root.join("backups"), bdir: root.join("backups").join("Steam_Game_1"), root, game, source }
    }
    fn input<'a>(r: &'a Rig, src_sha: &'a str, tgt_sha: &'a str) -> SwapInput<'a> {
        SwapInput { game_id: "Steam:Game 1", game_name: "Game 1", game_exe: "game.exe", install_dir: &r.game, rel_path: "bin/nvngx_dlss.dll", source: &r.source, expect_source_sha: src_sha, expect_target_sha: tgt_sha, from_version: "3.7.0.0", backup_dir: &r.bdir, time: "2026-12-22T06:00:00Z" }
    }

    #[test]
    fn a_swap_backs_up_then_replaces_and_restore_puts_the_old_file_back() {
        let r = rig("roundtrip");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"new dll");
        assert_eq!(std::fs::read(&b.manifest.backup_file).unwrap(), b"old dll");
        assert!(b.id.starts_with("Steam_Game_1-"));
        assert_eq!(list(&r.backups).len(), 1);
        assert_eq!(restore_blocker(&b, false), None);
        restore(&b, false, &r.backups).unwrap();
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"old dll");
        assert!(list(&r.backups)[0].restored);
        assert_eq!(restore_blocker(&list(&r.backups)[0], false).as_deref(), Some("Already restored."));
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn a_changed_source_or_target_changes_nothing() {
        let r = rig("changed");
        assert!(swap(&input(&r, &sha(b"something else"), &sha(b"old dll"))).is_err());
        assert!(swap(&input(&r, &sha(b"new dll"), &sha(b"something else"))).is_err());
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"old dll");
        assert!(list(&r.backups).is_empty());
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn restore_refuses_when_the_game_updated_the_file_or_is_running() {
        let r = rig("updated");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        assert_eq!(restore_blocker(&b, true).as_deref(), Some("Close the game first."));
        std::fs::write(r.game.join("bin/nvngx_dlss.dll"), b"patched by the game").unwrap();
        assert_eq!(restore_blocker(&b, false).as_deref(), Some("The game updated this file since."));
        assert!(restore(&b, false, &r.backups).is_err());
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"patched by the game");
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn a_backup_note_pointing_outside_the_backup_folder_is_not_trusted() {
        let r = rig("outside");
        let mut b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        let evil = r.root.join("evil.dll");
        std::fs::write(&evil, b"old dll").unwrap();
        b.manifest.backup_file = evil.to_string_lossy().into_owned();
        assert!(restore(&b, false, &r.backups).unwrap_err().contains("ignored"));
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_file_behind_a_link_is_left_alone() {
        let r = rig("link");
        let outside = temp("link-outside");
        std::fs::write(outside.join("nvngx_dlss.dll"), b"old dll").unwrap();
        std::fs::remove_dir_all(r.game.join("bin")).unwrap();
        std::os::unix::fs::symlink(&outside, r.game.join("bin")).unwrap();
        assert!(swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap_err().contains("link"));
        assert_eq!(std::fs::read(outside.join("nvngx_dlss.dll")).unwrap(), b"old dll");
        std::fs::remove_dir_all(&r.root).unwrap();
        std::fs::remove_dir_all(&outside).unwrap();
    }

    #[test]
    fn a_relative_path_that_climbs_out_of_the_game_folder_is_refused() {
        let r = rig("climb");
        std::fs::write(r.root.join("victim.dll"), b"old dll").unwrap();
        let (ns, os) = (sha(b"new dll"), sha(b"old dll"));
        let mut i = input(&r, &ns, &os);
        i.rel_path = "../victim.dll";
        assert!(swap(&i).is_err());
        assert_eq!(std::fs::read(r.root.join("victim.dll")).unwrap(), b"old dll");
        std::fs::remove_dir_all(&r.root).unwrap();
    }
}
