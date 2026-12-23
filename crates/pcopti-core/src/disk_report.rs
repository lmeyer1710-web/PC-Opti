//! How much room each installed game takes, biggest first. Read-only: this module only adds up and sorts the sizes
//! it is given; nothing here, or in the code that reads the sizes, deletes, moves or changes a file.

use crate::games::FoundGame;
use serde::Serialize;

/// Where a game's size came from.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Source {
    /// The store's own record (Steam's `SizeOnDisk`).
    Store,
    /// Added up from the files in the game's folder.
    Folder,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameSize {
    pub id: String,
    pub name: String,
    pub store: String,
    pub path: String,
    /// None when the folder is missing or could not be read: the size is then unknown, not zero.
    pub bytes: Option<u64>,
    pub source: Option<Source>,
    pub missing: bool,
    /// "C:" for a path on a drive, otherwise "".
    pub drive: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DriveTotal {
    pub drive: String,
    pub bytes: u64,
    pub games: usize,
    /// "hdd", "sata-ssd", "nvme" or "ssd" as Windows reports the drive; None when it would not say.
    pub kind: Option<&'static str>,
    /// One plain sentence for a hard drive (what published tests found, and that Lathe never moves files); None otherwise.
    pub note: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DiskReport {
    pub games: Vec<GameSize>,
    pub drives: Vec<DriveTotal>,
    pub total_bytes: u64,
    /// How many games have no size (missing folder or unreadable), so the total is "at least" this much.
    pub unknown: usize,
}

/// "C:" for `C:\Games\x` or `c:/games/x`, otherwise "".
pub fn drive_of(path: &str) -> String {
    let b = path.as_bytes();
    if b.len() >= 2 && b[0].is_ascii_alphabetic() && b[1] == b':' {
        format!("{}:", (b[0] as char).to_ascii_uppercase())
    } else {
        String::new()
    }
}

/// The Steam app id in a `steam://rungameid/<id>` launch URI.
pub fn steam_appid(launch_uri: &str) -> Option<&str> {
    let id = launch_uri.strip_prefix("steam://rungameid/")?;
    (!id.is_empty() && id.len() <= 12 && id.bytes().all(|b| b.is_ascii_digit())).then_some(id)
}

/// Where Steam keeps the manifest of a game installed at `<library>\steamapps\common\<dir>`.
pub fn steam_manifest_path(install_dir: &str, appid: &str) -> Option<String> {
    if appid.is_empty() || !appid.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let trimmed = install_dir.trim_end_matches(['\\', '/']);
    let sep = trimmed.rfind(['\\', '/'])?;
    let common = &trimmed[..sep];
    let common_name_at = common.rfind(['\\', '/'])?;
    if !common[common_name_at + 1..].eq_ignore_ascii_case("common") {
        return None;
    }
    let steamapps = &common[..common_name_at];
    let steamapps_at = steamapps.rfind(['\\', '/'])?;
    if !steamapps[steamapps_at + 1..].eq_ignore_ascii_case("steamapps") {
        return None;
    }
    Some(format!("{}{}appmanifest_{appid}.acf", &common[..common_name_at], &common[common_name_at..common_name_at + 1]))
}

/// One game and what is known of its size. `exists` is whether its folder is there.
pub struct Measured<'a> {
    pub game: &'a FoundGame,
    pub exists: bool,
    pub bytes: Option<u64>,
    pub source: Option<Source>,
}

pub fn build(rows: Vec<Measured>) -> DiskReport {
    let mut games: Vec<GameSize> = rows
        .into_iter()
        .map(|m| {
            let known = m.exists && m.bytes.is_some();
            GameSize {
                id: m.game.id.clone(),
                name: m.game.name.clone(),
                store: m.game.store.clone(),
                path: m.game.install_dir.clone(),
                bytes: if known { m.bytes } else { None },
                source: if known { m.source } else { None },
                missing: !m.exists,
                drive: drive_of(&m.game.install_dir),
            }
        })
        .collect();
    // Biggest first; games of unknown size go last, in name order.
    games.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase())));
    let mut drives: Vec<DriveTotal> = Vec::new();
    for g in &games {
        let Some(bytes) = g.bytes else { continue };
        match drives.iter_mut().find(|d| d.drive == g.drive) {
            Some(d) => {
                d.bytes += bytes;
                d.games += 1;
            }
            None => drives.push(DriveTotal { drive: g.drive.clone(), bytes, games: 1, kind: None, note: None }),
        }
    }
    drives.sort_by(|a, b| b.bytes.cmp(&a.bytes).then_with(|| a.drive.cmp(&b.drive)));
    let total_bytes = drives.iter().map(|d| d.bytes).sum();
    let unknown = games.iter().filter(|g| g.bytes.is_none()).count();
    DiskReport { games, drives, total_bytes, unknown }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn game(id: &str, name: &str, dir: &str) -> FoundGame {
        FoundGame { id: id.into(), name: name.into(), store: "steam".into(), exe: String::new(), install_dir: dir.into(), last_played: 0, launch_uri: String::new() }
    }

    #[test]
    fn the_manifest_is_found_beside_the_common_folder() {
        assert_eq!(steam_manifest_path("D:\\SteamLibrary\\steamapps\\common\\Some Game", "123").as_deref(), Some("D:\\SteamLibrary\\steamapps\\appmanifest_123.acf"));
        assert_eq!(steam_manifest_path("/mnt/lib/SteamApps/Common/G/", "9").as_deref(), Some("/mnt/lib/SteamApps/appmanifest_9.acf"));
        assert_eq!(steam_manifest_path("D:\\Games\\Some Game", "123"), None, "not inside a Steam library");
        assert_eq!(steam_manifest_path("D:\\steamapps\\other\\G", "123"), None);
        assert_eq!(steam_manifest_path("D:\\L\\steamapps\\common\\G", "12..3"), None, "app ids are digits only");
        assert_eq!(steam_manifest_path("D:\\L\\steamapps\\common\\G", ""), None);
    }

    #[test]
    fn only_a_plain_steam_uri_gives_an_app_id() {
        assert_eq!(steam_appid("steam://rungameid/1245620"), Some("1245620"));
        assert_eq!(steam_appid("steam://rungameid/12x"), None);
        assert_eq!(steam_appid("https://x/1"), None);
        assert_eq!(steam_appid(""), None);
    }

    #[test]
    fn drives_are_read_from_the_path() {
        assert_eq!((drive_of("c:/g").as_str(), drive_of("D:\\g").as_str(), drive_of("\\\\nas\\g").as_str()), ("C:", "D:", ""));
    }

    #[test]
    fn games_are_sorted_by_size_with_unknown_ones_last() {
        let (a, b, c, d) = (game("a", "Alpha", "C:\\a"), game("b", "beta", "D:\\b"), game("c", "Gone", "D:\\c"), game("d", "Delta", "C:\\d"));
        let r = build(vec![
            Measured { game: &a, exists: true, bytes: Some(10), source: Some(Source::Store) },
            Measured { game: &b, exists: true, bytes: Some(30), source: Some(Source::Folder) },
            Measured { game: &c, exists: false, bytes: Some(99), source: Some(Source::Folder) },
            Measured { game: &d, exists: true, bytes: None, source: None },
        ]);
        assert_eq!(r.games.iter().map(|g| g.id.as_str()).collect::<Vec<_>>(), ["b", "a", "d", "c"]);
        assert!(r.games[3].missing && r.games[3].bytes.is_none(), "a missing folder is unknown, whatever size was passed in");
        assert_eq!(r.unknown, 2);
        assert_eq!(r.total_bytes, 40);
        assert_eq!(r.drives, vec![DriveTotal { drive: "D:".into(), bytes: 30, games: 1, kind: None, note: None }, DriveTotal { drive: "C:".into(), bytes: 10, games: 1, kind: None, note: None }]);
    }

    #[test]
    fn the_json_is_camel_case() {
        let g = game("a", "A", "C:\\a");
        let j = serde_json::to_value(build(vec![Measured { game: &g, exists: true, bytes: Some(1), source: Some(Source::Store) }])).unwrap();
        assert!(j.get("totalBytes").is_some() && j["games"][0]["source"] == "store");
    }
}
