//! Where a game keeps its saves, from the Ludusavi manifest (data from PCGamingWiki).
//!
//! The manifest is a YAML file of about 18 MB that Lathe downloads at run time (never
//! bundled, see `approved-features.md`). This module only reads it: it finds the entry for
//! an installed game and turns that entry's Windows file paths into real folders on this PC.
//! It never touches the network and never writes anything.
//!
//! Only file entries tagged `save` and allowed on Windows are used. Registry entries are
//! ignored (a save backup copies files). Paths that still hold a placeholder this PC cannot
//! fill in (`<root>`, `<game>`) are dropped, never guessed.

use crate::games::FoundGame;
use serde::Deserialize;
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};

#[derive(Deserialize, Default)]
struct When {
    #[serde(default)]
    os: Option<String>,
    #[serde(default)]
    store: Option<String>,
}

#[derive(Deserialize, Default)]
struct FileEntry {
    #[serde(default)]
    tags: Vec<String>,
    #[serde(default)]
    when: Vec<When>,
}

#[derive(Deserialize, Default)]
struct Steam {
    #[serde(default)]
    id: Option<u64>,
}

#[derive(Deserialize, Default)]
struct Game {
    #[serde(default)]
    files: BTreeMap<String, FileEntry>,
    #[serde(default, rename = "installDir")]
    install_dir: BTreeMap<String, serde::de::IgnoredAny>,
    #[serde(default)]
    steam: Steam,
}

/// The parsed manifest with two lookups: by Steam id and by simplified name.
pub struct Manifest {
    games: BTreeMap<String, Game>,
    by_steam: HashMap<u64, String>,
    /// `None` marks a simplified name that more than one game shares: it matches nothing.
    by_name: HashMap<String, Option<String>>,
}

/// A real list names thousands of games. Anything smaller is an empty, cut-off or wrong download, and must never
/// replace a good list.
pub const MIN_GAMES: usize = 1000;

/// Lower-case letters and digits only, so "Baldur's Gate 3" and "baldurs-gate-3" meet.
fn simple(name: &str) -> String {
    name.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
}

/// The Steam app id of an installed game, if it has one (read from its launch address).
pub fn steam_id(g: &FoundGame) -> Option<u64> {
    g.launch_uri.strip_prefix("steam://rungameid/")?.parse().ok()
}

/// Folders of this PC that placeholders stand for. The caller fills these from Windows; nothing
/// here reads the environment, so the logic is the same in tests.
#[derive(Clone, Debug, Default)]
pub struct Env {
    pub home: PathBuf,
    pub win_documents: PathBuf,
    pub win_app_data: PathBuf,
    pub win_local_app_data: PathBuf,
    pub win_local_app_data_low: PathBuf,
    pub win_public: PathBuf,
    pub win_program_data: PathBuf,
    pub win_dir: PathBuf,
    pub user_name: String,
}

impl Manifest {
    pub fn parse(yaml: &str) -> Result<Manifest, String> {
        Self::parse_with_floor(yaml, MIN_GAMES)
    }

    /// Like `parse`, with the smallest acceptable number of games given (tests use small lists).
    pub fn parse_with_floor(yaml: &str, min_games: usize) -> Result<Manifest, String> {
        let games: BTreeMap<String, Game> = serde_yaml_ng::from_str(yaml).map_err(|e| format!("The save-location list could not be read: {e}"))?;
        let mut by_steam = HashMap::new();
        let mut by_name: HashMap<String, Option<String>> = HashMap::new();
        for (name, g) in &games {
            if let Some(id) = g.steam.id {
                by_steam.entry(id).or_insert_with(|| name.clone());
            }
            let mut keys = vec![simple(name)];
            keys.extend(g.install_dir.keys().map(|d| simple(d)));
            keys.sort();
            keys.dedup();
            for k in keys {
                match by_name.get(&k) {
                    None => {
                        by_name.insert(k, Some(name.clone()));
                    }
                    Some(Some(other)) if other != name => {
                        by_name.insert(k, None);
                    }
                    _ => {}
                }
            }
        }
        if games.len() < min_games {
            return Err(format!("The save-location list has only {} games, so it looks cut off and was not used.", games.len()));
        }
        Ok(Manifest { games, by_steam, by_name })
    }

    pub fn len(&self) -> usize {
        self.games.len()
    }
    pub fn is_empty(&self) -> bool {
        self.games.is_empty()
    }

    /// The manifest's name for an installed game: by Steam id when it has one, otherwise by name.
    /// A name that is too short or empty after simplifying never matches (too easy to hit by chance).
    pub fn find(&self, g: &FoundGame) -> Option<&str> {
        if let Some(name) = steam_id(g).and_then(|id| self.by_steam.get(&id)) {
            return Some(name);
        }
        let key = simple(&g.name);
        if key.len() < 4 {
            return None;
        }
        self.by_name.get(&key).and_then(|n| n.as_deref())
    }

    /// Existing save folders and files for an installed game on this PC, most specific only
    /// (a folder inside another found folder is dropped). Empty when the game is not in the manifest.
    pub fn locate(&self, g: &FoundGame, env: &Env) -> Vec<PathBuf> {
        self.locate_inner(g, env, false)
    }

    /// Like [`locate`](Self::locate), but a plain path (no `*` or `?`) is returned even if it is gone.
    /// A restore needs this: the save folder may be missing because the game lost it. A path with a
    /// wildcard can only be found where something exists.
    pub fn locate_for_restore(&self, g: &FoundGame, env: &Env) -> Vec<PathBuf> {
        self.locate_inner(g, env, true)
    }

    fn locate_inner(&self, g: &FoundGame, env: &Env, keep_missing: bool) -> Vec<PathBuf> {
        let Some(entry) = self.find(g).and_then(|n| self.games.get(n)) else { return vec![] };
        let store = store_key(&g.store);
        let steam = steam_id(g).or(entry.steam.id).map(|i| i.to_string());
        let base = g.install_dir.trim();
        let dir = |p: &Path| p.to_string_lossy().replace('\\', "/");
        let vars: Vec<(&str, Option<String>)> = vec![
            ("base", (!base.is_empty()).then(|| base.replace('\\', "/"))),
            ("home", Some(dir(&env.home))),
            ("winDocuments", Some(dir(&env.win_documents))),
            ("winAppData", Some(dir(&env.win_app_data))),
            ("winLocalAppData", Some(dir(&env.win_local_app_data))),
            ("winLocalAppDataLow", Some(dir(&env.win_local_app_data_low))),
            ("winPublic", Some(dir(&env.win_public))),
            ("winProgramData", Some(dir(&env.win_program_data))),
            ("osUserName", (!env.user_name.is_empty()).then(|| env.user_name.clone())),
            ("storeGameId", steam),
            // The store's user id is a folder name we cannot know in advance; a wildcard finds it.
            ("storeUserId", Some("*".into())),
        ];
        let mut found: Vec<PathBuf> = Vec::new();
        for (template, f) in &entry.files {
            if !f.tags.iter().any(|t| t == "save") || !allowed_on_windows(&f.when, &store) {
                continue;
            }
            let Some(path) = expand(template, &vars) else { continue };
            if path.split('/').any(|s| s == "..") {
                continue;
            }
            for hit in glob(&path, keep_missing) {
                if !found.contains(&hit) {
                    found.push(hit);
                }
            }
        }
        found.retain(|p| !is_too_broad(p, env, base));
        found.sort();
        let all = found.clone();
        found.retain(|p| !all.iter().any(|o| o != p && p.starts_with(o)));
        found
    }
}

fn norm(p: &Path) -> String {
    p.to_string_lossy().replace('\\', "/").trim_end_matches('/').to_lowercase()
}

/// A folder that is never a game's save folder, whatever the list says: a broken entry or a bad placeholder
/// must not make Lathe back up, or later restore over, a whole profile. Refused: the user's folder, Documents,
/// the AppData roots, ProgramData, Public, the Windows folder and everything in it, a drive root, the game's own
/// install folder, and any folder that holds one of these.
fn is_too_broad(p: &Path, env: &Env, base: &str) -> bool {
    let n = norm(p);
    if n.is_empty() || p.parent().is_none() || n.ends_with(':') {
        return true;
    }
    let roots = [&env.home, &env.win_documents, &env.win_app_data, &env.win_local_app_data, &env.win_local_app_data_low, &env.win_public, &env.win_program_data, &env.win_dir];
    for r in roots {
        let r = norm(r);
        if r.is_empty() {
            continue;
        }
        if n == r || r.starts_with(&format!("{n}/")) {
            return true;
        }
    }
    let win = norm(&env.win_dir);
    if !win.is_empty() && n.starts_with(&format!("{win}/")) {
        return true;
    }
    !base.trim().is_empty() && n == norm(Path::new(base.trim()))
}

/// The manifest's name for a store: "steam", "epic", "gog", "microsoft" (Xbox), else "" (no match).
fn store_key(store: &str) -> String {
    match store.to_ascii_lowercase().as_str() {
        "steam" => "steam".into(),
        "epic" => "epic".into(),
        "gog" => "gog".into(),
        "xbox" | "microsoft" => "microsoft".into(),
        other => other.into(),
    }
}

/// With no `when` an entry applies everywhere. Otherwise one `when` must allow Windows and this store.
fn allowed_on_windows(when: &[When], store: &str) -> bool {
    when.is_empty() || when.iter().any(|w| w.os.as_deref().map_or(true, |o| o == "windows") && w.store.as_deref().map_or(true, |s| s == store))
}

/// Fills `<name>` placeholders. `None` if any is unknown or has no value on this PC.
fn expand(template: &str, vars: &[(&str, Option<String>)]) -> Option<String> {
    let mut out = String::new();
    let mut rest = template;
    while let Some(i) = rest.find('<') {
        out.push_str(&rest[..i]);
        let tail = &rest[i + 1..];
        let end = tail.find('>')?;
        let name = &tail[..end];
        let value = vars.iter().find(|(n, _)| *n == name)?.1.as_ref()?;
        out.push_str(value);
        rest = &tail[end + 1..];
    }
    out.push_str(rest);
    Some(out)
}

const MAX_HITS: usize = 200;

/// A `/`-separated path where any part may hold `*` or `?`. Only paths that exist are returned.
fn glob(path: &str, keep_missing: bool) -> Vec<PathBuf> {
    let parts: Vec<&str> = path.split('/').collect();
    let first_wild = parts.iter().position(|p| p.contains(['*', '?'])).unwrap_or(parts.len());
    // Before the first wildcard the path is fixed (a Windows drive like "C:" keeps its slash).
    let mut prefix = parts[..first_wild].join("/");
    if first_wild == 1 && parts[0].ends_with(':') {
        prefix.push('/');
    }
    let mut paths = vec![PathBuf::from(if prefix.is_empty() { "/".to_string() } else { prefix })];
    for part in &parts[first_wild..] {
        let mut next = Vec::new();
        for p in &paths {
            let Ok(rd) = std::fs::read_dir(p) else { continue };
            for e in rd.flatten() {
                if matches(part, &e.file_name().to_string_lossy()) {
                    next.push(e.path());
                    if next.len() > MAX_HITS {
                        return vec![];
                    }
                }
            }
        }
        paths = next;
    }
    if !(keep_missing && first_wild == parts.len()) {
        paths.retain(|p| std::fs::symlink_metadata(p).is_ok());
    }
    paths
}

/// `*` any run of characters, `?` one character, everything else literally, ignoring case.
fn matches(pattern: &str, name: &str) -> bool {
    fn go(p: &[char], n: &[char]) -> bool {
        match p.split_first() {
            None => n.is_empty(),
            Some(('*', rest)) => (0..=n.len()).any(|i| go(rest, &n[i..])),
            Some(('?', rest)) => !n.is_empty() && go(rest, &n[1..]),
            Some((c, rest)) => n.first().is_some_and(|x| x.to_lowercase().eq(c.to_lowercase())) && go(rest, &n[1..]),
        }
    }
    go(&pattern.chars().collect::<Vec<_>>(), &name.chars().collect::<Vec<_>>())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::sync::atomic::{AtomicU32, Ordering};

    static N: AtomicU32 = AtomicU32::new(0);

    const YAML: &str = r#"
---
"Hades":
  files:
    "<winDocuments>/Saved Games/Hades":
      tags: [config, save]
      when:
        - os: windows
    "<home>/Library/Application Support/Supergiant Games/Hades":
      tags: [save]
      when:
        - os: mac
    "<winLocalAppData>/Packages/Hades_x/SystemAppData/wgs":
      tags: [save]
      when:
        - os: windows
          store: microsoft
  installDir:
    Hades: {}
  steam:
    id: 1145360
"Some Game":
  files:
    "<base>/saves":
      tags: [save]
    "<base>/settings.ini":
      tags: [config]
    "<winAppData>/SomeGame/<storeUserId>/profile":
      tags: [save]
      when:
        - os: windows
          store: steam
    "<root>/other":
      tags: [save]
    "<winAppData>/../escape":
      tags: [save]
  installDir:
    SomeGame: {}
  steam:
    id: 42
"Tiny":
  files:
    "<base>/s":
      tags: [save]
"#;

    fn game(name: &str, store: &str, uri: &str, dir: &str) -> FoundGame {
        FoundGame { id: name.into(), name: name.into(), store: store.into(), exe: String::new(), install_dir: dir.into(), last_played: 0, launch_uri: uri.into() }
    }

    struct Tree(PathBuf);
    impl Tree {
        fn new() -> Tree {
            let root = std::env::temp_dir().join(format!("pcopti-manifest-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
            fs::create_dir_all(&root).unwrap();
            Tree(root)
        }
        fn mk(&self, rel: &str) -> PathBuf {
            let p = self.0.join(rel);
            fs::create_dir_all(&p).unwrap();
            p
        }
        fn env(&self) -> Env {
            Env {
                home: self.0.join("home"),
                win_documents: self.0.join("home/Documents"),
                win_app_data: self.0.join("home/AppData/Roaming"),
                win_local_app_data: self.0.join("home/AppData/Local"),
                win_local_app_data_low: self.0.join("home/AppData/LocalLow"),
                win_public: self.0.join("public"),
                win_program_data: self.0.join("pd"),
                win_dir: self.0.join("win"),
                user_name: "someone".into(),
            }
        }
    }
    impl Drop for Tree {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn finds_a_game_by_steam_id_then_by_name() {
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        assert_eq!(m.len(), 3);
        assert_eq!(m.find(&game("Whatever it is called", "Steam", "steam://rungameid/1145360", "")), Some("Hades"));
        assert_eq!(m.find(&game("HADES", "Epic", "", "")), Some("Hades"));
        assert_eq!(m.find(&game("Some-Game", "GOG", "", "")), Some("Some Game"));
        assert_eq!(m.find(&game("Unknown Thing", "Steam", "", "")), None);
        assert_eq!(m.find(&game("Tin", "Steam", "", "")), None, "very short names are never matched by name");
    }

    #[test]
    fn a_restore_can_name_a_plain_save_folder_the_game_lost() {
        let t = Tree::new();
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        let g = game("Hades", "Steam", "steam://rungameid/1145360", "");
        assert!(m.locate(&g, &t.env()).is_empty(), "a plain locate only reports what exists");
        assert_eq!(m.locate_for_restore(&g, &t.env()), vec![t.0.join("home/Documents").join("Saved Games/Hades")]);
    }

    #[test]
    fn only_existing_windows_save_folders_are_returned() {
        let t = Tree::new();
        let docs = t.mk("home/Documents/Saved Games/Hades");
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        let g = game("Hades", "Steam", "steam://rungameid/1145360", "");
        assert_eq!(m.locate(&g, &t.env()), vec![docs], "the Mac path and the Microsoft Store path do not exist or apply");
        let none = Tree::new();
        assert!(m.locate(&g, &none.env()).is_empty(), "nothing on this PC, nothing returned");
    }

    #[test]
    fn a_restore_still_knows_a_save_folder_the_game_lost() {
        let t = Tree::new();
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        let g = game("Hades", "Steam", "steam://rungameid/1145360", "");
        assert!(m.locate(&g, &t.env()).is_empty());
        assert_eq!(m.locate_for_restore(&g, &t.env()), vec![t.0.join("home/Documents").join("Saved Games/Hades")]);
        // A path with a wildcard cannot be named while nothing exists there.
        let some = game("Some Game", "Steam", "steam://rungameid/42", t.0.join("gone").to_str().unwrap());
        assert!(m.locate_for_restore(&some, &t.env()).iter().all(|p| !p.to_string_lossy().contains('*')));
    }

    #[test]
    fn the_store_condition_is_respected() {
        let t = Tree::new();
        let ms = t.mk("home/AppData/Local/Packages/Hades_x/SystemAppData/wgs");
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        assert_eq!(m.locate(&game("Hades", "Xbox", "", ""), &t.env()), vec![ms], "the Microsoft entry applies to Xbox games");
        assert!(m.locate(&game("Hades", "Steam", "steam://rungameid/1145360", ""), &t.env()).is_empty());
    }

    #[test]
    fn base_and_the_store_user_wildcard_fill_in_and_other_tags_are_left_out() {
        let t = Tree::new();
        let install = t.mk("steam/common/SomeGame");
        let saves = t.mk("steam/common/SomeGame/saves");
        let _settings = t.mk("steam/common/SomeGame/settings.ini");
        let profile = t.mk("home/AppData/Roaming/SomeGame/76561198000000000/profile");
        t.mk("home/AppData/Roaming/SomeGame/other/profile");
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        let mut g = game("Some Game", "Steam", "steam://rungameid/42", install.to_str().unwrap());
        let mut got = m.locate(&g, &t.env());
        got.sort();
        let mut want = vec![saves, profile.clone(), t.0.join("home/AppData/Roaming/SomeGame/other/profile")];
        // The wildcard also matches the "other" folder: both are returned, as Ludusavi does.
        want.sort();
        assert_eq!(got, want);
        // A GOG copy: the Steam-only entry does not apply.
        g.store = "GOG".into();
        g.launch_uri = String::new();
        assert!(!m.locate(&g, &t.env()).contains(&profile));
    }

    #[test]
    fn paths_with_unfilled_placeholders_or_dotdot_are_dropped() {
        let t = Tree::new();
        t.mk("home/AppData/escape");
        let install = t.mk("steam/common/SomeGame");
        let m = Manifest::parse_with_floor(YAML, 1).unwrap();
        let g = game("Some Game", "Steam", "steam://rungameid/42", install.to_str().unwrap());
        assert!(m.locate(&g, &t.env()).is_empty(), "<root> has no value and '..' is never followed");
        // Without an install folder, <base> has no value either.
        let no_dir = game("Some Game", "Steam", "steam://rungameid/42", "");
        assert!(m.locate(&no_dir, &t.env()).is_empty());
    }

    #[test]
    fn the_windows_folder_is_never_a_save_location() {
        let t = Tree::new();
        t.mk("win/x");
        let m = Manifest::parse_with_floor("---\nGame One:\n  files:\n    \"<winDir>/x\":\n      tags: [save]\n  steam:\n    id: 5\n", 1).unwrap();
        assert!(m.locate(&game("Game One", "Steam", "steam://rungameid/5", ""), &t.env()).is_empty());
    }

    #[test]
    fn a_folder_inside_another_found_folder_is_dropped() {
        let t = Tree::new();
        let outer = t.mk("home/Documents/Saved Games/Hades");
        t.mk("home/Documents/Saved Games/Hades/Profile1");
        let m = Manifest::parse_with_floor(&YAML.replace("<winLocalAppData>/Packages/Hades_x/SystemAppData/wgs", "<winDocuments>/Saved Games/Hades/Profile1"), 1).unwrap();
        assert_eq!(m.locate(&game("Hades", "Steam", "steam://rungameid/1145360", ""), &t.env()), vec![outer]);
    }

    #[test]
    fn glob_matching_is_case_blind_and_supports_star_and_question() {
        assert!(matches("Save*", "SAVE_001.dat"));
        assert!(matches("slot?.sav", "slot3.sav"));
        assert!(!matches("slot?.sav", "slot33.sav"));
        assert!(matches("*", ""));
        assert!(!matches("a*b", "acd"));
    }

    #[test]
    fn a_broken_or_wrong_list_is_an_error_not_an_empty_manifest() {
        assert!(Manifest::parse_with_floor("{{{ not yaml", 1).is_err());
        assert!(Manifest::parse_with_floor("- a\n- b", 1).is_err());
        assert_eq!(Manifest::parse_with_floor("---\n{}", 0).unwrap().len(), 0);
    }

    #[test]
    fn unknown_fields_in_the_manifest_do_not_break_reading() {
        let m = Manifest::parse_with_floor("---\nGame One:\n  cloud:\n    steam: true\n  launch:\n    x: [{when: [{os: windows}]}]\n  newField: 1\n  steam:\n    id: 7\n", 1).unwrap();
        assert_eq!(m.len(), 1);
    }

    #[test]
    fn a_list_under_the_floor_is_refused_so_a_cut_off_download_cannot_replace_a_good_one() {
        assert!(Manifest::parse(YAML).is_err(), "three games is not a real list");
        assert!(Manifest::parse("---\n{}").is_err());
        let mut big = String::from("---\n");
        for i in 0..MIN_GAMES {
            big.push_str(&format!("\"Game {i}\":\n  files:\n    \"<base>/s\":\n      tags: [save]\n"));
        }
        assert_eq!(Manifest::parse(&big).unwrap().len(), MIN_GAMES);
    }

    #[test]
    fn two_games_that_simplify_to_the_same_name_match_by_steam_id_only() {
        let y = "---\n\"Dead Cells\":\n  steam:\n    id: 1\n\"Dead-Cells\":\n  steam:\n    id: 2\n\"Solo Game\":\n  steam:\n    id: 3\n";
        let m = Manifest::parse_with_floor(y, 1).unwrap();
        assert_eq!(m.find(&game("Dead Cells", "GOG", "", "")), None, "ambiguous by name: no match");
        assert_eq!(m.find(&game("Anything", "Steam", "steam://rungameid/2", "")), Some("Dead-Cells"));
        assert_eq!(m.find(&game("Solo Game", "GOG", "", "")), Some("Solo Game"));
    }

    #[test]
    fn broad_folders_are_never_returned_as_save_folders() {
        let t = Tree::new();
        let env = t.env();
        let install = t.mk("steam/common/SomeGame");
        for rel in ["home", "home/Documents", "home/AppData/Roaming", "home/AppData/Local", "home/AppData/LocalLow", "public", "pd", "win", "win/System32", "win/Fonts/x"] {
            t.mk(rel);
        }
        for (template, why) in [
            ("<home>", "user folder"),
            ("<winDocuments>", "Documents"),
            ("<winAppData>", "AppData Roaming"),
            ("<winLocalAppData>", "AppData Local"),
            ("<winLocalAppDataLow>", "AppData LocalLow"),
            ("<winProgramData>", "ProgramData"),
            ("<winPublic>", "Public"),
            ("<winDir>", "Windows folder"),
            ("<winDir>/System32", "inside the Windows folder"),
            ("<base>", "the install folder"),
            ("<home>/..", "a parent"),
        ] {
            let y = format!("---\n\"Some Game\":\n  files:\n    \"{template}\":\n      tags: [save]\n  steam:\n    id: 42\n");
            let m = Manifest::parse_with_floor(&y, 1).unwrap();
            let g = game("Some Game", "Steam", "steam://rungameid/42", install.to_str().unwrap());
            assert!(m.locate(&g, &env).is_empty(), "{why} must be refused");
        }
        // A folder that holds Documents (the user's home's parent) is refused too; a game folder inside Documents is fine.
        let y = "---\n\"Some Game\":\n  files:\n    \"<winDocuments>/My Games/Some Game\":\n      tags: [save]\n  steam:\n    id: 42\n";
        let ok = t.mk("home/Documents/My Games/Some Game");
        let m = Manifest::parse_with_floor(y, 1).unwrap();
        assert_eq!(m.locate(&game("Some Game", "Steam", "steam://rungameid/42", ""), &env), vec![ok]);
        let parent = "---\n\"Some Game\":\n  files:\n    \"<home>/..\":\n      tags: [save]\n  steam:\n    id: 42\n";
        let _ = parent;
        assert!(is_too_broad(&t.0, &env, ""), "a folder that holds the user's profile is refused");
        assert!(is_too_broad(Path::new("/"), &env, ""));
        assert!(is_too_broad(Path::new("C:/"), &env, ""));
    }
}
