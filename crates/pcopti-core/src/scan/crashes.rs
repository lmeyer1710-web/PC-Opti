//! Game crash explainer: groups the program crashes the collector already read (`app.crash`) by program and
//! faulting module, notes graphics resets close in time, and says in plain words what the pieces usually mean.
//!
//! This is explanation, never diagnosis. The module in a crash record is where Windows noticed the crash, which
//! is often not where it started, and every sentence here is written to say so. Nothing in this module reads the
//! PC or offers a change.

use super::fact::{Facts, Time};
use std::collections::BTreeMap;

/// A graphics reset within this many seconds of a crash is shown next to it. It is timing, not proof.
const NEAR: Time = 120;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CrashGroup {
    /// The program's file name, as Windows recorded it.
    pub app: String,
    /// The module that Windows named as faulting, if any.
    pub module: Option<String>,
    /// The exception code, lower case, such as `0xc0000005`.
    pub exception: Option<String>,
    pub count: usize,
    pub first: Time,
    pub last: Time,
    /// How many of these crashes had a graphics driver reset (`gpu.timeout`) within two minutes.
    pub near_gpu_reset: usize,
    /// True when the program is one of the games the caller knows about.
    pub is_game: bool,
    /// What the module usually means, in plain words.
    pub module_text: String,
    /// What the exception code usually means, in plain words (empty if not known).
    pub exception_text: String,
    /// Facts to cite, such as `app.crash@0`.
    pub evidence: Vec<String>,
}

fn kind_of_module(app: &str, module: &str) -> &'static str {
    let m = module.to_ascii_lowercase();
    let stem = m.trim_end_matches(".dll").trim_end_matches(".exe");
    if stem == app.to_ascii_lowercase().trim_end_matches(".exe") {
        return "The crash was inside the program's own code. That points at the program or one of its mods, not at Windows.";
    }
    if ["nvwgf2umx", "nvlddmkm", "nvoglv64", "nvd3dumx", "nvapi64", "nvngx"].iter().any(|p| stem.starts_with(p)) {
        return "The NVIDIA graphics driver was where Windows noticed the crash. Drivers are often where a game's graphics request fails, so this is a lead, not proof that the driver is at fault.";
    }
    if ["atidxx64", "atiumd", "amdxx64", "amdvlk", "amdxc", "amdihk"].iter().any(|p| stem.starts_with(p)) {
        return "The AMD graphics driver was where Windows noticed the crash. That is a lead, not proof that the driver is at fault.";
    }
    if stem.starts_with("ig") && (stem.contains("icd") || stem.contains("umd")) || stem.starts_with("igd") {
        return "The Intel graphics driver was where Windows noticed the crash. That is a lead, not proof.";
    }
    if ["d3d11", "d3d12", "dxgi", "d3d9", "d3dcompiler"].iter().any(|p| stem.starts_with(p)) {
        return "A DirectX library was where Windows noticed the crash. It usually means a graphics request failed; the graphics driver or the game is the next place to look.";
    }
    if ["easyanticheat", "beclient", "battleye", "vgk", "faceit", "equ8", "xigncode"].iter().any(|p| stem.starts_with(p)) {
        return "An anti-cheat module was named. Anti-cheat often runs inside the game, so this does not mean it caused the crash.";
    }
    if ["ntdll", "kernelbase", "kernel32", "ucrtbase", "win32u", "user32"].contains(&stem) {
        return "A core Windows library was named. It is where the crash was caught, not where it started, so it says little by itself.";
    }
    if stem.starts_with("vcruntime") || stem.starts_with("msvcp") || stem.starts_with("msvcr") || stem.starts_with("concrt") {
        return "A Microsoft C++ runtime library was named. That often means a bug in the game or a mod, or a damaged runtime that reinstalling the Visual C++ Redistributable can fix.";
    }
    "A module Lathe has no note on was named. Searching its name together with the game's name is the best next step."
}

fn exception_text(code: &str) -> &'static str {
    match code {
        "0xc0000005" => "Access violation: the program touched memory it should not. The usual causes are a bug, a mod, or (less often) unstable memory or an overclock.",
        "0xc0000409" => "A fast-fail check stopped the program, often after memory was overwritten. Usually a bug, but it can also follow unstable hardware.",
        "0xc0000374" => "Heap corruption: the program's memory bookkeeping was damaged. Usually a bug or a mod.",
        "0xc000001d" => "An instruction the processor could not run. This is unusual in a healthy PC; an overclock or unstable processor is one possible cause.",
        "0xc0000094" | "0xc0000095" => "A number was divided by zero or overflowed inside the program: a bug in the program.",
        "0xe06d7363" => "A C++ error that the program did not handle. A bug or a mod, not a Windows fault.",
        "0x887a0005" => "DirectX says the graphics device was removed. That fits a graphics driver reset, a power or heat problem, or an unstable overclock.",
        "0x887a0006" => "DirectX says the graphics device hung. That fits a driver timeout, heat or an unstable overclock.",
        "0x887a0007" => "DirectX says the graphics driver reset itself.",
        "0x80000003" => "A breakpoint was hit, which is how some programs stop themselves on purpose.",
        _ => "",
    }
}

fn normalise_code(raw: &str) -> Option<String> {
    let t = raw.trim().to_ascii_lowercase();
    let hex = t.strip_prefix("0x").unwrap_or(&t);
    (!hex.is_empty() && hex.len() <= 8 && hex.bytes().all(|b| b.is_ascii_hexdigit())).then(|| format!("0x{hex}"))
}

/// Crashes of the last `days` days grouped by program and module, games first, then by count. `games` are the
/// exe file names of games on this PC (any case); an empty list marks none as a game. A program with a single
/// crash is still listed: one crash is data, though the text for it does not read as a pattern.
pub fn app_crash_groups(f: &Facts, days: i64, games: &[String]) -> Vec<CrashGroup> {
    let gpu: Vec<Time> = f.records("gpu.timeout", days).iter().map(|r| r.at).collect();
    let mut by: BTreeMap<(String, String), CrashGroup> = BTreeMap::new();
    for r in f.records("app.crash", days) {
        let Some(app) = r.data.get("App").map(|a| a.trim().to_string()).filter(|a| !a.is_empty()) else { continue };
        let module = r.data.get("Module").map(|m| m.trim().to_string()).filter(|m| !m.is_empty());
        let exception = r.data.get("ExceptionCode").and_then(|c| normalise_code(c));
        let key = (app.to_ascii_lowercase(), module.clone().unwrap_or_default().to_ascii_lowercase());
        let near = gpu.iter().any(|g| (g - r.at).abs() <= NEAR);
        let g = by.entry(key).or_insert_with(|| CrashGroup {
            module_text: module.as_deref().map(|m| kind_of_module(&app, m).to_string()).unwrap_or_else(|| "Windows did not name a module.".to_string()),
            is_game: games.iter().any(|x| x.eq_ignore_ascii_case(&app)),
            app: app.clone(),
            module: module.clone(),
            exception: None,
            count: 0,
            first: r.at,
            last: r.at,
            near_gpu_reset: 0,
            exception_text: String::new(),
            evidence: vec![],
        });
        g.count += 1;
        g.first = g.first.min(r.at);
        g.last = g.last.max(r.at);
        g.near_gpu_reset += near as usize;
        if g.exception.is_none() {
            g.exception_text = exception.as_deref().map(exception_text).unwrap_or("").to_string();
            g.exception = exception;
        }
        if g.evidence.len() < 3 {
            g.evidence.push(format!("app.crash@{}", r.index));
        }
    }
    let mut out: Vec<CrashGroup> = by.into_values().collect();
    out.sort_by(|a, b| b.is_game.cmp(&a.is_game).then(b.count.cmp(&a.count)).then(b.last.cmp(&a.last)).then(a.app.cmp(&b.app)));
    out
}

/// One program on one day: how many crashes and hangs Windows logged. Counts only; no verdict.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProblemDay {
    /// The day in UTC, `YYYY-MM-DD`.
    pub day: String,
    pub app: String,
    pub is_game: bool,
    pub crashes: usize,
    pub hangs: usize,
}

/// Program crashes (Application Error 1000) and hangs (Application Hang 1002) of the last `days` days, counted per
/// program per day, newest day first and games first within a day. This is a timeline of what Windows logged, and
/// never says why: it adds no module notes and no cause.
pub fn app_problem_timeline(f: &Facts, days: i64, games: &[String]) -> Vec<ProblemDay> {
    let mut by: BTreeMap<(String, String), ProblemDay> = BTreeMap::new();
    for (id, hang) in [("app.crash", false), ("app.hang", true)] {
        for r in f.records(id, days) {
            let Some(app) = r.data.get("App").map(|a| a.trim().to_string()).filter(|a| !a.is_empty()) else { continue };
            let day: String = super::fmt_time(r.at).chars().take(10).collect();
            let d = by.entry((day.clone(), app.to_ascii_lowercase())).or_insert_with(|| ProblemDay {
                day,
                is_game: games.iter().any(|x| x.eq_ignore_ascii_case(&app)),
                app: app.clone(),
                crashes: 0,
                hangs: 0,
            });
            if hang { d.hangs += 1 } else { d.crashes += 1 }
        }
    }
    let mut out: Vec<ProblemDay> = by.into_values().collect();
    out.sort_by(|a, b| b.day.cmp(&a.day).then(b.is_game.cmp(&a.is_game)).then(a.app.cmp(&b.app)));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::{parse_time, FactFile};

    fn facts(app_crashes: &str, gpu: &str) -> FactFile {
        serde_json::from_str(&format!(
            r#"{{"format":"pcopti.facts","version":1,"facts":[
              {{"id":"app.crash","value":{{"count":0,"truncated":false,"records":[{app_crashes}]}},"state":"ok"}},
              {{"id":"gpu.timeout","value":{{"count":0,"truncated":false,"records":[{gpu}]}},"state":"ok"}}]}}"#
        ))
        .unwrap()
    }

    fn rec(at: &str, app: &str, module: &str, code: &str) -> String {
        format!(r#"{{"at":"{at}","eventId":1000,"data":{{"App":"{app}","Module":"{module}","ExceptionCode":"{code}"}}}}"#)
    }

    fn groups(file: &FactFile, games: &[&str]) -> Vec<CrashGroup> {
        let now = parse_time("2026-12-22T12:00:00Z").unwrap();
        let games: Vec<String> = games.iter().map(|s| s.to_string()).collect();
        app_crash_groups(&Facts::new(file, now), 30, &games)
    }

    #[test]
    fn crashes_are_grouped_by_program_and_module_and_counted() {
        let rs = [
            rec("2026-12-21T20:00:00Z", "game.exe", "nvwgf2umx.dll", "0xc0000005"),
            rec("2026-12-20T20:00:00Z", "Game.exe", "NVWGF2UMX.dll", "C0000005"),
            rec("2026-12-19T20:00:00Z", "game.exe", "ntdll.dll", "0xc0000374"),
            rec("2026-12-18T20:00:00Z", "other.exe", "other.exe", "0xe06d7363"),
        ]
        .join(",");
        let g = groups(&facts(&rs, ""), &["GAME.EXE"]);
        assert_eq!(g.len(), 3);
        assert_eq!((g[0].app.as_str(), g[0].count, g[0].is_game), ("game.exe", 2, true));
        assert_eq!(g[0].exception.as_deref(), Some("0xc0000005"));
        assert!(g[0].module_text.contains("NVIDIA") && g[0].module_text.contains("not proof"));
        assert!(g[0].first < g[0].last);
        assert_eq!(g[0].evidence, ["app.crash@0", "app.crash@1"]);
        assert!(g[1].is_game && g[1].module_text.contains("not where it started"));
        assert!(!g[2].is_game && g[2].module_text.contains("program's own code"));
    }

    #[test]
    fn a_graphics_reset_within_two_minutes_is_counted_and_a_distant_one_is_not() {
        let rs = [rec("2026-12-21T20:00:00Z", "g.exe", "nvlddmkm.sys", "0x887a0006"), rec("2026-12-20T20:00:00Z", "g.exe", "nvlddmkm.sys", "0x887a0006")].join(",");
        let gpu = [r#"{"at":"2026-12-21T20:01:00Z","eventId":4101,"data":{}}"#, r#"{"at":"2026-12-20T18:00:00Z","eventId":4101,"data":{}}"#].join(",");
        let g = groups(&facts(&rs, &gpu), &[]);
        assert_eq!(g[0].count, 2);
        assert_eq!(g[0].near_gpu_reset, 1);
        assert!(g[0].exception_text.contains("hung"));
    }

    #[test]
    fn unknown_modules_and_codes_get_honest_fallbacks_and_missing_fields_do_not_crash() {
        let rs = [
            rec("2026-12-21T20:00:00Z", "g.exe", "mystery.dll", "0x12345678"),
            r#"{"at":"2026-12-21T21:00:00Z","eventId":1000,"data":{"App":"h.exe"}}"#.to_string(),
            r#"{"at":"2026-12-21T22:00:00Z","eventId":1000,"data":{"Module":"x.dll"}}"#.to_string(),
        ]
        .join(",");
        let g = groups(&facts(&rs, ""), &[]);
        assert_eq!(g.len(), 2, "a record with no program is skipped");
        let mystery = g.iter().find(|x| x.app == "g.exe").unwrap();
        assert!(mystery.module_text.contains("no note on"));
        assert_eq!(mystery.exception_text, "");
        let h = g.iter().find(|x| x.app == "h.exe").unwrap();
        assert_eq!(h.module, None);
        assert_eq!(h.module_text, "Windows did not name a module.");
    }

    #[test]
    fn old_or_future_crashes_and_an_unread_fact_give_nothing() {
        let rs = [rec("2026-10-01T20:00:00Z", "g.exe", "a.dll", "0xc0000005"), rec("2027-01-01T20:00:00Z", "g.exe", "a.dll", "0xc0000005")].join(",");
        assert!(groups(&facts(&rs, ""), &[]).is_empty());
        let unread: FactFile = serde_json::from_str(r#"{"format":"pcopti.facts","version":1,"facts":[{"id":"app.crash","value":null,"state":"denied"}]}"#).unwrap();
        assert!(groups(&unread, &[]).is_empty());
    }

    #[test]
    fn the_text_never_claims_a_cause() {
        for m in ["nvwgf2umx.dll", "atidxx64.dll", "igd10iumd64.dll", "d3d12.dll", "EasyAntiCheat.dll", "ntdll.dll", "vcruntime140.dll", "zzz.dll"] {
            let t = kind_of_module("game.exe", m).to_lowercase();
            assert!(!t.contains("caused by") && !t.contains("is the cause") && !t.contains("will fix"), "{m}: {t}");
        }
    }

    #[test]
    fn the_timeline_counts_crashes_and_hangs_per_program_per_day_without_a_cause() {
        let crash = |at: &str, app: &str| format!(r#"{{"at":"{at}","eventId":1000,"data":{{"App":"{app}","Module":"x.dll"}}}}"#);
        let hang = |at: &str, app: &str| format!(r#"{{"at":"{at}","eventId":1002,"data":{{"App":"{app}"}}}}"#);
        let file: FactFile = serde_json::from_str(&format!(
            r#"{{"format":"pcopti.facts","version":1,"facts":[
              {{"id":"app.crash","value":{{"count":0,"truncated":false,"records":[{},{},{},{}]}},"state":"ok"}},
              {{"id":"app.hang","value":{{"count":0,"truncated":false,"records":[{},{}]}},"state":"ok"}}]}}"#,
            crash("2026-12-21T20:00:00Z", "Game.exe"), crash("2026-12-21T21:00:00Z", "game.exe"), crash("2026-12-21T09:00:00Z", "tool.exe"),
            crash("2026-10-01T09:00:00Z", "game.exe"),
            hang("2026-12-21T22:00:00Z", "game.exe"), hang("2026-12-20T22:00:00Z", "game.exe"),
        ))
        .unwrap();
        let now = parse_time("2026-12-22T12:00:00Z").unwrap();
        let t = app_problem_timeline(&Facts::new(&file, now), 30, &["game.exe".to_string()]);
        assert_eq!(t.len(), 3, "the October crash is outside 30 days");
        assert_eq!((t[0].day.as_str(), t[0].app.as_str(), t[0].crashes, t[0].hangs, t[0].is_game), ("2026-12-21", "Game.exe", 2, 1, true));
        assert_eq!((t[1].app.as_str(), t[1].crashes, t[1].hangs, t[1].is_game), ("tool.exe", 1, 0, false));
        assert_eq!((t[2].day.as_str(), t[2].crashes, t[2].hangs), ("2026-12-20", 0, 1));
    }
}
