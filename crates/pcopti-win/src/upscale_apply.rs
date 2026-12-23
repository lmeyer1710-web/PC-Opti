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
    pub file: String,
    pub time: String,
    pub backed_up_version: String,
    pub target_path: String,
    pub manifest: BackupManifest,
    #[serde(default)]
    pub restored: bool,
    /// A later swap of the same file replaced this one's place in the Restore list. The backup file is kept.
    #[serde(default)]
    pub superseded: bool,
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
    // Only the upscaler files Lathe knows by name, never any other file in the game's folder.
    if Path::new(i.rel_path).file_name().and_then(|n| n.to_str()).and_then(pcopti_core::upscalers::kind_of).is_none() {
        return Err("Lathe only replaces upscaler files, and this is not one.".into());
    }
    let target = i.install_dir.join(i.rel_path);
    // Known limit: the link check and the rename are separate steps, so a folder swapped for a junction in between
    // is not caught. That needs write access to the game's folder, which is already enough to replace the file.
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
        superseded: false,
    };
    // The manifest is written before the game's file changes, so a crash leaves a backup that can be restored.
    if let Err(e) = pcopti_core::schema::save(&dir.join(MANIFEST), &stored, "backup note", true) {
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
///
/// The backup note is a plain file in a folder the user can write to, so nothing in it is trusted for where to
/// write or for whether the game runs. The game, its folder and its exe come from the fresh scan (`games`); the
/// target must be exactly that folder plus a plain relative path, and the backup must be exactly where Lathe
/// would have put it. Only the hashes and the version text come from the note.
pub fn restore_blocker(b: &StoredBackup, games: &[pcopti_core::games::FoundGame], running_exes: &std::collections::HashSet<String>, backup_root: &Path) -> Option<String> {
    if b.restored {
        return Some("Already restored.".into());
    }
    let (game, target) = match checked_note(b, games, backup_root) {
        Ok(x) => x,
        Err(why) => return Some(why),
    };
    let running = running_exes.contains(&game.exe.to_ascii_lowercase());
    let current = match sha256_of(&target) {
        Ok(h) => h,
        Err(_) => return Some("The file is missing, so there is nothing to put back over.".into()),
    };
    match plan_undo(&b.manifest, &current, running) {
        Ok(()) => None,
        Err(UndoRefusal::ChangedSince) => Some("The game updated this file since.".into()),
        Err(UndoRefusal::GameRunning) => Some("Close the game first.".into()),
    }
}

/// Everything about a backup note that must hold before its file is read or written: the game and folder come from
/// the fresh scan, the target and the backup are exactly where Lathe would have put them, and no link is followed.
fn checked_note<'a>(b: &StoredBackup, games: &'a [pcopti_core::games::FoundGame], backup_root: &Path) -> Result<(&'a pcopti_core::games::FoundGame, PathBuf), String> {
    let Some(game) = games.iter().find(|g| g.id == b.manifest.game_id) else {
        return Err("This game is not in the scan any more, so Lathe cannot tell where its file belongs. Scan your games again.".into());
    };
    let rel = Path::new(&b.manifest.rel_path);
    if b.manifest.rel_path.is_empty() || !rel.components().all(|c| matches!(c, std::path::Component::Normal(_))) {
        return Err("This backup note is not valid, so it was ignored.".into());
    }
    if rel.file_name().and_then(|n| n.to_str()).and_then(pcopti_core::upscalers::kind_of).is_none() {
        return Err("This backup note names a file that is not an upscaler file, so it was ignored.".into());
    }
    let install = Path::new(&game.install_dir);
    let target = install.join(rel);
    if Path::new(&b.target_path) != target {
        return Err("This backup note does not match the game's folder, so it was ignored.".into());
    }
    let id_ok = !b.id.is_empty() && b.id == pcopti_core::upscalers::safe_dir_name(&b.id);
    let file_name = target.file_name().map(|n| n.to_os_string()).unwrap_or_default();
    let expected_backup = backup_root.join(pcopti_core::upscalers::safe_dir_name(&game.id)).join(&b.id).join(&file_name);
    if !id_ok || Path::new(&b.manifest.backup_file) != expected_backup {
        return Err("This backup note does not point into Lathe's backup folder, so it was ignored.".into());
    }
    if goes_through_link(install, &target) || goes_through_link(backup_root, &expected_backup) {
        return Err("The file is behind a link, so Lathe leaves it alone.".into());
    }
    if game.exe.is_empty() {
        return Err("Lathe could not tell which program starts this game, so it cannot check that the game is closed.".into());
    }
    Ok((game, target))
}

/// Whether the swap this backup records is still in the game. `None` when the note is not trusted (see `checked_note`).
pub fn swap_state(b: &StoredBackup, games: &[pcopti_core::games::FoundGame], backup_root: &Path) -> Option<pcopti_core::upscalers::SwapState> {
    if b.restored {
        return None;
    }
    let (_, target) = checked_note(b, games, backup_root).ok()?;
    Some(pcopti_core::upscalers::swap_state(&b.manifest, sha256_of(&target).ok().as_deref()))
}

/// Puts the backed-up file back, if it is still the file Lathe wrote and every check above passes.
pub fn restore(b: &StoredBackup, games: &[pcopti_core::games::FoundGame], running_exes: &std::collections::HashSet<String>, backup_root: &Path) -> Result<(), String> {
    if let Some(why) = restore_blocker(b, games, running_exes, backup_root) {
        return Err(why);
    }
    // The backup is hashed as it is copied; a changed backup file is refused there.
    copy_checked(Path::new(&b.manifest.backup_file), Path::new(&b.target_path), &b.manifest.original_sha256)?;
    let mut done = b.clone();
    done.restored = true;
    if let Some(dir) = Path::new(&b.manifest.backup_file).parent() {
        let _ = pcopti_core::schema::save(&dir.join(MANIFEST), &done, "backup note", true);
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
                if let Ok(s) = pcopti_core::schema::parse::<StoredBackup>(&text, "backup note") {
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
    let stored = swap(&SwapInput {
        game_id,
        game_name: &game.name,
        install_dir: Path::new(&game.install_dir),
        rel_path: &plan.rel_path,
        source: Path::new(&plan.source_path),
        expect_source_sha: &plan.to_sha256,
        expect_target_sha: &plan.from_sha256,
        from_version: &from,
        backup_dir: &dir,
        time: &time,
    })?;
    supersede_older(&backups_dir(), &stored);
    Ok(stored)
}

/// After a new swap of a file, the in-between backups of that same file are no longer shown in the Restore list.
/// The oldest one stays visible: it holds the game's own original file, so "restore the original" is always one click.
/// Nothing is deleted; every file stays where it is.
fn supersede_older(root: &Path, new: &StoredBackup) {
    // `list` is newest first, so the last match is the oldest.
    let same: Vec<StoredBackup> = list(root)
        .into_iter()
        .filter(|o| o.id != new.id && !o.restored && o.manifest.game_id == new.manifest.game_id && o.manifest.rel_path == new.manifest.rel_path)
        .collect();
    let Some((_oldest, middle)) = same.split_last() else { return };
    for old in middle.iter().filter(|o| !o.superseded) {
        let mut done = old.clone();
        done.superseded = true;
        if let Some(dir) = Path::new(&old.manifest.backup_file).parent() {
            let _ = pcopti_core::schema::save(&dir.join(MANIFEST), &done, "backup note", true);
        }
    }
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
        SwapInput { game_id: "Steam:Game 1", game_name: "Game 1", install_dir: &r.game, rel_path: "bin/nvngx_dlss.dll", source: &r.source, expect_source_sha: src_sha, expect_target_sha: tgt_sha, from_version: "3.7.0.0", backup_dir: &r.bdir, time: "2026-12-22T06:00:00Z" }
    }

    fn found(r: &Rig, exe: &str) -> Vec<pcopti_core::games::FoundGame> {
        vec![pcopti_core::games::FoundGame { id: "Steam:Game 1".into(), name: "Game 1".into(), store: "Steam".into(), exe: exe.into(), install_dir: r.game.to_string_lossy().into_owned(), last_played: 0, launch_uri: String::new() }]
    }
    fn none() -> std::collections::HashSet<String> {
        Default::default()
    }

    #[test]
    fn a_swap_backs_up_then_replaces_and_restore_puts_the_old_file_back() {
        let r = rig("roundtrip");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"new dll");
        assert_eq!(std::fs::read(&b.manifest.backup_file).unwrap(), b"old dll");
        assert!(b.id.starts_with("Steam_Game_1-"));
        assert_eq!(list(&r.backups).len(), 1);
        let games = found(&r, "game.exe");
        assert_eq!(restore_blocker(&b, &games, &none(), &r.backups), None);
        restore(&b, &games, &none(), &r.backups).unwrap();
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"old dll");
        assert!(list(&r.backups)[0].restored);
        assert_eq!(restore_blocker(&list(&r.backups)[0], &games, &none(), &r.backups).as_deref(), Some("Already restored."));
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
    fn restore_refuses_when_the_game_updated_the_file_or_is_running_or_unknown() {
        let r = rig("updated");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        let running: std::collections::HashSet<String> = ["game.exe".to_string()].into();
        assert_eq!(restore_blocker(&b, &found(&r, "Game.EXE"), &running, &r.backups).as_deref(), Some("Close the game first."));
        assert!(restore_blocker(&b, &found(&r, ""), &none(), &r.backups).unwrap().contains("which program"), "an unknown exe is never 'not running'");
        assert!(restore_blocker(&b, &[], &none(), &r.backups).unwrap().contains("not in the scan"));
        std::fs::write(r.game.join("bin/nvngx_dlss.dll"), b"patched by the game").unwrap();
        assert_eq!(restore_blocker(&b, &found(&r, "game.exe"), &none(), &r.backups).as_deref(), Some("The game updated this file since."));
        assert!(restore(&b, &found(&r, "game.exe"), &none(), &r.backups).is_err());
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"patched by the game");
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn an_edited_backup_note_cannot_point_the_restore_anywhere_else() {
        let r = rig("edited");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        let games = found(&r, "game.exe");
        let evil = r.root.join("evil.bin");
        std::fs::write(&evil, b"old dll").unwrap();
        let victim = r.root.join("victim.txt");
        std::fs::write(&victim, b"new dll").unwrap();
        // 1. A backup path that climbs out with "..": the form the tester used.
        let mut x = b.clone();
        x.manifest.backup_file = format!("{}/../../../evil.bin", Path::new(&b.manifest.backup_file).parent().unwrap().display());
        assert!(restore(&x, &games, &none(), &r.backups).is_err());
        // 2. A backup outside the backup folder.
        let mut x = b.clone();
        x.manifest.backup_file = evil.to_string_lossy().into_owned();
        assert!(restore(&x, &games, &none(), &r.backups).is_err());
        // 3. A target that is not the game's folder plus the relative path.
        let mut x = b.clone();
        x.target_path = victim.to_string_lossy().into_owned();
        assert!(restore(&x, &games, &none(), &r.backups).is_err());
        assert_eq!(std::fs::read(&victim).unwrap(), b"new dll");
        // 4. A relative path that climbs out, with a matching target text.
        let mut x = b.clone();
        x.manifest.rel_path = "../victim.txt".into();
        x.target_path = r.game.join("../victim.txt").to_string_lossy().into_owned();
        assert!(restore(&x, &games, &none(), &r.backups).is_err());
        assert_eq!(std::fs::read(&victim).unwrap(), b"new dll");
        // 4b. Any other file inside the game's own folder, with a matching target text.
        std::fs::write(r.game.join("bin/game.exe"), b"new dll").unwrap();
        let mut x = b.clone();
        x.manifest.rel_path = "bin/game.exe".into();
        x.target_path = r.game.join("bin/game.exe").to_string_lossy().into_owned();
        x.manifest.backup_file = Path::new(&b.manifest.backup_file).parent().unwrap().join("game.exe").to_string_lossy().into_owned();
        std::fs::copy(&b.manifest.backup_file, &x.manifest.backup_file).unwrap_or(0);
        assert!(restore(&x, &games, &none(), &r.backups).unwrap_err().contains("not an upscaler file"));
        assert_eq!(std::fs::read(r.game.join("bin/game.exe")).unwrap(), b"new dll");
        // 5. An id that is a path.
        let mut x = b.clone();
        x.id = "../x".into();
        assert!(restore(&x, &games, &none(), &r.backups).is_err());
        // The untouched note still works.
        restore(&b, &games, &none(), &r.backups).unwrap();
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn a_backup_whose_bytes_changed_is_not_restored() {
        let r = rig("badbackup");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        std::fs::write(&b.manifest.backup_file, b"tampered").unwrap();
        assert!(restore(&b, &found(&r, "game.exe"), &none(), &r.backups).is_err());
        assert_eq!(std::fs::read(r.game.join("bin/nvngx_dlss.dll")).unwrap(), b"new dll");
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
    fn a_swap_only_touches_upscaler_file_names() {
        let r = rig("names");
        std::fs::write(r.game.join("bin/game.exe"), b"old dll").unwrap();
        let (ns, os) = (sha(b"new dll"), sha(b"old dll"));
        let mut i = input(&r, &ns, &os);
        i.rel_path = "bin/game.exe";
        assert!(swap(&i).unwrap_err().contains("only replaces upscaler files"));
        assert_eq!(std::fs::read(r.game.join("bin/game.exe")).unwrap(), b"old dll");
        assert!(list(&r.backups).is_empty());
        std::fs::remove_dir_all(&r.root).unwrap();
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

    #[test]
    fn a_swap_that_steam_or_an_update_undid_is_seen_as_reverted() {
        use pcopti_core::upscalers::SwapState;
        let r = rig("reverted");
        let games = found(&r, "game.exe");
        let b = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        assert_eq!(swap_state(&b, &games, &r.backups), Some(SwapState::InPlace));
        // Steam's "verify files" puts the original back.
        std::fs::write(r.game.join("bin/nvngx_dlss.dll"), b"old dll").unwrap();
        assert_eq!(swap_state(&b, &games, &r.backups), Some(SwapState::BackToOriginal));
        // A game update writes a file Lathe has never seen.
        std::fs::write(r.game.join("bin/nvngx_dlss.dll"), b"patched by the game").unwrap();
        assert_eq!(swap_state(&b, &games, &r.backups), Some(SwapState::ReplacedByGame));
        // A restored backup, or a note that is not trusted, says nothing.
        let mut other = b.clone();
        other.manifest.rel_path = "..\\evil.dll".into();
        assert_eq!(swap_state(&other, &games, &r.backups), None);
        assert_eq!(swap_state(&b, &[], &r.backups), None, "game not in the scan");
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    #[test]
    fn applying_again_hides_only_the_in_between_backups_and_keeps_the_original_and_all_files() {
        let r = rig("supersede");
        let first = swap(&input(&r, &sha(b"new dll"), &sha(b"old dll"))).unwrap();
        let (new_sha, old_sha) = (sha(b"new dll"), sha(b"old dll"));
        let mut ids = vec![first.id.clone()];
        for t in ["2026-12-22T07:00:00Z", "2026-12-22T08:00:00Z"] {
            // Steam put the original back; Lathe swaps again.
            std::fs::write(r.game.join("bin/nvngx_dlss.dll"), b"old dll").unwrap();
            let mut again = input(&r, &new_sha, &old_sha);
            again.time = t;
            let next = swap(&again).unwrap();
            supersede_older(&r.backups, &next);
            ids.push(next.id);
        }
        let all = list(&r.backups);
        assert_eq!(all.len(), 3);
        let hidden = |id: &str| all.iter().find(|b| b.id == id).unwrap().superseded;
        assert!(!hidden(&ids[0]), "the oldest backup (the game's original) stays visible");
        assert!(hidden(&ids[1]), "the one in between is hidden");
        assert!(!hidden(&ids[2]), "the newest is visible");
        assert!(all.iter().all(|b| Path::new(&b.manifest.backup_file).is_file()), "nothing is deleted");
        std::fs::remove_dir_all(&r.root).unwrap();
    }

    const OLD_NOTE: &str = r#"{"id":"b1","gameName":"Game","file":"nvngx_dlss.dll","time":"2026-12-01 20:00:00","backedUpVersion":"3.1.0","targetPath":"C:\\Games\\G\\nvngx_dlss.dll","manifest":{"game_id":"g","rel_path":"nvngx_dlss.dll","backup_file":"C:\\b\\nvngx_dlss.dll","original_sha256":"aa","written_sha256":"bb"},"restored":false}"#;

    #[test]
    fn an_old_backup_note_without_a_stamp_is_listed_and_keeps_its_hashes() {
        let root = temp("oldnote");
        let d = root.join("g").join("b1");
        std::fs::create_dir_all(&d).unwrap();
        std::fs::write(d.join(MANIFEST), OLD_NOTE).unwrap();
        let l = list(&root);
        assert_eq!(l.len(), 1);
        assert_eq!(l[0].manifest.original_sha256, "aa");
        assert!(!l[0].restored);
    }

    #[test]
    fn a_backup_note_from_a_newer_lathe_is_not_listed_and_never_rewritten() {
        let root = temp("newernote");
        let d = root.join("g").join("b1");
        std::fs::create_dir_all(&d).unwrap();
        let newer = OLD_NOTE.replacen('{', "{\"schemaVersion\":99,", 1);
        std::fs::write(d.join(MANIFEST), &newer).unwrap();
        assert!(list(&root).is_empty());
        let stored: StoredBackup = serde_json::from_str(OLD_NOTE).unwrap();
        assert!(pcopti_core::schema::save(&d.join(MANIFEST), &stored, "backup note", true).is_err());
        assert_eq!(std::fs::read_to_string(d.join(MANIFEST)).unwrap(), newer);
    }
}
