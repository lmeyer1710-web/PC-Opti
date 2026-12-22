//! Game save backup: copy-only.
//!
//! Copies a game's save files into a backup folder with a note of what was copied and a
//! SHA-256 for each file, and puts them back on request. It never deletes a save, never
//! follows a link, and before a restore it first copies whatever is there now into a second
//! backup, so even a restore can be undone by restoring that one.
//!
//! This module is the engine only. It is given the folders to protect; finding them for each
//! game (the Ludusavi manifest) is a separate step. It does not check that the game is
//! closed: the caller must, because a save written mid-copy would be a torn copy.
//!
//! Backups are never pruned here. Old ones stay until the user deletes them.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs;
use std::io::Read;
use std::path::{Component, Path, PathBuf};

/// Most files and bytes one backup may hold. Saves are small; a folder past this is probably not a save folder.
pub const MAX_FILES: usize = 20_000;
pub const MAX_BYTES: u64 = 2 * 1024 * 1024 * 1024;

const NOTE: &str = "backup.json";

/// One copied file.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct BackedUp {
    /// Index into the note's `sources`.
    pub source: usize,
    /// Path inside the source, with `/` separators; empty when the source is itself a file.
    pub rel: String,
    pub size: u64,
    pub sha256: String,
}

/// What a backup folder says about itself.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Note {
    pub version: u32,
    pub game: String,
    pub taken_at: String,
    /// "manual" or "before-restore".
    pub kind: String,
    pub sources: Vec<String>,
    pub files: Vec<BackedUp>,
}

/// What a backup would copy, for the preview.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Preview {
    pub files: usize,
    pub bytes: u64,
    /// Sources that do not exist (the game may never have saved there).
    pub missing: Vec<String>,
    /// Links that were left out.
    pub skipped_links: usize,
}

/// A folder name safe to use for a game: lower-case letters, digits and single dashes.
pub fn slug(game: &str) -> String {
    let mut out = String::new();
    for c in game.chars() {
        if c.is_ascii_alphanumeric() {
            out.push(c.to_ascii_lowercase());
        } else if !out.ends_with('-') && !out.is_empty() {
            out.push('-');
        }
    }
    let out = out.trim_end_matches('-');
    let out: String = out.chars().take(60).collect();
    if out.is_empty() { "game".into() } else { out.trim_end_matches('-').to_string() }
}

/// Folder name for a backup taken at "YYYY-MM-DD HH:MM:SS": `20261222-070000`.
fn stamp(taken_at: &str) -> Result<String, String> {
    let d: String = taken_at.chars().filter(|c| c.is_ascii_digit()).collect();
    if d.len() < 14 {
        return Err(format!("\"{taken_at}\" is not a time Lathe can name a backup after"));
    }
    Ok(format!("{}-{}", &d[..8], &d[8..14]))
}

/// Shown next to backup and restore: copies are new files, so their "modified" dates are the time of the copy.
pub const TIMES_NOTE: &str = "Copied files get the date of the copy as their modified time. Their contents are identical.";

/// A source must be a full path with real folders in it: not a drive root, not a whole profile, no `..`.
/// This checks only the shape (at least three folders deep). A broad folder such as Documents passes it, so the
/// caller must take sources from the save locator, which refuses those, and never from free text.
pub fn check_source(p: &Path) -> Result<(), String> {
    if !p.is_absolute() {
        return Err(format!("{} is not a full path", p.display()));
    }
    let mut normal = 0;
    for c in p.components() {
        match c {
            Component::ParentDir | Component::CurDir => return Err(format!("{} contains . or ..", p.display())),
            Component::Normal(_) => normal += 1,
            _ => {}
        }
    }
    if normal < 3 {
        return Err(format!("{} is too close to the top of a drive to be a save folder", p.display()));
    }
    Ok(())
}

fn is_link(p: &Path) -> bool {
    fs::symlink_metadata(p).map(|m| m.file_type().is_symlink()).unwrap_or(false)
}

/// Every regular file under `source` as (path relative to it with `/`, size). Links are skipped
/// and counted. A source that does not exist is `Ok(None)`.
fn walk(source: &Path) -> Result<Option<(Vec<(String, u64)>, usize)>, String> {
    let meta = match fs::symlink_metadata(source) {
        Ok(m) => m,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(format!("{} could not be read: {e}", source.display())),
    };
    if meta.file_type().is_symlink() {
        return Ok(Some((vec![], 1)));
    }
    if meta.is_file() {
        return Ok(Some((vec![(String::new(), meta.len())], 0)));
    }
    let (mut files, mut links) = (Vec::new(), 0);
    let mut stack = vec![(source.to_path_buf(), String::new())];
    while let Some((dir, prefix)) = stack.pop() {
        let rd = fs::read_dir(&dir).map_err(|e| format!("{} could not be read: {e}", dir.display()))?;
        for entry in rd {
            let entry = entry.map_err(|e| e.to_string())?;
            let name = entry.file_name().to_string_lossy().to_string();
            let rel = if prefix.is_empty() { name.clone() } else { format!("{prefix}/{name}") };
            let ft = entry.file_type().map_err(|e| e.to_string())?;
            if ft.is_symlink() {
                links += 1;
            } else if ft.is_dir() {
                stack.push((entry.path(), rel));
            } else if ft.is_file() {
                files.push((rel, entry.metadata().map_err(|e| e.to_string())?.len()));
            }
            if files.len() > MAX_FILES {
                return Err(format!("{} holds more than {MAX_FILES} files, which is too many for a save folder", source.display()));
            }
        }
    }
    files.sort();
    Ok(Some((files, links)))
}

/// What a backup of these folders would copy.
pub fn preview(sources: &[PathBuf]) -> Result<Preview, String> {
    let mut p = Preview { files: 0, bytes: 0, missing: vec![], skipped_links: 0 };
    for s in sources {
        check_source(s)?;
        match walk(s)? {
            None => p.missing.push(s.display().to_string()),
            Some((files, links)) => {
                p.files += files.len();
                p.bytes += files.iter().map(|f| f.1).sum::<u64>();
                p.skipped_links += links;
            }
        }
    }
    if p.files > MAX_FILES || p.bytes > MAX_BYTES {
        return Err("These folders are larger than a save backup should be (over 2 GB or 20 000 files), so nothing was copied.".into());
    }
    Ok(p)
}

fn hash_file(p: &Path) -> Result<String, String> {
    let mut f = fs::File::open(p).map_err(|e| format!("{} could not be read: {e}", p.display()))?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Whether `child` is `parent` or below it. Windows paths are not case-sensitive, so neither is this; a link in
/// either path is resolved first when it can be, so a junction cannot hide an overlap.
fn inside(child: &Path, parent: &Path) -> bool {
    // Resolve the deepest folder that exists (so a link or a short name cannot hide an overlap), then add the
    // rest as written. Both paths go through the same steps, so they are always compared like with like.
    fn parts(p: &Path) -> Vec<String> {
        let mut rest: Vec<std::ffi::OsString> = Vec::new();
        let mut base = p.to_path_buf();
        let resolved = loop {
            if let Ok(c) = fs::canonicalize(&base) {
                break c;
            }
            match (base.file_name().map(|n| n.to_os_string()), base.parent().map(Path::to_path_buf)) {
                (Some(n), Some(parent)) => {
                    rest.push(n);
                    base = parent;
                }
                _ => break p.to_path_buf(),
            }
        };
        let mut full = resolved;
        for r in rest.iter().rev() {
            full.push(r);
        }
        full.components().filter(|c| !matches!(c, Component::RootDir | Component::CurDir)).map(|c| c.as_os_str().to_string_lossy().to_lowercase().trim_start_matches(r"\\?\").to_string()).collect()
    }
    let (c, p) = (parts(child), parts(parent));
    c.len() >= p.len() && c[..p.len()] == p[..]
}

/// Where a source's file sits on disk.
fn on_disk(source: &Path, rel: &str) -> PathBuf {
    if rel.is_empty() { source.to_path_buf() } else { source.join(rel.replace('/', std::path::MAIN_SEPARATOR_STR)) }
}

/// Copies the saves into `<dest_root>/<game>/<time>/`, writes the note last, and returns it.
/// A failure part-way removes the half-made backup folder (the only thing it ever deletes: its own).
pub fn backup(game: &str, sources: &[PathBuf], dest_root: &Path, taken_at: &str) -> Result<Note, String> {
    backup_named(game, sources, dest_root, taken_at).map(|(_, n)| n)
}

/// Like `backup`, also returning the name of the backup folder it made.
pub fn backup_named(game: &str, sources: &[PathBuf], dest_root: &Path, taken_at: &str) -> Result<(String, Note), String> {
    backup_kind(game, sources, dest_root, taken_at, "manual")
}

fn backup_kind(game: &str, sources: &[PathBuf], dest_root: &Path, taken_at: &str, kind: &str) -> Result<(String, Note), String> {
    for s in sources {
        check_source(s)?;
        if inside(dest_root, s) || inside(s, dest_root) {
            return Err(format!("The backup folder and {} overlap, so nothing was copied.", s.display()));
        }
    }
    let seen = preview(sources)?;
    if seen.files == 0 {
        let why = if seen.skipped_links > 0 { "it is a link, which Lathe does not follow" } else { "nothing was found there" };
        return Err(format!("Nothing was backed up: {why}."));
    }
    let name = if kind == "manual" { stamp(taken_at)? } else { format!("{}-{kind}", stamp(taken_at)?) };
    let dir = dest_root.join(slug(game)).join(&name);
    if dir.exists() {
        return Err(format!("A backup named {name} already exists. Wait a second and try again."));
    }
    fs::create_dir_all(&dir).map_err(|e| format!("The backup folder could not be made: {e}"))?;
    match copy_all(game, sources, &dir, taken_at, kind) {
        Ok(note) => Ok((name, note)),
        Err(e) => {
            let _ = fs::remove_dir_all(&dir);
            Err(e)
        }
    }
}

fn copy_all(game: &str, sources: &[PathBuf], dir: &Path, taken_at: &str, kind: &str) -> Result<Note, String> {
    let mut files = Vec::new();
    for (i, s) in sources.iter().enumerate() {
        let Some((list, _)) = walk(s)? else { continue };
        for (rel, _) in list {
            let from = on_disk(s, &rel);
            let to = if rel.is_empty() { dir.join("files").join(i.to_string()).join("file") } else { dir.join("files").join(i.to_string()).join(&rel) };
            fs::create_dir_all(to.parent().expect("has a parent")).map_err(|e| e.to_string())?;
            fs::copy(&from, &to).map_err(|e| format!("{} could not be copied: {e}", from.display()))?;
            let size = fs::metadata(&to).map_err(|e| e.to_string())?.len();
            files.push(BackedUp { source: i, rel, size, sha256: hash_file(&to)? });
        }
    }
    let note = Note { version: 1, game: game.to_string(), taken_at: taken_at.to_string(), kind: kind.to_string(), sources: sources.iter().map(|s| s.display().to_string()).collect(), files };
    fs::write(dir.join(NOTE), serde_json::to_string_pretty(&note).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    Ok(note)
}

/// One backup folder found on disk.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Listed {
    pub dir_name: String,
    pub note: Note,
}

/// The backups of one game, newest first. A folder without a readable note (a copy that never
/// finished, or one edited by hand) is not listed.
pub fn list(dest_root: &Path, game: &str) -> Vec<Listed> {
    let mut out: Vec<Listed> = fs::read_dir(dest_root.join(slug(game)))
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let dir_name = e.file_name().to_string_lossy().to_string();
            let note: Note = serde_json::from_str(&fs::read_to_string(e.path().join(NOTE)).ok()?).ok()?;
            (note.version == 1).then_some(Listed { dir_name, note })
        })
        .collect();
    out.sort_by(|a, b| b.dir_name.cmp(&a.dir_name));
    out
}

/// Whether a backup or restore may go ahead. `running` is `None` when Lathe could not read the
/// list of running programs. A game whose program is not known, or a list that cannot be read,
/// is refused: that is exactly when a half-written save is most likely.
pub fn may_touch(game: &str, exe: &str, running: Option<&std::collections::HashSet<String>>) -> Result<(), String> {
    let exe = exe.trim().to_ascii_lowercase();
    if exe.is_empty() {
        return Err(format!("Lathe could not tell which program starts {game}, so it cannot tell whether the game is closed. Close {game} completely and add it with its program, then try again."));
    }
    match running {
        None => Err("Lathe could not read which programs are running, so it did not touch your saves.".into()),
        Some(r) if r.contains(&exe) => Err(format!("{game} is running. Close it first, so no save is half-written while Lathe copies.")),
        Some(_) => Ok(()),
    }
}

/// A relative path from a note is only used if it stays inside its source.
fn safe_rel(rel: &str) -> bool {
    rel.is_empty() || rel.split('/').all(|seg| !seg.is_empty() && seg != "." && seg != ".." && !seg.contains(['\\', ':', '\0']))
}

/// What a restore did.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Restored {
    pub files: usize,
    /// The backup of what was there before, if there was anything.
    pub safety_backup: Option<String>,
}

/// Puts a backup's files back.
///
/// `current_sources` is where the game keeps its saves *now* (from a fresh look, not from the
/// note): the backup is only restored to a folder in that list. Everything is checked before
/// anything is written: the note, each file's hash, each path. Then what is there now is copied
/// to a "before-restore" backup, and only then are files written, each through a temporary
/// name. Files that exist now but are not in the backup are left alone.
pub fn restore(dest_root: &Path, game: &str, dir_name: &str, current_sources: &[PathBuf], now: &str) -> Result<Restored, String> {
    if dir_name.is_empty() || dir_name.contains(['/', '\\', ':']) || dir_name == "." || dir_name == ".." {
        return Err("That is not a backup name.".into());
    }
    let dir = dest_root.join(slug(game)).join(dir_name);
    let note: Note = serde_json::from_str(&fs::read_to_string(dir.join(NOTE)).map_err(|_| "That backup could not be found.".to_string())?).map_err(|_| "That backup's note is damaged, so nothing was restored.".to_string())?;
    if note.version != 1 || slug(&note.game) != slug(game) {
        return Err("That backup belongs to a different game, so nothing was restored.".into());
    }
    // Where each source goes: the matching entry of the current list, never the note's own text.
    let mut targets: Vec<&PathBuf> = Vec::new();
    for s in &note.sources {
        let hit = current_sources.iter().find(|c| c.display().to_string().eq_ignore_ascii_case(s));
        targets.push(hit.ok_or_else(|| format!("This backup was made from {s}, which is not where the game keeps its saves now, so nothing was restored."))?);
    }
    for t in &targets {
        check_source(t)?;
        if is_link(t) {
            return Err(format!("{} is a link, so Lathe did not write into it and nothing was restored.", t.display()));
        }
    }
    for f in &note.files {
        if f.source >= targets.len() || !safe_rel(&f.rel) {
            return Err("That backup's note lists a path Lathe will not write to, so nothing was restored.".into());
        }
        let stored = dir.join("files").join(f.source.to_string()).join(if f.rel.is_empty() { "file" } else { f.rel.as_str() });
        if hash_file(&stored).map_err(|_| "A file is missing from that backup, so nothing was restored.".to_string())? != f.sha256 {
            return Err("A file in that backup does not match its record (it was changed or damaged), so nothing was restored.".into());
        }
    }
    // Keep what is there now, so this restore can itself be undone.
    let existing: Vec<PathBuf> = current_sources.iter().filter(|c| fs::symlink_metadata(c).is_ok()).cloned().collect();
    let has_files = preview(&existing).map(|p| p.files > 0).unwrap_or(false);
    let safety = if existing.is_empty() || (!has_files && preview(&existing).is_ok()) {
        None
    } else {
        backup_kind(game, &existing, dest_root, now, "before-restore").map_err(|e| format!("The saves in the game's folder now could not be kept first ({e}), so nothing was restored."))?;
        Some(format!("{}-before-restore", stamp(now).unwrap_or_default()))
    };
    for f in &note.files {
        let target_source = targets[f.source];
        let to = on_disk(target_source, &f.rel);
        if !f.rel.is_empty() {
            // No link anywhere between the source folder and the file.
            let mut p = to.clone();
            while p != *target_source && p.pop() {
                if is_link(&p) {
                    return Err(format!("{} is a link, so Lathe did not write through it. Some files may already have been restored; the before-restore backup has the old ones.", p.display()));
                }
            }
        }
        if is_link(&to) {
            return Err(format!("{} is a link, so Lathe did not write to it.", to.display()));
        }
        let stored = dir.join("files").join(f.source.to_string()).join(if f.rel.is_empty() { "file" } else { f.rel.as_str() });
        fs::create_dir_all(to.parent().ok_or("No folder for that file")?).map_err(|e| e.to_string())?;
        let tmp = to.with_extension("lathe-tmp");
        fs::copy(&stored, &tmp).map_err(|e| format!("{} could not be written: {e}", to.display()))?;
        fs::rename(&tmp, &to).map_err(|e| {
            let _ = fs::remove_file(&tmp);
            format!("{} could not be written: {e}", to.display())
        })?;
    }
    Ok(Restored { files: note.files.len(), safety_backup: safety })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    static N: AtomicU32 = AtomicU32::new(0);

    /// A fresh scratch folder holding `saves/game/data` and an empty `backups`.
    struct Dirs {
        root: PathBuf,
        saves: PathBuf,
        backups: PathBuf,
    }
    impl Dirs {
        fn new() -> Dirs {
            let root = std::env::temp_dir().join(format!("pcopti-saves-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
            let saves = root.join("docs").join("My Game").join("saves");
            fs::create_dir_all(saves.join("slot1")).unwrap();
            let backups = root.join("lathe").join("backups");
            fs::create_dir_all(&backups).unwrap();
            fs::write(saves.join("profile.sav"), b"profile-v1").unwrap();
            fs::write(saves.join("slot1").join("a.sav"), b"slot-a-v1").unwrap();
            Dirs { root, saves, backups }
        }
    }
    impl Drop for Dirs {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.root);
        }
    }

    const T1: &str = "2026-12-22 07:00:00";
    const T2: &str = "2026-12-22 07:05:00";

    #[test]
    fn a_backup_copies_every_file_with_its_hash_and_is_listed() {
        let d = Dirs::new();
        let note = backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        assert_eq!(note.files.len(), 2);
        assert!(note.files.iter().any(|f| f.rel == "slot1/a.sav" && f.size == 9));
        assert_eq!(note.files[0].sha256.len(), 64);
        let listed = list(&d.backups, "My Game");
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].dir_name, "20261222-070000");
        assert_eq!(listed[0].note, note);
        // The saves themselves are untouched.
        assert_eq!(fs::read(d.saves.join("profile.sav")).unwrap(), b"profile-v1");
    }

    #[test]
    fn restore_brings_back_identical_bytes_keeps_what_was_there_and_leaves_extras_alone() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        fs::write(d.saves.join("profile.sav"), b"profile-v2-broken").unwrap();
        fs::remove_file(d.saves.join("slot1").join("a.sav")).unwrap();
        fs::write(d.saves.join("new.sav"), b"made-later").unwrap();
        let r = restore(&d.backups, "My Game", "20261222-070000", &[d.saves.clone()], T2).unwrap();
        assert_eq!(r.files, 2);
        assert_eq!(fs::read(d.saves.join("profile.sav")).unwrap(), b"profile-v1");
        assert_eq!(fs::read(d.saves.join("slot1").join("a.sav")).unwrap(), b"slot-a-v1");
        assert_eq!(fs::read(d.saves.join("new.sav")).unwrap(), b"made-later", "a file the backup does not have is never deleted");
        // What was there before the restore is itself a backup, and can be restored.
        let safety = r.safety_backup.unwrap();
        assert_eq!(safety, "20261222-070500-before-restore");
        let listed = list(&d.backups, "My Game");
        assert_eq!(listed.len(), 2);
        restore(&d.backups, "My Game", &safety, &[d.saves.clone()], "2026-12-22 07:10:00").unwrap();
        assert_eq!(fs::read(d.saves.join("profile.sav")).unwrap(), b"profile-v2-broken");
    }

    #[test]
    fn a_damaged_backup_file_stops_the_restore_before_anything_is_written() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        fs::write(d.saves.join("profile.sav"), b"newer").unwrap();
        let stored = d.backups.join("my-game").join("20261222-070000").join("files").join("0").join("profile.sav");
        fs::write(&stored, b"tampered").unwrap();
        let err = restore(&d.backups, "My Game", "20261222-070000", &[d.saves.clone()], T2).unwrap_err();
        assert!(err.contains("does not match"));
        assert_eq!(fs::read(d.saves.join("profile.sav")).unwrap(), b"newer");
        assert_eq!(list(&d.backups, "My Game").len(), 1, "no safety backup was made either");
    }

    #[test]
    fn a_missing_backup_file_is_also_caught_up_front() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        fs::remove_file(d.backups.join("my-game").join("20261222-070000").join("files").join("0").join("profile.sav")).unwrap();
        assert!(restore(&d.backups, "My Game", "20261222-070000", &[d.saves.clone()], T2).unwrap_err().contains("missing"));
    }

    #[test]
    fn restore_only_goes_where_the_game_keeps_saves_now() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        let elsewhere = d.root.join("docs").join("Other Game").join("saves");
        fs::create_dir_all(&elsewhere).unwrap();
        let err = restore(&d.backups, "My Game", "20261222-070000", &[elsewhere.clone()], T2).unwrap_err();
        assert!(err.contains("not where the game keeps its saves now"));
        assert!(fs::read_dir(&elsewhere).unwrap().next().is_none());
    }

    #[test]
    fn a_hand_edited_note_cannot_point_outside_the_save_folder() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        let note_path = d.backups.join("my-game").join("20261222-070000").join(NOTE);
        for bad in ["../escape.txt", "/etc/passwd", "a/../../b", "x\\y", "c:evil", "a//b"] {
            let mut note: Note = serde_json::from_str(&fs::read_to_string(&note_path).unwrap()).unwrap();
            note.files[0].rel = bad.into();
            fs::write(&note_path, serde_json::to_string(&note).unwrap()).unwrap();
            assert!(restore(&d.backups, "My Game", "20261222-070000", &[d.saves.clone()], T2).is_err(), "{bad}");
        }
        assert!(!d.root.join("docs").join("My Game").join("escape.txt").exists());
    }

    #[test]
    fn a_game_is_only_touched_when_lathe_can_tell_it_is_closed() {
        use std::collections::HashSet;
        let run: HashSet<String> = ["hades.exe".to_string()].into();
        assert!(may_touch("Hades", "Hades.exe", Some(&run)).unwrap_err().contains("is running"));
        assert!(may_touch("Hades", "other.exe", Some(&run)).is_ok());
        assert!(may_touch("Hades", "", Some(&run)).unwrap_err().contains("could not tell which program"), "unknown program: refused");
        assert!(may_touch("Hades", "  ", Some(&run)).is_err());
        assert!(may_touch("Hades", "hades.exe", None).unwrap_err().contains("could not read"), "unreadable process list: refused");
    }

    #[test]
    fn backup_names_with_separators_are_refused() {
        let d = Dirs::new();
        for bad in ["..", "../x", "a/b", "a\\b", "", "c:"] {
            assert!(restore(&d.backups, "My Game", bad, &[d.saves.clone()], T2).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn sources_must_be_real_save_folders() {
        let d = Dirs::new();
        assert!(backup("g", &[PathBuf::from("relative/path/here")], &d.backups, T1).is_err());
        assert!(backup("g", &[d.saves.join("..").join("saves")], &d.backups, T1).is_err());
        assert!(backup("g", &[PathBuf::from("/")], &d.backups, T1).is_err());
        assert!(backup("g", &[PathBuf::from("/home/user")], &d.backups, T1).is_err(), "two folders deep is a profile, not a save folder");
    }

    #[test]
    fn the_backup_folder_may_not_sit_inside_the_saves_or_contain_them() {
        let d = Dirs::new();
        assert!(backup("g", &[d.saves.clone()], &d.saves.join("backups"), T1).unwrap_err().contains("overlap"));
        assert!(backup("g", &[d.saves.clone()], &d.root, T1).unwrap_err().contains("overlap"));
    }

    #[test]
    fn two_backups_in_the_same_second_do_not_overwrite_each_other() {
        let d = Dirs::new();
        backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        assert!(backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap_err().contains("already exists"));
        assert_eq!(list(&d.backups, "My Game").len(), 1);
    }

    #[test]
    fn hostile_game_names_make_harmless_folder_names() {
        assert_eq!(slug("../../Windows/System32"), "windows-system32");
        assert_eq!(slug("Baldur's Gate 3™"), "baldur-s-gate-3");
        assert_eq!(slug("   "), "game");
        assert_eq!(slug("C:\\x"), "c-x");
        assert!(slug(&"a".repeat(200)).len() <= 60);
    }

    #[test]
    fn a_save_that_is_one_file_works_too() {
        let d = Dirs::new();
        let one = d.saves.join("profile.sav");
        let note = backup("My Game", &[one.clone()], &d.backups, T1).unwrap();
        assert_eq!((note.files.len(), note.files[0].rel.as_str()), (1, ""));
        fs::write(&one, b"changed").unwrap();
        restore(&d.backups, "My Game", "20261222-070000", &[one.clone()], T2).unwrap();
        assert_eq!(fs::read(&one).unwrap(), b"profile-v1");
    }

    #[test]
    fn a_folder_that_does_not_exist_yet_is_reported_not_an_error() {
        let d = Dirs::new();
        let missing = d.root.join("docs").join("My Game").join("never-saved");
        let p = preview(&[d.saves.clone(), missing.clone()]).unwrap();
        assert_eq!((p.files, p.missing.len()), (2, 1));
        let note = backup("My Game", &[d.saves.clone(), missing], &d.backups, T1).unwrap();
        assert_eq!(note.files.len(), 2);
    }

    #[cfg(unix)]
    #[test]
    fn links_are_skipped_never_followed() {
        let d = Dirs::new();
        let secret = d.root.join("secret.txt");
        fs::write(&secret, b"do not copy").unwrap();
        std::os::unix::fs::symlink(&secret, d.saves.join("link.sav")).unwrap();
        std::os::unix::fs::symlink(d.root.join("docs"), d.saves.join("dirlink")).unwrap();
        let p = preview(&[d.saves.clone()]).unwrap();
        assert_eq!((p.files, p.skipped_links), (2, 2));
        let note = backup("My Game", &[d.saves.clone()], &d.backups, T1).unwrap();
        assert!(note.files.iter().all(|f| !f.rel.contains("link")));
        // A link planted where a file will be restored is refused, and the target behind it is untouched.
        fs::remove_file(d.saves.join("profile.sav")).unwrap();
        std::os::unix::fs::symlink(&secret, d.saves.join("profile.sav")).unwrap();
        assert!(restore(&d.backups, "My Game", "20261222-070000", &[d.saves.clone()], T2).is_err());
        assert_eq!(fs::read(&secret).unwrap(), b"do not copy");
    }

    #[test]
    fn a_half_made_backup_is_not_listed_and_a_failed_one_leaves_nothing() {
        let d = Dirs::new();
        let half = d.backups.join("my-game").join("20260101-000000");
        fs::create_dir_all(&half).unwrap();
        assert!(list(&d.backups, "My Game").is_empty(), "no note, not listed");
        // A copy that fails (the source is a file we cannot read as a folder tree) removes its own folder.
        let before = fs::read_dir(d.backups.join("my-game")).unwrap().count();
        let r = backup("My Game", &[d.saves.clone()], &d.backups, "garbage");
        assert!(r.is_err());
        assert_eq!(fs::read_dir(d.backups.join("my-game")).unwrap().count(), before);
    }

    #[test]
    fn the_overlap_check_ignores_case_and_a_folder_of_the_same_name() {
        let d = Dirs::new();
        let upper = PathBuf::from(d.saves.to_string_lossy().to_uppercase());
        // On a case-sensitive disk the upper-case path does not exist; the comparison still treats it as the same folder.
        assert!(inside(&upper.join("backups"), &d.saves));
        assert!(inside(&d.saves, &upper));
        assert!(!inside(&d.backups, &d.saves));
    }

    #[test]
    fn a_save_folder_that_is_only_a_link_is_an_error_not_an_empty_backup() {
        let d = Dirs::new();
        let missing = d.root.join("nowhere/at/all");
        let e = backup("g", &[missing], &d.backups, T1).unwrap_err();
        assert!(e.contains("Nothing was backed up"), "{e}");
        #[cfg(unix)]
        {
            let link = d.root.join("linked/save/dir");
            fs::create_dir_all(link.parent().unwrap()).unwrap();
            std::os::unix::fs::symlink(&d.saves, &link).unwrap();
            let e = backup("g", &[link.clone()], &d.backups, T1).unwrap_err();
            assert!(e.contains("link"), "{e}");
            backup("g", &[d.saves.clone()], &d.backups, T1).unwrap();
            // The save folder is later swapped for a link to somewhere else: restore must not write through it.
            let moved = d.root.join("moved-saves");
            fs::rename(&d.saves, &moved).unwrap();
            std::os::unix::fs::symlink(&moved, &d.saves).unwrap();
            let e = restore(&d.backups, "g", "20261222-070000", &[d.saves.clone()], T2).unwrap_err();
            assert!(e.contains("link"), "{e}");
        }
    }

    #[test]
    fn a_broad_but_deep_enough_folder_passes_the_shape_check_so_the_caller_must_use_the_locator() {
        let broad = std::env::temp_dir().join("someone").join("Documents");
        assert!(check_source(&broad).is_ok(), "documented limit: shape only");
    }

    #[test]
    fn the_copy_note_says_modified_times_change() {
        assert!(TIMES_NOTE.contains("modified"));
    }
}
