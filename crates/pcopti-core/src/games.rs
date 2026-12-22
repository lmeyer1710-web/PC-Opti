//! Finding installed games: parsers for Steam's and Epic's own files, and the rules that
//! decide which folders are games and which .exe starts them. Pure functions on text and
//! file lists, so they are tested everywhere; the Windows crate does the actual disk scan.

use serde::Serialize;

/// One installed game found on this PC.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FoundGame {
    pub id: String,
    pub name: String,
    pub store: String,
    /// File name of the .exe that starts the game ("" if none could be found).
    pub exe: String,
    pub install_dir: String,
    /// Unix seconds, 0 when the store doesn't record it.
    pub last_played: i64,
}

// ---------- Valve's text format (libraryfolders.vdf, appmanifest_*.acf) ----------

#[derive(Debug, Clone, PartialEq)]
pub enum Vdf {
    Str(String),
    Map(Vec<(String, Vdf)>),
}

impl Vdf {
    /// Child by key, ignoring case (Steam files are not consistent about it).
    pub fn get(&self, key: &str) -> Option<&Vdf> {
        match self {
            Vdf::Map(items) => items.iter().find(|(k, _)| k.eq_ignore_ascii_case(key)).map(|(_, v)| v),
            Vdf::Str(_) => None,
        }
    }
    pub fn text(&self) -> Option<&str> {
        match self {
            Vdf::Str(s) => Some(s),
            Vdf::Map(_) => None,
        }
    }
    pub fn get_text(&self, key: &str) -> Option<&str> {
        self.get(key).and_then(|v| v.text())
    }
}

fn tokens(text: &str) -> Vec<Result<String, char>> {
    // Ok(string) is a quoted token; Err('{') / Err('}') are braces.
    let mut out = Vec::new();
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '"' => {
                let mut s = String::new();
                while let Some(c) = chars.next() {
                    match c {
                        '"' => break,
                        '\\' => match chars.next() {
                            Some('n') => s.push('\n'),
                            Some('t') => s.push('\t'),
                            Some(other) => s.push(other), // \\ becomes \, \" becomes "
                            None => break,
                        },
                        other => s.push(other),
                    }
                }
                out.push(Ok(s));
            }
            '{' | '}' => out.push(Err(c)),
            '/' if chars.peek() == Some(&'/') => {
                for c in chars.by_ref() {
                    if c == '\n' {
                        break;
                    }
                }
            }
            _ => {}
        }
    }
    out
}

fn parse_map(toks: &[Result<String, char>], pos: &mut usize) -> Vec<(String, Vdf)> {
    let mut items = Vec::new();
    while *pos < toks.len() {
        match &toks[*pos] {
            Err('}') => {
                *pos += 1;
                return items;
            }
            Err(_) => *pos += 1,
            Ok(key) => {
                *pos += 1;
                match toks.get(*pos) {
                    Some(Ok(value)) => {
                        items.push((key.clone(), Vdf::Str(value.clone())));
                        *pos += 1;
                    }
                    Some(Err('{')) => {
                        *pos += 1;
                        let inner = parse_map(toks, pos);
                        items.push((key.clone(), Vdf::Map(inner)));
                    }
                    _ => {}
                }
            }
        }
    }
    items
}

pub fn parse_vdf(text: &str) -> Vdf {
    let toks = tokens(text);
    let mut pos = 0;
    Vdf::Map(parse_map(&toks, &mut pos))
}

/// Library folders listed in Steam's libraryfolders.vdf (both the old and the new layout).
pub fn steam_library_paths(vdf_text: &str) -> Vec<String> {
    let root = parse_vdf(vdf_text);
    let Some(Vdf::Map(entries)) = root.get("libraryfolders") else { return vec![] };
    let mut out = Vec::new();
    for (key, value) in entries {
        if !key.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        let path = match value {
            Vdf::Str(s) => Some(s.as_str()), // old layout: "1" "D:\\SteamLibrary"
            Vdf::Map(_) => value.get_text("path"),
        };
        if let Some(p) = path.filter(|p| !p.is_empty()) {
            out.push(p.to_string());
        }
    }
    out
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SteamApp {
    pub appid: String,
    pub name: String,
    pub installdir: String,
    pub last_played: i64,
    /// Steam's StateFlags; bit 4 means fully installed. None if the manifest has none.
    pub state_flags: Option<u32>,
}

impl SteamApp {
    /// False for games that are queued or still downloading.
    pub fn is_installed(&self) -> bool {
        self.state_flags.is_none_or(|f| f & 4 != 0)
    }
}

/// One appmanifest_*.acf. None when it has no name or install folder.
pub fn parse_steam_manifest(text: &str) -> Option<SteamApp> {
    let root = parse_vdf(text);
    let state = root.get("AppState")?;
    let name = state.get_text("name")?.trim().to_string();
    let installdir = state.get_text("installdir")?.trim().to_string();
    if name.is_empty() || installdir.is_empty() {
        return None;
    }
    Some(SteamApp {
        appid: state.get_text("appid").unwrap_or("").to_string(),
        name,
        installdir,
        last_played: state.get_text("LastPlayed").and_then(|s| s.parse().ok()).unwrap_or(0),
        state_flags: state.get_text("StateFlags").and_then(|s| s.parse().ok()),
    })
}

/// Steam installs runtimes and tools next to games; they are not games.
pub fn is_steam_tool(app: &SteamApp) -> bool {
    let n = app.name.to_ascii_lowercase();
    matches!(app.appid.as_str(), "228980" | "1070560" | "1391110" | "1628350" | "1493710")
        || n.starts_with("steamworks")
        || n.starts_with("proton")
        || n.starts_with("steam linux runtime")
        || n == "steamvr"
        || n.contains("redistributable")
}

// ---------- Epic Games Launcher (.item manifests are JSON) ----------

pub fn parse_epic_item(json: &str) -> Option<FoundGame> {
    let v: serde_json::Value = serde_json::from_str(json).ok()?;
    let name = v.get("DisplayName")?.as_str()?.trim().to_string();
    let dir = v.get("InstallLocation")?.as_str()?.trim().to_string();
    let exe = v.get("LaunchExecutable").and_then(|e| e.as_str()).unwrap_or("").to_string();
    // DLC and add-ons have no launch executable; unfinished installs are not playable.
    if name.is_empty() || dir.is_empty() || exe.is_empty() || v.get("bIsIncompleteInstall").and_then(|b| b.as_bool()).unwrap_or(false) {
        return None;
    }
    let exe_name = exe.rsplit(['/', '\\']).next().unwrap_or(&exe).to_string();
    Some(FoundGame { id: make_id("Epic", &name), name, store: "Epic".into(), exe: exe_name, install_dir: dir, last_played: 0 })
}

// ---------- Folder-based rules (everything without a launcher manifest) ----------

pub fn make_id(store: &str, name: &str) -> String {
    let slug: String = format!("{store}-{name}").chars().map(|c| if c.is_ascii_alphanumeric() { c.to_ascii_lowercase() } else { '-' }).collect();
    let slug = slug.split('-').filter(|p| !p.is_empty()).collect::<Vec<_>>().join("-");
    // A name with no Latin letters or digits (a Japanese or Russian title) would slug to just
    // the store: add a stable hash of the name so two such games never share an id.
    if name.chars().any(|c| c.is_ascii_alphanumeric()) {
        slug
    } else {
        let hash = name.bytes().fold(0xcbf29ce484222325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100000001b3));
        format!("{slug}-{hash:x}")
    }
}

/// A readable name from a folder name: "Project_Zomboid" becomes "Project Zomboid".
pub fn name_from_folder(folder: &str) -> String {
    let spaced = if !folder.contains(' ') && folder.matches('.').count() >= 2 { folder.replace('.', " ") } else { folder.to_string() };
    spaced.replace('_', " ").split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Executables that belong to a game's installer, anti-cheat, crash reporter or bundled tools.
/// Matches the start or end of the name, so "CrashBandicoot.exe" and "Crashday.exe" stay games.
pub fn is_helper_exe(file_name: &str) -> bool {
    let n = file_name.to_ascii_lowercase();
    let Some(stem) = n.strip_suffix(".exe") else { return true };
    const STARTS: &[&str] = &[
        "unins", "uninstall", "unitycrashhandler", "crashreport", "crashhandler", "crashpad", "crashsender", "createdump", "vcredist", "vc_redist", "dxsetup", "dxwebsetup", "dotnet", "setup", "installer",
        "easyanticheat", "eac_", "battleye", "beservice", "notification_helper", "cefprocess", "webhelper", "updater", "launcherhelper", "oalinst", "physx", "ue4prereq", "bugreport", "jaccess", "jabswitch", "ffmpeg", "7z",
    ];
    const EXACT: &[&str] = &["java", "javaw", "python", "pythonw", "report"];
    const ENDS: &[&str] = &["_setup", "-setup", "setup", "diag", "_diag", "subprocess", "helper", "_updater"];
    EXACT.contains(&stem) || STARTS.iter().any(|p| stem.starts_with(p)) || ENDS.iter().any(|e| stem.ends_with(e)) || stem.contains("diag_") || stem.contains("subprocess")
}

/// Letters and digits only, lower case: "Baldur's Gate 3" and "BaldursGate3" compare equal.
pub fn normalize(name: &str) -> String {
    name.chars().filter(|c| c.is_alphanumeric()).flat_map(|c| c.to_lowercase()).collect()
}

/// Folders inside a game that hold bundled runtimes and installers, never the game itself.
fn in_helper_folder(rel_path: &str) -> bool {
    let mut parts: Vec<&str> = rel_path.split(['/', '\\']).collect();
    parts.pop(); // the file name
    parts.iter().any(|d| {
        let d = d.to_ascii_lowercase();
        d.starts_with("jre") || d.starts_with("jdk") || d.contains("redist") || d == "directx" || d == "prerequisites" || d == "thirdparty" || d == "__installer" || d == "easyanticheat" || d == "battleye"
    })
}

/// Of the .exe files found in a game folder, the one that starts the game. An exe named
/// like the game wins; otherwise the biggest one that is not a helper. Each item is
/// (path relative to the game folder, size in bytes).
pub fn pick_main_exe(files: &[(String, u64)], game_name: &str) -> Option<String> {
    let hint = normalize(game_name);
    // "Kitten Space Agency" -> KSA.exe
    let initials: String = game_name.split(|c: char| !c.is_alphanumeric()).filter_map(|w| w.chars().next()).flat_map(|c| c.to_lowercase()).collect();
    let file_name = |p: &str| p.rsplit(['/', '\\']).next().unwrap_or(p).to_string();
    files
        .iter()
        .filter(|(path, _)| !in_helper_folder(path) && !is_helper_exe(&file_name(path)))
        .max_by_key(|(path, size)| {
            let stem = normalize(file_name(path).trim_end_matches(".exe").trim_end_matches(".EXE"));
            let named_like_game = !hint.is_empty() && ((stem.len() >= 4 && (hint.contains(&stem) || stem.contains(&hint))) || (stem.len() >= 3 && stem == initials));
            (named_like_game, *size)
        })
        .map(|(path, _)| file_name(path))
}

/// Entries in Windows' installed-programs list that are launchers, SDKs or anti-cheat, not
/// games. Matches whole words, so "Assassin's Creed Origins" and "Truck Driver" stay games.
pub fn is_not_a_game(name: &str) -> bool {
    let words: Vec<String> = name.to_lowercase().split(|c: char| !c.is_alphanumeric()).filter(|w| !w.is_empty()).map(String::from).collect();
    let padded = format!(" {} ", words.join(" "));
    const PHRASES: &[&str] = &[
        "launcher", "social club", "sdk", "battle net", "redistributable", "redistributables", "updater", "helper", "online services", "anti cheat", "anticheat", "vanguard", "bootstrapper", "gog galaxy",
        "game center", "ea desktop", "ea app", "ubisoft connect", "epic games", "easy anti cheat",
    ];
    words == ["origin"] || PHRASES.iter().any(|p| padded.contains(&format!(" {p} ")))
}

/// Which store a program belongs to, judged by its publisher; None for non-game publishers.
pub fn store_for_publisher(publisher: &str) -> Option<&'static str> {
    let p = publisher.to_ascii_lowercase();
    const MAP: &[(&str, &str)] = &[
        ("rockstar", "Rockstar"),
        ("blizzard", "Battle.net"),
        ("activision", "Battle.net"),
        ("electronic arts", "EA"),
        ("ea games", "EA"),
        ("ubisoft", "Ubisoft"),
        ("riot games", "Riot"),
        ("bethesda", "Bethesda"),
        ("cd projekt", "GOG"),
        ("gog", "GOG"),
        ("wargaming", "Wargaming"),
        ("take-two", "2K"),
        ("2k", "2K"),
        ("square enix", "Square Enix"),
        ("sega", "SEGA"),
        ("capcom", "Capcom"),
        ("paradox", "Paradox"),
        ("gaijin", "Gaijin"),
        ("bohemia", "Bohemia"),
    ];
    MAP.iter().find(|(k, _)| p.contains(k)).map(|(_, v)| *v)
}

/// Newest first, then by name.
pub fn sort_games(games: &mut [FoundGame]) {
    games.sort_by(|a, b| b.last_played.cmp(&a.last_played).then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase())));
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIBS_NEW: &str = r#""libraryfolders"
{
	"0"
	{
		"path"		"C:\\Program Files (x86)\\Steam"
		"label"		""
		"apps"
		{
			"228980"		"123"
		}
	}
	"1"
	{
		"path"		"D:\\SteamLibrary"
	}
}"#;

    #[test]
    fn steam_libraries_new_and_old_layout() {
        assert_eq!(steam_library_paths(LIBS_NEW), vec![r"C:\Program Files (x86)\Steam", r"D:\SteamLibrary"]);
        let old = "\"LibraryFolders\"\n{\n\t\"TimeNextStatsReport\"\t\"123\"\n\t\"1\"\t\"E:\\\\Games\\\\Steam\"\n}";
        assert_eq!(steam_library_paths(old), vec![r"E:\Games\Steam"]);
        assert!(steam_library_paths("garbage").is_empty());
    }

    #[test]
    fn steam_manifest_gives_name_folder_and_last_played() {
        let acf = "\"AppState\"\n{\n\t\"appid\"\t\"1086940\"\n\t\"name\"\t\"Baldur's Gate 3\"\n\t\"installdir\"\t\"Baldurs Gate 3\"\n\t\"LastPlayed\"\t\"1765000000\"\n}";
        let app = parse_steam_manifest(acf).unwrap();
        assert_eq!(app.name, "Baldur's Gate 3");
        assert_eq!(app.installdir, "Baldurs Gate 3");
        assert_eq!(app.last_played, 1765000000);
        assert!(!is_steam_tool(&app));
        assert!(parse_steam_manifest("\"AppState\" { \"appid\" \"1\" }").is_none());
    }

    #[test]
    fn steam_tools_are_not_games() {
        let tool = |appid: &str, name: &str| SteamApp { appid: appid.into(), name: name.into(), installdir: "x".into(), last_played: 0, state_flags: None };
        assert!(is_steam_tool(&tool("228980", "Steamworks Common Redistributables")));
        assert!(is_steam_tool(&tool("1", "Proton 9.0")));
        assert!(is_steam_tool(&tool("1", "Steam Linux Runtime 3.0 (sniper)")));
        assert!(!is_steam_tool(&tool("730", "Counter-Strike 2")));
    }

    #[test]
    fn epic_item_needs_a_launch_exe_and_a_finished_install() {
        let ok = r#"{"DisplayName":"Fortnite","InstallLocation":"D:\\Epic\\Fortnite","LaunchExecutable":"FortniteGame\\Binaries\\Win64\\FortniteClient-Win64-Shipping.exe","bIsIncompleteInstall":false}"#;
        let g = parse_epic_item(ok).unwrap();
        assert_eq!((g.name.as_str(), g.store.as_str(), g.exe.as_str()), ("Fortnite", "Epic", "FortniteClient-Win64-Shipping.exe"));
        assert!(parse_epic_item(r#"{"DisplayName":"DLC","InstallLocation":"D:\\x","LaunchExecutable":""}"#).is_none());
        assert!(parse_epic_item(r#"{"DisplayName":"A","InstallLocation":"D:\\x","LaunchExecutable":"a.exe","bIsIncompleteInstall":true}"#).is_none());
        assert!(parse_epic_item("not json").is_none());
    }

    #[test]
    fn main_exe_is_the_biggest_that_is_not_a_helper() {
        let files = vec![
            ("Game.exe".to_string(), 60_000_000),
            ("UnityCrashHandler64.exe".to_string(), 1_200_000),
            ("bin\\EasyAntiCheat\\EasyAntiCheat_Setup.exe".to_string(), 90_000_000),
            ("vcredist_x64.exe".to_string(), 25_000_000),
            ("notes.txt".to_string(), 999_999_999),
        ];
        assert_eq!(pick_main_exe(&files, "Game").as_deref(), Some("Game.exe"));
        assert_eq!(pick_main_exe(&[("unins000.exe".to_string(), 5)], "x"), None);
        assert_eq!(pick_main_exe(&[("bin/x64/Sea Power.exe".to_string(), 5)], "Sea Power").as_deref(), Some("Sea Power.exe"));
    }

    #[test]
    fn exe_named_like_the_game_beats_a_bigger_tool() {
        let files = vec![
            ("jre/bin/java.exe".to_string(), 300_000),
            ("jre/bin/jaccessinspector.exe".to_string(), 900_000_000),
            ("ProjectZomboid64.exe".to_string(), 500_000),
            ("DayZDiag_x64.exe".to_string(), 90_000_000),
            ("DayZ_x64.exe".to_string(), 60_000_000),
        ];
        assert_eq!(pick_main_exe(&files, "Project Zomboid").as_deref(), Some("ProjectZomboid64.exe"));
        assert_eq!(pick_main_exe(&files, "DayZ").as_deref(), Some("DayZ_x64.exe"));
        let ksa = vec![("Brutal.Monitor.Subprocess.exe".to_string(), 70_000_000), ("KSA.exe".to_string(), 200_000), ("unins000.exe".to_string(), 4_000_000)];
        assert_eq!(pick_main_exe(&ksa, "Kitten Space Agency").as_deref(), Some("KSA.exe"));
    }

    #[test]
    fn real_games_with_scary_words_are_kept() {
        for exe in ["CrashBandicootNSaneTrilogy.exe", "Crashday.exe", "ReportersGame.exe", "JavaQuest.exe", "PythonSnakes.exe", "Stage.exe"] {
            assert!(!is_helper_exe(exe), "{exe} was treated as a helper");
        }
        for exe in ["unins000.exe", "UnityCrashHandler64.exe", "vc_redist.x64.exe", "ArmaReforgerSteamDiag.exe", "DayZDiag_x64.exe", "Brutal.Monitor.Subprocess.exe", "DXSETUP.exe", "readme.txt"] {
            assert!(is_helper_exe(exe), "{exe} should be a helper");
        }
        for name in ["Assassin's Creed Origins", "Dragon Age: Origins", "Divinity: Original Sin 2", "Truck Driver", "Driver San Francisco", "EA Sports FC 25", "Galaxy on Fire"] {
            assert!(!is_not_a_game(name), "{name} was treated as a launcher");
        }
        for name in ["Origin", "Riot Vanguard", "GOG GALAXY", "EA Desktop", "Epic Games Launcher", "Battle.net", "Rockstar Games Social Club", "Ubisoft Connect", "Microsoft DirectX Redistributable"] {
            assert!(is_not_a_game(name), "{name} should be filtered");
        }
    }

    #[test]
    fn ids_never_collide_for_non_latin_names() {
        assert_ne!(make_id("Steam", "黑神话：悟空"), make_id("Steam", "原神"));
        assert_ne!(make_id("Steam", "Ведьмак"), "steam");
        assert_eq!(make_id("Steam", "Ведьмак"), make_id("Steam", "Ведьмак"));
    }

    #[test]
    fn downloading_steam_games_are_not_installed() {
        let acf = |flags: &str| format!("\"AppState\" {{ \"appid\" \"1\" \"name\" \"X\" \"installdir\" \"X\" \"StateFlags\" \"{flags}\" }}");
        assert!(parse_steam_manifest(&acf("4")).unwrap().is_installed());
        assert!(!parse_steam_manifest(&acf("1026")).unwrap().is_installed());
        assert!(!parse_steam_manifest(&acf("2")).unwrap().is_installed());
        assert!(parse_steam_manifest("\"AppState\" { \"appid\" \"1\" \"name\" \"X\" \"installdir\" \"X\" }").unwrap().is_installed());
    }

    #[test]
    fn launchers_and_publishers() {
        assert!(is_not_a_game("Rockstar Games Launcher"));
        assert!(is_not_a_game("Rockstar Games Social Club"));
        assert!(!is_not_a_game("Grand Theft Auto V Enhanced"));
        assert_eq!(store_for_publisher("Rockstar Games"), Some("Rockstar"));
        assert_eq!(store_for_publisher("Blizzard Entertainment"), Some("Battle.net"));
        assert_eq!(store_for_publisher("Microsoft Corporation"), None);
        assert_eq!(normalize("Baldur's Gate 3"), normalize("BaldursGate3"));
        assert_eq!(name_from_folder("Sea.Power.Naval.Combat.v2025.12.05"), "Sea Power Naval Combat v2025 12 05");
        assert_eq!(name_from_folder("Dirt Town 2.0"), "Dirt Town 2.0");
    }

    #[test]
    fn names_ids_and_order() {
        assert_eq!(name_from_folder("Project_Zomboid"), "Project Zomboid");
        assert_eq!(make_id("Steam", "Baldur's Gate 3"), "steam-baldur-s-gate-3");
        let mk = |n: &str, t: i64| FoundGame { id: n.into(), name: n.into(), store: "Steam".into(), exe: "".into(), install_dir: "".into(), last_played: t };
        let mut v = vec![mk("b", 0), mk("a", 0), mk("z", 50)];
        sort_games(&mut v);
        assert_eq!(v.iter().map(|g| g.name.as_str()).collect::<Vec<_>>(), ["z", "a", "b"]);
    }
}
