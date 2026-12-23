//! Command and path safety audit. Every command that takes text from the screen must accept only what the screen
//! could have produced. These tests feed the validators the inputs an attacker (or a damaged file) would use:
//! traversal, UNC and device paths, alternate data streams, Windows name tricks and very long paths.
//! The Windows-only parts (symlinks, junctions) are covered in pcopti-win; the full list is in
//! /mnt/project-files/lathe/command-audit.md.

use crate::games::{is_safe_exe_rel, is_safe_launch_uri, plain_name_is_odd};
use crate::updates::is_safe_tag;
use crate::upscalers::safe_dir_name;
use std::path::{Path, PathBuf};

fn repo() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

#[test]
fn exe_names_stay_inside_the_game_folder() {
    for ok in ["game.exe", "bin/game.exe", r"Binaries\Win64\Game-Win64-Shipping.exe", "GAME.EXE", "a b/c d.exe"] {
        assert!(is_safe_exe_rel(ok), "{ok}");
    }
    let long = format!("{}/game.exe", "a".repeat(300));
    let bad = [
        r"..\evil.exe", "../evil.exe", r"a\..\..\evil.exe", r"\\server\share\evil.exe", r"\\?\C:\evil.exe", r"\\.\PhysicalDrive0", r"C:\Windows\cmd.exe",
        "/etc/x.exe", r"\x.exe", "game.exe:stream", "game.exe::$DATA", "game.exe.", "game.exe ", "bin./game.exe", "bin /game.exe", "con.exe", "bin/NUL.exe", "bin/com1.exe", "lpt9.exe",
        "a\0b.exe", "a\nb.exe", "a|b.exe", "a?b.exe", "a*b.exe", "a<b>.exe", "\"a\".exe", "", "   ", ".exe.txt", "game.exe/", "bin//game.exe", "./game.exe", "game.dll", long.as_str(),
    ];
    for b in bad {
        assert!(!is_safe_exe_rel(b), "{b:?} must be refused");
    }
}

#[test]
fn odd_path_parts_are_recognised() {
    for odd in ["", ".", "..", "x.", "x ", "CON", "con.txt", "Aux.log", "COM3", "lpt1.x", "nul "] {
        assert!(plain_name_is_odd(odd), "{odd:?}");
    }
    for plain in ["Game", "console", "com10", "aux2", "a.b", "con-x"] {
        assert!(!plain_name_is_odd(plain), "{plain:?}");
    }
}

#[test]
fn launcher_addresses_are_rebuilt_not_trusted() {
    for ok in ["steam://rungameid/12345"] {
        assert!(is_safe_launch_uri(ok), "{ok}");
    }
    for bad in [
        "steam://rungameid/12345 & calc", "steam://rungameid/1;2", "steam://rungameid/../x", "steam://rungameid/", "steam://run/12345", "steam://rungameid/12345/extra",
        "http://example.com", "file:///C:/Windows/System32/cmd.exe", "cmd.exe", "powershell -c x", "javascript:alert(1)", "com.epicgames.launcher://apps/x?action=launch&silent=true&extra=1",
        "com.epicgames.launcher://apps/a%3Ab?action=launch&silent=true", "", "steam://rungameid/12345\n", "STEAM://rungameid/12345 ",
    ] {
        assert!(!is_safe_launch_uri(bad), "{bad:?} must be refused");
    }
}

#[test]
fn release_tags_cannot_name_a_path_or_a_url() {
    for ok in ["v0.9.0", "v0.9.0-beta.1", "v1.0.0+build_5"] {
        assert!(is_safe_tag(ok), "{ok}");
    }
    let long = "v".repeat(65);
    for bad in ["", "../x", "v1/../../x", "v1\\x", "v1?x=1", "v1#x", "v1 x", "v1%2e%2e", "v1:x", "v1/x", "..", "a..b", long.as_str(), "v1\n"] {
        assert!(!is_safe_tag(bad), "{bad:?}");
    }
}

#[test]
fn a_game_id_can_never_name_a_path() {
    for id in ["Steam_123", "game-1", r"..\..\evil", "../x", "C:\\x", "a/b", "a\\b", "con", "x\0y", "%2e%2e", "a b", "é", ""] {
        let d = safe_dir_name(id);
        assert!(!d.is_empty() && d.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_'), "{id:?} -> {d:?}");
    }
    assert_eq!(safe_dir_name("../x"), "___x");
}

/// The app's permissions are reviewed: only the default core set, no file-system, shell, opener or dialog
/// plugin. Adding one fails this test, so it cannot slip in with an unrelated change.
#[test]
fn the_app_has_no_permission_it_does_not_use() {
    let dir = repo().join("src-tauri/capabilities");
    let mut files = 0;
    for e in std::fs::read_dir(&dir).unwrap().flatten() {
        if e.path().extension().is_some_and(|x| x == "json") {
            files += 1;
            let v: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(e.path()).unwrap()).unwrap();
            let perms: Vec<&str> = v["permissions"].as_array().unwrap().iter().map(|p| p.as_str().unwrap_or("<object>")).collect();
            assert_eq!(perms, vec!["core:default"], "{}: unreviewed permissions", e.path().display());
            assert!(v.get("remote").is_none(), "{}: a capability for remote pages", e.path().display());
        }
    }
    assert!(files >= 1);
    let cargo = std::fs::read_to_string(repo().join("src-tauri/Cargo.toml")).unwrap();
    assert!(!cargo.lines().any(|l| l.trim_start().starts_with("tauri-plugin-")), "a Tauri plugin was added; review its permissions first");
    let conf = std::fs::read_to_string(repo().join("src-tauri/tauri.conf.json")).unwrap();
    assert!(conf.contains("default-src 'self'") && conf.contains("object-src 'none'"), "the content security policy was loosened");
    assert!(!conf.contains("\"withGlobalTauri\": true") && !conf.contains("assetProtocol"), "a wider web-to-native bridge was switched on");
}

#[test]
fn game_profiles_from_the_screen_are_checked_before_they_are_saved() {
    use crate::watcher::{validate_profiles, WatchedGame};
    let g = |id: &str, exe: &str, tweaks: &[&str]| WatchedGame { id: id.into(), name: "Game".into(), exe: exe.into(), tweaks: tweaks.iter().map(|t| t.to_string()).collect() };
    assert!(validate_profiles(&[g("a", "Game.exe", &["dvr", "mmcss"]), g("b", "", &[]), g("c", "Binaries/Win64/Game.exe", &[])]).is_ok());
    for bad in [
        g("a", r"C:\Windows\cmd.exe", &[]), g("a", "../x.exe", &[]), g("a", "x.exe:s", &[]), g("a", "con.exe", &[]), g("a", "x.dll", &[]), g("a", "x\n.exe", &[]),
        g("a", "Game.exe", &["hags"]), g("a", "Game.exe", &["fix.crash-dump"]), g("a", "Game.exe", &["../x"]), g("", "Game.exe", &[]),
    ] {
        assert!(validate_profiles(&[bad.clone()]).is_err(), "{bad:?}");
    }
    assert!(validate_profiles(&[g("a", "A.exe", &[]), g("a", "B.exe", &[])]).is_err(), "repeated id");
    let many: Vec<WatchedGame> = (0..501).map(|i| g(&format!("g{i}"), "A.exe", &[])).collect();
    assert!(validate_profiles(&many).is_err());
}
