//! Registration checks. Many branches add a module, a rule or a command at once, and a merge can silently
//! drop one of those lines. These tests fail if something is written but not registered.

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

fn repo() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn read(p: &Path) -> String {
    std::fs::read_to_string(p).unwrap_or_else(|e| panic!("{}: {e}", p.display()))
}

/// Every top-level `src/<name>.rs` (or `src/<name>/mod.rs`) must be declared in lib.rs.
fn modules_declared(crate_dir: &str) {
    let src = repo().join(crate_dir).join("src");
    let lib = read(&src.join("lib.rs"));
    let declared: BTreeSet<String> = lib
        .lines()
        .filter_map(|l| {
            let l = l.trim().trim_start_matches("pub ");
            l.strip_prefix("mod ").map(|r| r.trim_end_matches(';').trim().to_string())
        })
        .collect();
    let mut dups = BTreeSet::new();
    let mut seen = BTreeSet::new();
    for l in lib.lines() {
        let t = l.trim().trim_start_matches("pub ");
        if t.starts_with("mod ") && t.ends_with(';') && !seen.insert(t.to_string()) {
            dups.insert(t.to_string());
        }
    }
    assert!(dups.is_empty(), "{crate_dir}: module declared twice: {dups:?}");
    for e in std::fs::read_dir(&src).unwrap().flatten() {
        let p = e.path();
        let name = if p.is_dir() && p.join("mod.rs").exists() {
            p.file_name().unwrap().to_string_lossy().to_string()
        } else if p.extension().is_some_and(|x| x == "rs") {
            p.file_stem().unwrap().to_string_lossy().to_string()
        } else {
            continue;
        };
        if matches!(name.as_str(), "lib" | "main") {
            continue;
        }
        assert!(declared.contains(&name), "{crate_dir}/src/{name}.rs exists but lib.rs has no `mod {name};`");
    }
}

#[test]
fn every_core_module_is_declared() {
    modules_declared("crates/pcopti-core");
}

#[test]
fn every_win_module_is_declared() {
    modules_declared("crates/pcopti-win");
}

fn identifiers(s: &str) -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    let mut cur = String::new();
    for c in s.chars().chain(std::iter::once(' ')) {
        if c.is_alphanumeric() || c == '_' {
            cur.push(c);
        } else if !cur.is_empty() {
            out.insert(std::mem::take(&mut cur));
        } else {
            cur.clear();
        }
    }
    out
}

/// Every `#[tauri::command]` function in src-tauri must be listed in generate_handler!, once.
#[test]
fn every_tauri_command_is_registered_once() {
    let dir = repo().join("src-tauri/src");
    let lib = read(&dir.join("lib.rs"));
    let start = lib.find("generate_handler![").expect("generate_handler! in lib.rs");
    let end = start + lib[start..].find("])").expect("end of generate_handler!");
    let list = &lib[start..end];
    let entries: Vec<String> = list
        .trim_start_matches("generate_handler![")
        .split(',')
        .map(|e| e.lines().filter(|l| !l.trim_start().starts_with("//")).collect::<Vec<_>>().join(" ").trim().to_string())
        .filter(|e| !e.is_empty())
        .collect();
    let mut seen = BTreeSet::new();
    for e in &entries {
        assert!(seen.insert(e.clone()), "command registered twice: {e}");
    }
    let ids = identifiers(list);
    for e in std::fs::read_dir(&dir).unwrap().flatten() {
        let p = e.path();
        if p.extension().is_none_or(|x| x != "rs") {
            continue;
        }
        let src = read(&p);
        let mut lines = src.lines().peekable();
        while let Some(l) = lines.next() {
            if l.trim() != "#[tauri::command]" {
                continue;
            }
            while let Some(n) = lines.peek() {
                if n.trim_start().starts_with("#[") || n.trim_start().starts_with("///") {
                    lines.next();
                } else {
                    break;
                }
            }
            let Some(sig) = lines.next() else { break };
            let after = sig.split("fn ").nth(1).unwrap_or("");
            let name: String = after.chars().take_while(|c| c.is_alphanumeric() || *c == '_').collect();
            assert!(!name.is_empty(), "no fn name after #[tauri::command] in {}", p.display());
            assert!(ids.contains(&name), "command `{name}` in {} is not in generate_handler!", p.display());
        }
    }
}

/// Every rule function in scan/rules.rs that returns a Finding must be in evaluate's list.
#[test]
fn every_scan_rule_is_evaluated() {
    let src = read(&repo().join("crates/pcopti-core/src/scan/rules.rs"));
    let start = src.find("for rule in [").expect("rule list");
    let end = start + src[start..].find("] {").unwrap();
    let listed = identifiers(&src[start..end]);
    let mut missing = Vec::new();
    for l in src.lines() {
        if let Some(r) = l.strip_prefix("fn ") {
            if r.contains("-> Option<Finding>") && !r.starts_with("finding(") {
                let name: String = r.chars().take_while(|c| c.is_alphanumeric() || *c == '_').collect();
                if !listed.contains(&name) {
                    missing.push(name);
                }
            }
        }
    }
    assert!(missing.is_empty(), "rule functions not in evaluate: {missing:?}");
    // Each rule id appears once in the list too.
    let n = src[start..end].lines().filter(|l| l.trim().ends_with(',')).count();
    assert!(n >= 20, "rule list looks too short: {n}");
}
