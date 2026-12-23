//! Finding installed games: parsers for Steam's and Epic's own files, and the rules that
//! decide which folders are games and which .exe starts them. Pure functions on text and
//! file lists, so they are tested everywhere; the Windows crate does the actual disk scan.

use serde::{Deserialize, Serialize};

/// One installed game found on this PC.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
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
    /// Store URI that starts the game through its launcher ("" if there is none).
    #[serde(default)]
    pub launch_uri: String,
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
    /// Steam's own figure for the game's size on disk, in bytes.
    pub size_on_disk: Option<u64>,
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
        size_on_disk: state.get_text("SizeOnDisk").and_then(|s| s.trim().parse().ok()),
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

// ---------- Starting a game ----------

/// What to run to start a game.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LaunchTarget {
    /// Open this store URI; the launcher starts the game.
    Uri(String),
    /// Start this .exe (path relative to `dir`) with `dir` as its working folder.
    Exe { dir: String, exe: String },
}

/// "steam://rungameid/<appid>"; None unless the appid is plain digits.
pub fn steam_uri(appid: &str) -> Option<String> {
    (!appid.is_empty() && appid.len() <= 12 && appid.bytes().all(|b| b.is_ascii_digit())).then(|| format!("steam://rungameid/{appid}"))
}

/// Epic's launch URI, "namespace:catalogItemId:appName"; None if any part is missing or odd.
pub fn epic_uri(namespace: &str, item: &str, app: &str) -> Option<String> {
    let ok = |s: &str| !s.is_empty() && s.len() <= 128 && s.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-' | b'.'));
    (ok(namespace) && ok(item) && ok(app)).then(|| format!("com.epicgames.launcher://apps/{namespace}%3A{item}%3A{app}?action=launch&silent=true"))
}

/// A URI is only opened if it has exactly the shape this scanner produces.
pub fn is_safe_launch_uri(uri: &str) -> bool {
    if let Some(id) = uri.strip_prefix("steam://rungameid/") {
        return steam_uri(id).as_deref() == Some(uri);
    }
    if let Some(rest) = uri.strip_prefix("com.epicgames.launcher://apps/") {
        let Some(path) = rest.strip_suffix("?action=launch&silent=true") else { return false };
        let parts: Vec<&str> = path.split("%3A").collect();
        return parts.len() == 3 && epic_uri(parts[0], parts[1], parts[2]).as_deref() == Some(uri);
    }
    false
}

/// An exe name that stays inside the game folder: relative, no "..", ends in .exe.
pub fn is_safe_exe_rel(exe: &str) -> bool {
    // Not trimmed: the value that is checked is the value that is used.
    let e = exe;
    !e.is_empty()
        && e.len() <= 240
        && e.to_ascii_lowercase().ends_with(".exe")
        && !e.contains(':')
        && !e.starts_with(['/', '\\'])
        && !e.chars().any(|c| c.is_control() || matches!(c, '<' | '>' | '"' | '|' | '?' | '*'))
        && !e.split(['/', '\\']).any(plain_name_is_odd)
}

/// A path part Windows reads differently from how it looks: empty, `.`, `..`, a trailing dot or space (Windows
/// drops them), or a device name such as CON or NUL (with or without an extension).
pub fn plain_name_is_odd(part: &str) -> bool {
    const DEVICES: [&str; 22] = ["con", "prn", "aux", "nul", "com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9", "lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9"];
    let stem = part.split('.').next().unwrap_or("").trim_end().to_ascii_lowercase();
    part.is_empty() || part == "." || part == ".." || part.ends_with('.') || part.ends_with(' ') || DEVICES.contains(&stem.as_str())
}

/// How to start `game`: its launcher URI when it has a valid one, else its exe from its own folder.
pub fn launch_target(game: &FoundGame) -> Option<LaunchTarget> {
    // A URI that fails the check is never opened; fall through to the exe.
    if !game.launch_uri.is_empty() && is_safe_launch_uri(&game.launch_uri) {
        return Some(LaunchTarget::Uri(game.launch_uri.clone()));
    }
    (!game.install_dir.trim().is_empty() && is_safe_exe_rel(&game.exe)).then(|| LaunchTarget::Exe { dir: game.install_dir.clone(), exe: game.exe.trim().to_string() })
}

/// The scanned game with this id; the only way the frontend can name something to start.
pub fn find_game<'a>(list: &'a [FoundGame], id: &str) -> Option<&'a FoundGame> {
    list.iter().find(|g| g.id == id)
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
    let field = |k: &str| v.get(k).and_then(|x| x.as_str()).unwrap_or("");
    let launch_uri = epic_uri(field("CatalogNamespace"), field("CatalogItemId"), field("AppName")).unwrap_or_default();
    Some(FoundGame { id: make_id("Epic", &name), name, store: "Epic".into(), exe: exe_name, install_dir: dir, last_played: 0, launch_uri })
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
    fn steam_manifest_gives_the_size_on_disk_when_it_is_a_number() {
        let m = |size: &str| format!("\"AppState\"\n{{\n\"appid\" \"7\"\n\"name\" \"G\"\n\"installdir\" \"G\"\n\"SizeOnDisk\" \"{size}\"\n}}");
        assert_eq!(parse_steam_manifest(&m("53687091200")).unwrap().size_on_disk, Some(53_687_091_200));
        assert_eq!(parse_steam_manifest(&m("big")).unwrap().size_on_disk, None);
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
        let tool = |appid: &str, name: &str| SteamApp { appid: appid.into(), name: name.into(), installdir: "x".into(), last_played: 0, state_flags: None, size_on_disk: None };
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

    fn game(uri: &str, dir: &str, exe: &str) -> FoundGame {
        FoundGame { id: "g".into(), name: "G".into(), store: "Steam".into(), exe: exe.into(), install_dir: dir.into(), last_played: 0, launch_uri: uri.into() }
    }

    #[test]
    fn steam_uri_needs_a_numeric_appid() {
        assert_eq!(steam_uri("1086940").as_deref(), Some("steam://rungameid/1086940"));
        for bad in ["", "12a", "1 2", "1086940&x", "../1", "1234567890123"] {
            assert!(steam_uri(bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn epic_manifest_gives_a_launch_uri() {
        let item = r#"{"DisplayName":"Fortnite","InstallLocation":"D:\\Epic\\Fortnite","LaunchExecutable":"a\\b.exe","CatalogNamespace":"fn","CatalogItemId":"4fe75bbc5a674f4f9b356b5c90567da5","AppName":"Fortnite"}"#;
        let g = parse_epic_item(item).unwrap();
        assert_eq!(g.launch_uri, "com.epicgames.launcher://apps/fn%3A4fe75bbc5a674f4f9b356b5c90567da5%3AFortnite?action=launch&silent=true");
        assert!(is_safe_launch_uri(&g.launch_uri));
        // Missing or odd ids: no URI, the exe is used instead.
        let none = r#"{"DisplayName":"A","InstallLocation":"D:\\x","LaunchExecutable":"a.exe"}"#;
        assert_eq!(parse_epic_item(none).unwrap().launch_uri, "");
        assert!(epic_uri("fn", "it/em", "App").is_none());
        assert!(epic_uri("fn", "item", "A%3AB").is_none());
    }

    #[test]
    fn only_the_scanner_s_uri_shapes_are_safe() {
        assert!(is_safe_launch_uri("steam://rungameid/730"));
        for bad in [
            "",
            "steam://rungameid/",
            "steam://rungameid/730 --evil",
            "steam://run/730",
            "steam://rungameid/730/extra",
            "https://example.com",
            "file:///C:/Windows/System32/calc.exe",
            "C:\\Windows\\System32\\calc.exe",
            "com.epicgames.launcher://apps/a%3Ab?action=launch&silent=true",
            "com.epicgames.launcher://apps/a%3Ab%3Ac?action=launch&silent=true&x=1",
            "com.epicgames.launcher://apps/a%3Ab%3Ac",
            "javascript:alert(1)",
        ] {
            assert!(!is_safe_launch_uri(bad), "{bad}");
        }
    }

    #[test]
    fn launch_prefers_the_store_uri_then_the_exe() {
        let t = launch_target(&game("steam://rungameid/730", "D:\\Steam\\cs", "bin\\cs.exe"));
        assert_eq!(t, Some(LaunchTarget::Uri("steam://rungameid/730".into())));
        let t = launch_target(&game("", "D:\\Games\\X", "x.exe"));
        assert_eq!(t, Some(LaunchTarget::Exe { dir: "D:\\Games\\X".into(), exe: "x.exe".into() }));
        // A URI that fails the check is dropped, the exe still works.
        let t = launch_target(&game("https://evil.example", "D:\\Games\\X", "x.exe"));
        assert_eq!(t, Some(LaunchTarget::Exe { dir: "D:\\Games\\X".into(), exe: "x.exe".into() }));
    }

    #[test]
    fn launch_refuses_exes_outside_the_game_folder() {
        for exe in ["", "..\\evil.exe", "a\\..\\..\\evil.exe", "C:\\Windows\\cmd.exe", "\\\\server\\share\\a.exe", "/a.exe", "notexe.txt", "a.exe:stream"] {
            assert!(launch_target(&game("", "D:\\G", exe)).is_none(), "{exe}");
        }
        assert!(launch_target(&game("", "", "x.exe")).is_none());
        assert!(launch_target(&game("", "D:\\G", "sub\\x.EXE")).is_some());
    }

    #[test]
    fn games_are_found_by_scanned_id_only() {
        let list = vec![game("", "D:\\G", "x.exe")];
        assert!(find_game(&list, "g").is_some());
        assert!(find_game(&list, "D:\\G\\x.exe").is_none());
    }

    #[test]
    fn old_saved_games_without_a_launch_uri_still_load() {
        let g: FoundGame = serde_json::from_str(r#"{"id":"a","name":"A","store":"Steam","exe":"a.exe","installDir":"D:\\A","lastPlayed":0}"#).unwrap();
        assert_eq!(g.launch_uri, "");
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
        let mk = |n: &str, t: i64| FoundGame { id: n.into(), name: n.into(), store: "Steam".into(), exe: "".into(), install_dir: "".into(), last_played: t, launch_uri: String::new() };
        let mut v = vec![mk("b", 0), mk("a", 0), mk("z", 50)];
        sort_games(&mut v);
        assert_eq!(v.iter().map(|g| g.name.as_str()).collect::<Vec<_>>(), ["z", "a", "b"]);
    }
}
