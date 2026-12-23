//! Reads how big each installed game is. Read-only: files are only listed and their sizes added up.
//! Steam games use Steam's own `SizeOnDisk` from the game's appmanifest; every other game, and a Steam game without
//! a readable manifest, is added up from the files in its folder (links are not followed).

use pcopti_core::disk_report::{build, steam_appid, steam_manifest_path, DiskReport, Measured, Source};
use pcopti_core::game_readiness::DriveKind;
use pcopti_core::games::{parse_steam_manifest, FoundGame};
use std::path::Path;

const MAX_ENTRIES: usize = 400_000;

/// Total size of the files under `dir`; None when the folder holds more than `MAX_ENTRIES` entries (the figure
/// would be only part of the truth) or cannot be opened.
pub fn folder_bytes(dir: &Path) -> Option<u64> {
    let mut total = 0u64;
    let mut seen = 0usize;
    let mut stack = vec![dir.to_path_buf()];
    let mut first = true;
    while let Some(cur) = stack.pop() {
        let rd = match std::fs::read_dir(&cur) {
            Ok(r) => r,
            Err(_) if first => return None,
            Err(_) => continue,
        };
        first = false;
        for e in rd.flatten() {
            seen += 1;
            if seen > MAX_ENTRIES {
                return None;
            }
            let Ok(t) = e.file_type() else { continue };
            if t.is_symlink() {
                continue;
            }
            if t.is_dir() {
                stack.push(e.path());
            } else if let Ok(m) = e.metadata() {
                total += m.len();
            }
        }
    }
    Some(total)
}

fn steam_size(game: &FoundGame) -> Option<u64> {
    let id = steam_appid(&game.launch_uri)?;
    let manifest = steam_manifest_path(&game.install_dir, id)?;
    let app = parse_steam_manifest(&std::fs::read_to_string(manifest).ok()?)?;
    app.size_on_disk
}

fn measure(game: &FoundGame) -> (bool, Option<u64>, Option<Source>) {
    let dir = Path::new(&game.install_dir);
    if !dir.is_dir() {
        return (false, None, None);
    }
    if let Some(b) = steam_size(game) {
        return (true, Some(b), Some(Source::Store));
    }
    match folder_bytes(dir) {
        Some(b) => (true, Some(b), Some(Source::Folder)),
        None => (true, None, None),
    }
}

pub fn report(games: &[FoundGame]) -> DiskReport {
    let measured: Vec<(bool, Option<u64>, Option<Source>)> = games.iter().map(measure).collect();
    let mut out = build(games.iter().zip(measured).map(|(game, (exists, bytes, source))| Measured { game, exists, bytes, source }).collect());
    for d in &mut out.drives {
        // A drive total with no letter (a network path) is left unlabelled; Windows is asked once per drive.
        let kind = d.drive.chars().next().and_then(|c| crate::drivekind::kind_of(Path::new(&format!("{c}:\\"))));
        d.kind = kind.map(|k| k.id());
        d.note = (kind == Some(DriveKind::Hdd)).then(|| pcopti_core::game_readiness::drive_reading(kind).text);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn game(id: &str, name: &str, dir: &Path, appid: Option<&str>) -> FoundGame {
        FoundGame {
            id: id.into(),
            name: name.into(),
            store: if appid.is_some() { "steam" } else { "gog" }.into(),
            exe: String::new(),
            install_dir: dir.to_string_lossy().into_owned(),
            last_played: 0,
            launch_uri: appid.map(|a| format!("steam://rungameid/{a}")).unwrap_or_default(),
        }
    }

    fn manifest(appid: &str, dir: &str, size: &str) -> String {
        format!("\"AppState\"\n{{\n\t\"appid\"\t\t\"{appid}\"\n\t\"name\"\t\t\"x\"\n\t\"installdir\"\t\t\"{dir}\"\n\t\"SizeOnDisk\"\t\t\"{size}\"\n}}\n")
    }

    #[test]
    fn a_fake_steam_library_with_spaces_a_second_library_and_a_missing_folder() {
        let tmp = std::env::temp_dir().join(format!("lathe-disk-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        // Library one: "Steam Library One" holds a game with a manifest; the files on disk are tiny on purpose.
        let lib1 = tmp.join("Steam Library One").join("steamapps");
        fs::create_dir_all(lib1.join("common").join("Big Game")).unwrap();
        fs::write(lib1.join("common").join("Big Game").join("a.bin"), [0u8; 10]).unwrap();
        fs::write(lib1.join("appmanifest_100.acf"), manifest("100", "Big Game", "5000")).unwrap();
        // Library two (stands in for a second drive): manifest gone, so the folder is added up.
        let lib2 = tmp.join("second drive").join("SteamLibrary").join("steamapps");
        fs::create_dir_all(lib2.join("common").join("Small Game").join("sub")).unwrap();
        fs::write(lib2.join("common").join("Small Game").join("sub").join("b.bin"), [0u8; 700]).unwrap();
        fs::write(lib2.join("common").join("Small Game").join("c.bin"), [0u8; 300]).unwrap();
        // A game whose folder was deleted by hand.
        let gone = lib1.join("common").join("Gone Game");
        // A GOG game: no manifest, folder added up.
        let gog = tmp.join("GOG Games").join("Old Game");
        fs::create_dir_all(&gog).unwrap();
        fs::write(gog.join("d.bin"), [0u8; 40]).unwrap();

        let games = [
            game("big", "Big Game", &lib1.join("common").join("Big Game"), Some("100")),
            game("small", "Small Game", &lib2.join("common").join("Small Game"), Some("200")),
            game("gone", "Gone Game", &gone, Some("300")),
            game("old", "Old Game", &gog, None),
        ];
        let r = report(&games);
        let by = |id: &str| r.games.iter().find(|g| g.id == id).unwrap().clone();
        assert_eq!((by("big").bytes, by("big").source), (Some(5000), Some(Source::Store)), "Steam's figure wins over the files");
        assert_eq!((by("small").bytes, by("small").source), (Some(1000), Some(Source::Folder)));
        assert_eq!((by("old").bytes, by("old").source), (Some(40), Some(Source::Folder)));
        assert!(by("gone").missing && by("gone").bytes.is_none());
        assert_eq!(r.games.iter().map(|g| g.id.as_str()).collect::<Vec<_>>(), ["big", "small", "old", "gone"]);
        assert_eq!((r.total_bytes, r.unknown), (6040, 1));
        // Nothing was changed: every file is still there.
        assert!(lib1.join("appmanifest_100.acf").is_file() && gog.join("d.bin").is_file());
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn a_missing_folder_has_no_size_and_a_file_is_not_a_game_folder() {
        assert_eq!(folder_bytes(Path::new("/definitely/not/here")), None);
        let f = std::env::temp_dir().join(format!("lathe-disk-file-{}", std::process::id()));
        fs::write(&f, b"x").unwrap();
        assert_eq!(folder_bytes(&f), None);
        let _ = fs::remove_file(&f);
    }
}
