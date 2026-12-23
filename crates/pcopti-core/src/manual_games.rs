//! Games the person adds by hand because no launcher lists them. Each entry is one program (.exe) on a
//! local drive, stored in Lathe's own data folder and removable. They join the scanned list as store
//! "Manual" and start the same way any other game does: the exe from its own folder.

use crate::games::FoundGame;
use serde::{Deserialize, Serialize};

const MAX_GAMES: usize = 200;
const MAX_NAME: usize = 80;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ManualGame {
    pub id: String,
    pub name: String,
    /// The program's file name, such as `Game.exe`.
    pub exe: String,
    /// The folder it is in, absolute, on a local drive.
    pub dir: String,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ManualStore {
    #[serde(default)]
    pub games: Vec<ManualGame>,
}

fn fnv(s: &str) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for b in s.bytes() {
        h ^= b as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

/// Splits `X:\folder\Game.exe` into folder and file. Only a local drive path to an .exe is accepted:
/// no network share, device path, relative path or `..`.
pub fn split_exe_path(path: &str) -> Result<(String, String), String> {
    let p = path.trim().replace('/', "\\");
    let b = p.as_bytes();
    let drive = b.len() > 3 && b[0].is_ascii_alphabetic() && b[1] == b':' && b[2] == b'\\';
    if !drive || p.starts_with("\\\\") || p[2..].contains(':') {
        return Err("Choose a program on one of this PC's drives, such as C:\\Games\\Game\\Game.exe.".into());
    }
    if p.chars().any(|c| c.is_control()) || p[3..].split('\\').any(|s| s.is_empty() || s == "." || s == "..") {
        return Err("That path is not a plain file path.".into());
    }
    let (dir, file) = p.rsplit_once('\\').ok_or("That path has no file name.")?;
    if !file.to_ascii_lowercase().ends_with(".exe") || file.len() <= 4 {
        return Err("Choose the game's program, a file ending in .exe.".into());
    }
    refuse_system_places(dir, file)?;
    Ok((dir.to_string(), file.to_string()))
}

const WINDOWS_MESSAGE: &str = "Choose the game's own folder, not a Windows folder.";

/// Names Windows reserves for devices: a file or folder called one of these is never a game.
fn is_device_name(part: &str) -> bool {
    let stem = part.split('.').next().unwrap_or("").to_ascii_lowercase();
    matches!(stem.as_str(), "con" | "prn" | "aux" | "nul") || ["com", "lpt"].iter().any(|p| stem.strip_prefix(p).is_some_and(|n| n.len() == 1 && matches!(n.as_bytes()[0], b'1'..=b'9')))
}

/// A game's folder is never the top of a drive, Windows itself, or a folder that holds other people's programs or
/// profiles (only the folder itself: a game inside `Program Files` is fine). Checked on any drive letter.
fn refuse_system_places(dir: &str, file: &str) -> Result<(), String> {
    let parts: Vec<String> = dir[3.min(dir.len())..].split('\\').filter(|x| !x.is_empty()).map(|x| x.to_ascii_lowercase()).collect();
    if parts.is_empty() {
        return Err("Choose the game's own folder, not the top of a drive.".into());
    }
    if dir[3..].split('\\').chain(std::iter::once(file)).any(is_device_name) {
        return Err("That name is reserved by Windows, so it cannot be a game's program or folder.".into());
    }
    let top = parts[0].as_str();
    if matches!(top, "windows" | "$recycle.bin" | "system volume information") {
        return Err(WINDOWS_MESSAGE.into());
    }
    let itself = parts.len() == 1;
    if itself && matches!(top, "program files" | "program files (x86)" | "programdata" | "users") {
        return Err(WINDOWS_MESSAGE.into());
    }
    if top == "users" && parts.len() == 2 {
        return Err("Choose the game's own folder, not a user's profile folder.".into());
    }
    Ok(())
}

fn clean_name(name: &str, exe: &str) -> String {
    let n: String = name.chars().filter(|c| !c.is_control()).collect::<String>().trim().chars().take(MAX_NAME).collect();
    if n.is_empty() {
        exe[..exe.len() - 4].to_string()
    } else {
        n
    }
}

impl ManualStore {
    /// A missing file is an empty list; a damaged one is an error, never silently emptied.
    pub fn load(path: &std::path::Path) -> Result<Self, String> {
        match std::fs::read_to_string(path) {
            Ok(t) => serde_json::from_str(&t).map_err(|e| format!("The list of games you added could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Self::default()),
            Err(e) => Err(format!("The list of games you added could not be read ({e}); it was left as it is")),
        }
    }

    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string_pretty(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
    }

    /// Adds a program. The same program twice (any letter case) is refused.
    pub fn add(&mut self, exe_path: &str, name: &str) -> Result<ManualGame, String> {
        let (dir, exe) = split_exe_path(exe_path)?;
        let id = format!("manual:{:016x}", fnv(&format!("{dir}\\{exe}").to_lowercase()));
        if self.games.iter().any(|g| g.id == id) {
            return Err("That game is already in your list.".into());
        }
        if self.games.len() >= MAX_GAMES {
            return Err("The list of games you added is full. Remove one first.".into());
        }
        let g = ManualGame { id, name: clean_name(name, &exe), exe, dir };
        self.games.push(g.clone());
        Ok(g)
    }

    /// Removes an entry from Lathe's list only. The game's files are never touched.
    pub fn remove(&mut self, id: &str) -> bool {
        let n = self.games.len();
        self.games.retain(|g| g.id != id);
        self.games.len() != n
    }
}

impl ManualGame {
    pub fn to_found(&self) -> FoundGame {
        FoundGame { id: self.id.clone(), name: self.name.clone(), store: "Manual".into(), exe: self.exe.clone(), install_dir: self.dir.clone(), last_played: 0, launch_uri: String::new() }
    }
}

/// The folder a game lives in, checked the same way as a program path. Used before looking inside it for .exe files.
pub fn check_folder(folder: &str) -> Result<String, String> {
    let f = folder.trim().trim_end_matches(['\\', '/']);
    split_exe_path(&format!("{f}\\x.exe")).map(|(d, _)| d)
}

/// The scanned games plus the hand-added ones whose program still exists (`exists` is told its full path).
/// A hand-added game that a launcher already lists (same folder and program) is not listed twice.
pub fn merge(mut scanned: Vec<FoundGame>, store: &ManualStore, exists: &dyn Fn(&str) -> bool) -> Vec<FoundGame> {
    for m in &store.games {
        let full = format!("{}\\{}", m.dir, m.exe);
        let dup = scanned.iter().any(|g| g.install_dir.eq_ignore_ascii_case(&m.dir) && g.exe.eq_ignore_ascii_case(&m.exe));
        if !dup && exists(&full) {
            scanned.push(m.to_found());
        }
    }
    scanned
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_local_drive_exe_path_is_accepted() {
        assert_eq!(split_exe_path(r"D:\Games\Cool Game\cool.exe").unwrap(), (r"D:\Games\Cool Game".to_string(), "cool.exe".to_string()));
        assert_eq!(split_exe_path("D:/Games/Cool.EXE").unwrap().1, "Cool.EXE");
        for bad in [r"\\server\share\a.exe", r"\\?\C:\a.exe", r"C:a.exe", "a.exe", r"Games\a.exe", r"C:\Games\a.txt", r"C:\Games\.exe", r"C:\a\..\b\x.exe", r"C:\Games\", "", r"C:\a:b\x.exe", "C:\\a\\x.exe\u{0}"] {
            assert!(split_exe_path(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn a_drive_root_and_windows_places_are_refused_but_a_game_inside_program_files_is_fine() {
        for bad in [
            r"C:\x.exe", r"D:\x.exe", r"C:\Windows\notepad.exe", r"C:\Windows\System32\cmd.exe", r"c:\WINDOWS\x\y.exe", r"D:\Windows\x.exe",
            r"C:\Program Files\x.exe", r"C:\Program Files (x86)\x.exe", r"C:\ProgramData\x.exe", r"C:\Users\x.exe", r"C:\Users\Bob\x.exe",
            r"D:\$Recycle.Bin\x.exe", r"D:\$Recycle.Bin\S-1\x.exe", r"C:\System Volume Information\x.exe",
            r"C:\Games\con.exe", r"C:\Games\NUL.exe", r"C:\Games\com1.exe", r"C:\Games\lpt9.txt.exe", r"C:\aux\Game.exe",
        ] {
            assert!(split_exe_path(bad).is_err(), "{bad:?}");
        }
        assert!(split_exe_path(r"C:\x.exe").unwrap_err().contains("top of a drive"));
        assert!(split_exe_path(r"C:\Windows\notepad.exe").unwrap_err().contains("not a Windows folder"));
        for ok in [r"C:\Program Files\Game\g.exe", r"C:\Program Files (x86)\Steam\steam.exe", r"C:\Users\Bob\Games\g.exe", r"C:\ProgramData\Game\g.exe", r"D:\Games\com10.exe", r"D:\Games\console.exe"] {
            assert!(split_exe_path(ok).is_ok(), "{ok:?}");
        }
        assert!(check_folder(r"C:\").is_err(), "a drive root is not a game folder");
        assert!(check_folder(r"C:\Windows").is_err() && check_folder(r"C:\Users").is_err());
    }

    #[test]
    fn adding_names_the_game_and_refuses_duplicates_and_removing_touches_only_the_list() {
        let mut s = ManualStore::default();
        let g = s.add(r"D:\Games\Cool\cool.exe", "").unwrap();
        assert_eq!((g.name.as_str(), g.to_found().store.as_str()), ("cool", "Manual"));
        assert!(g.id.starts_with("manual:"));
        assert!(s.add(r"d:\games\cool\COOL.exe", "Again").is_err(), "same program, any case");
        let h = s.add(r"D:\Games\Other\o.exe", "  My\u{7} Game  ").unwrap();
        assert_eq!(h.name, "My Game");
        assert!(s.add(r"D:\x\y.exe", &"n".repeat(500)).unwrap().name.len() <= MAX_NAME);
        assert!(s.remove(&g.id) && !s.remove(&g.id));
        assert_eq!(s.games.len(), 2);
    }

    #[test]
    fn a_folder_is_checked_like_a_program_path() {
        assert_eq!(check_folder(r"D:\Games\Cool\").unwrap(), r"D:\Games\Cool");
        assert!(check_folder(r"\\server\share").is_err() && check_folder(r"D:\a\..").is_err() && check_folder("Games").is_err());
    }

    #[test]
    fn the_list_is_capped() {
        let mut s = ManualStore::default();
        for i in 0..MAX_GAMES {
            s.add(&format!(r"D:\g\{i}\a.exe"), "").unwrap();
        }
        assert!(s.add(r"D:\g\extra\a.exe", "").is_err());
    }

    #[test]
    fn merging_adds_existing_manual_games_once_and_skips_missing_ones() {
        let mut s = ManualStore::default();
        let a = s.add(r"D:\Games\A\a.exe", "A").unwrap();
        s.add(r"D:\Games\Gone\g.exe", "Gone").unwrap();
        s.add(r"D:\Games\Steam\s.exe", "S").unwrap();
        let steam = FoundGame { id: "steam:1".into(), name: "S".into(), store: "Steam".into(), exe: "S.exe".into(), install_dir: r"d:\games\steam".into(), last_played: 5, launch_uri: "steam://run/1".into() };
        let out = merge(vec![steam], &s, &|p| !p.contains("Gone"));
        let ids: Vec<_> = out.iter().map(|g| g.id.as_str()).collect();
        assert_eq!(ids, ["steam:1", a.id.as_str()]);
        assert_eq!(out[1].store, "Manual");
        // It starts like any other game: its exe from its own folder, no launcher address.
        assert!(matches!(crate::games::launch_target(&out[1]), Some(crate::games::LaunchTarget::Exe { .. })));
    }

    #[test]
    fn a_damaged_file_is_an_error_and_a_round_trip_works() {
        let dir = std::env::temp_dir().join(format!("lathe-manual-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("manual-games.json");
        assert_eq!(ManualStore::load(&p).unwrap(), ManualStore::default());
        let mut s = ManualStore::default();
        s.add(r"D:\Games\A\a.exe", "A").unwrap();
        s.save(&p).unwrap();
        assert_eq!(ManualStore::load(&p).unwrap(), s);
        std::fs::write(&p, "{ no").unwrap();
        assert!(ManualStore::load(&p).is_err());
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
