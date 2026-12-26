//! Scans this PC for installed games: Steam libraries, Epic's manifests, and the usual
//! game folders on every fixed drive (Xbox, EA, Ubisoft, GOG, Rockstar, Riot, "Games"...).

use pcopti_core::games::{self, FoundGame};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

/// Folders (relative to a drive root) whose sub-folders are games, with the store to show.
const GAME_ROOTS: &[(&str, &str)] = &[
    ("XboxGames", "Xbox"),
    ("Program Files\\EA Games", "EA"),
    ("Program Files (x86)\\EA Games", "EA"),
    ("Program Files\\Electronic Arts", "EA"),
    ("Program Files (x86)\\Ubisoft\\Ubisoft Game Launcher\\games", "Ubisoft"),
    ("Program Files\\Ubisoft\\Ubisoft Game Launcher\\games", "Ubisoft"),
    ("Ubisoft Game Launcher\\games", "Ubisoft"),
    ("GOG Games", "GOG"),
    ("Program Files (x86)\\GOG Galaxy\\Games", "GOG"),
    ("Program Files\\Rockstar Games", "Rockstar"),
    ("Rockstar Games", "Rockstar"),
    ("Riot Games", "Riot"),
    ("Program Files\\Riot Games", "Riot"),
    ("Games", "Other"),
    ("Game", "Other"),
    ("My Games", "Other"),
    ("Program Files\\Epic Games", "Epic"),
    ("Epic Games", "Epic"),
];

/// One spelling per folder so "D:/Games/X", "d:\\games\\x\\" and "D:\\Games\\X" are the same key.
fn norm_path(p: &str) -> String {
    p.replace('/', "\\").trim_end_matches('\\').to_lowercase()
}

/// Letters of drives that are real disks (not CD, USB stick or network share).
#[cfg(windows)]
fn fixed_drives() -> Vec<PathBuf> {
    extern "system" {
        fn GetDriveTypeW(root: *const u16) -> u32;
    }
    (b'A'..=b'Z')
        .filter_map(|l| {
            let root = format!("{}:\\", l as char);
            let wide: Vec<u16> = root.encode_utf16().chain(std::iter::once(0)).collect();
            // 3 = DRIVE_FIXED
            (unsafe { GetDriveTypeW(wide.as_ptr()) } == 3).then(|| PathBuf::from(root))
        })
        .collect()
}

#[cfg(not(windows))]
fn fixed_drives() -> Vec<PathBuf> {
    vec![]
}

/// Every .exe within `depth` folders of `dir`, as (path relative to dir, size). Shallow
/// folders are read first, so a huge Content folder can't use up the budget before the
/// game's own Binaries folder is reached.
/// The .exe files in a folder the person chose (two levels deep, largest first), as paths relative to it.
pub fn exes_in_folder(dir: &str) -> Vec<String> {
    let mut v = exes_in(Path::new(dir), 2);
    v.sort_by(|a, b| b.1.cmp(&a.1));
    v.into_iter().map(|(rel, _)| rel).collect()
}

pub(crate) fn exes_in(dir: &Path, depth: usize) -> Vec<(String, u64)> {
    let mut out = Vec::new();
    let mut budget = 30_000usize;
    let mut level = vec![dir.to_path_buf()];
    for d in 0..=depth {
        let mut next = Vec::new();
        for cur in &level {
            let Ok(rd) = fs::read_dir(cur) else { continue };
            for entry in rd.flatten() {
                if budget == 0 {
                    return out;
                }
                budget -= 1;
                let Ok(meta) = entry.metadata() else { continue };
                let path = entry.path();
                if meta.is_dir() {
                    if d < depth {
                        next.push(path);
                    }
                } else if path.extension().is_some_and(|e| e.eq_ignore_ascii_case("exe")) {
                    if let Ok(rel) = path.strip_prefix(dir) {
                        out.push((rel.to_string_lossy().into_owned(), meta.len()));
                    }
                }
            }
        }
        level = next;
    }
    out
}

fn steam_roots() -> Vec<PathBuf> {
    let mut roots: Vec<PathBuf> = Vec::new();
    for p in [crate::winreg_impl::read_user_string(r"Software\Valve\Steam", "SteamPath"), crate::winreg_impl::read_string(r"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath")] {
        if !p.is_empty() {
            roots.push(PathBuf::from(p.replace('/', "\\")));
        }
    }
    for drive in fixed_drives() {
        for rel in ["Program Files (x86)\\Steam", "Program Files\\Steam", "Steam", "SteamLibrary", "Games\\Steam", "Games\\SteamLibrary"] {
            roots.push(drive.join(rel));
        }
    }
    roots
}

fn scan_steam(seen: &mut HashSet<String>, out: &mut Vec<FoundGame>) {
    let mut libraries: Vec<PathBuf> = Vec::new();
    let mut add = |p: PathBuf| {
        let key = p.to_string_lossy().to_lowercase();
        if p.join("steamapps").is_dir() && !libraries.iter().any(|l| l.to_string_lossy().to_lowercase() == key) {
            libraries.push(p);
        }
    };
    for root in steam_roots() {
        if let Ok(text) = fs::read_to_string(root.join("steamapps").join("libraryfolders.vdf")) {
            for p in games::steam_library_paths(&text) {
                add(PathBuf::from(p));
            }
        }
        add(root);
    }
    for lib in libraries {
        let apps = lib.join("steamapps");
        let Ok(rd) = fs::read_dir(&apps) else { continue };
        for entry in rd.flatten() {
            let file = entry.file_name().to_string_lossy().into_owned();
            if !(file.starts_with("appmanifest_") && file.ends_with(".acf")) {
                continue;
            }
            let Ok(text) = fs::read_to_string(entry.path()) else { continue };
            let Some(app) = games::parse_steam_manifest(&text) else { continue };
            if games::is_steam_tool(&app) || !app.is_installed() {
                continue;
            }
            let dir = apps.join("common").join(&app.installdir);
            if !dir.is_dir() {
                continue; // listed but not installed (or moved)
            }
            // No .exe at all means the files are gone or the install never finished.
            let Some(exe) = games::pick_main_exe(&exes_in(&dir, 4), &app.name) else { continue };
            seen.insert(norm_path(&dir.to_string_lossy()));
            out.push(FoundGame { id: games::make_id("Steam", &app.name), name: app.name, store: "Steam".into(), exe, install_dir: dir.to_string_lossy().into_owned(), last_played: app.last_played, launch_uri: games::steam_uri(&app.appid).unwrap_or_default() });
        }
    }
}

fn scan_epic(seen: &mut HashSet<String>, out: &mut Vec<FoundGame>) {
    let base = std::env::var_os("ProgramData").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(r"C:\ProgramData"));
    let Ok(rd) = fs::read_dir(base.join("Epic").join("EpicGamesLauncher").join("Data").join("Manifests")) else { return };
    for entry in rd.flatten() {
        if entry.path().extension().is_none_or(|e| !e.eq_ignore_ascii_case("item")) {
            continue;
        }
        let Ok(text) = fs::read_to_string(entry.path()) else { continue };
        let Some(game) = games::parse_epic_item(&text) else { continue };
        if !Path::new(&game.install_dir).is_dir() {
            continue;
        }
        seen.insert(norm_path(&game.install_dir));
        out.push(game);
    }
}

/// Games that launchers register in Windows' installed-programs list (Rockstar, Battle.net,
/// EA, Ubisoft...). Returns the games whose folder exists, and a name -> store map that also
/// covers entries whose recorded folder is stale, so a moved game still gets the right store.
fn scan_registry(seen: &mut HashSet<String>, out: &mut Vec<FoundGame>) -> std::collections::HashMap<String, String> {
    let mut known = std::collections::HashMap::new();
    for prog in crate::winreg_impl::installed_programs() {
        let Some(store) = games::store_for_publisher(&prog.publisher) else { continue };
        if games::is_not_a_game(&prog.name) {
            continue;
        }
        known.insert(games::normalize(&prog.name), store.to_string());
        let loc = prog.location.trim().trim_matches('"').trim_end_matches('\\').to_string();
        let dir = Path::new(&loc);
        // A bare drive letter ("C:") would mean "the current folder on that drive": not a game folder.
        if loc.len() <= 2 || !dir.is_dir() || seen.contains(&norm_path(&loc)) {
            continue;
        }
        let Some(exe) = games::pick_main_exe(&exes_in(dir, 4), &prog.name) else { continue };
        seen.insert(norm_path(&loc));
        out.push(FoundGame { id: games::make_id(store, &prog.name), name: prog.name, store: store.into(), exe, install_dir: loc, last_played: 0, launch_uri: String::new() });
    }
    known
}

/// Game folders on every fixed drive: the usual launcher folders, plus any top-level folder
/// with "game" in its name (Games, XGames, GOG Games...).
fn game_roots(drive: &Path) -> Vec<(PathBuf, String)> {
    let mut roots: Vec<(PathBuf, String)> = GAME_ROOTS.iter().map(|(rel, store)| (drive.join(rel), (*store).to_string())).collect();
    if let Ok(rd) = fs::read_dir(drive) {
        for entry in rd.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            // Only add folders the fixed list doesn't already cover, so none is read twice.
            if entry.path().is_dir() && name.to_lowercase().contains("game") && !roots.iter().any(|(r, _)| norm_path(&r.to_string_lossy()) == norm_path(&entry.path().to_string_lossy())) {
                roots.push((entry.path(), "Other".into()));
            }
        }
    }
    roots
}

fn scan_folders(seen: &mut HashSet<String>, known: &std::collections::HashMap<String, String>, out: &mut Vec<FoundGame>) {
    for drive in fixed_drives() {
        for (root, store) in game_roots(&drive) {
            let Ok(rd) = fs::read_dir(&root) else { continue };
            for entry in rd.flatten() {
                let dir = entry.path();
                if !dir.is_dir() {
                    continue;
                }
                let key = norm_path(&dir.to_string_lossy());
                // A Steam library or the Steam folder itself, sitting inside a Games folder.
                if seen.contains(&key) || dir.join("steamapps").is_dir() || dir.join("steam.exe").is_file() {
                    continue;
                }
                let folder = entry.file_name().to_string_lossy().into_owned();
                let name = games::name_from_folder(&folder);
                if games::is_not_a_game(&name) {
                    continue;
                }
                let Some(exe) = games::pick_main_exe(&exes_in(&dir, 4), &name) else { continue };
                let store = known.get(&games::normalize(&name)).cloned().unwrap_or_else(|| store.clone());
                seen.insert(key);
                out.push(FoundGame { id: games::make_id(&store, &name), name, store, exe, install_dir: dir.to_string_lossy().into_owned(), last_played: 0, launch_uri: String::new() });
            }
        }
    }
}

/// Every installed game this PC has, most recently played first.
pub fn scan() -> Result<Vec<FoundGame>, String> {
    #[cfg(not(windows))]
    return Err(crate::NOT_WINDOWS.into());
    #[cfg(windows)]
    {
        let mut seen = HashSet::new();
        let mut out = Vec::new();
        scan_steam(&mut seen, &mut out);
        scan_epic(&mut seen, &mut out);
        let known = scan_registry(&mut seen, &mut out);
        scan_folders(&mut seen, &known, &mut out);
        // The same game can turn up twice (Steam folder and a registry entry): keep the first.
        let mut names = HashSet::new();
        out.retain(|g| names.insert(games::normalize(&g.name)));
        games::sort_games(&mut out);
        Ok(out)
    }
}
