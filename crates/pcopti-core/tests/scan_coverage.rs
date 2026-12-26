//! Rule coverage: every fact the collector writes is either judged by a rule or listed here as "info only".
//! A new fact that is in neither place fails this test, so it cannot quietly raise a "checks passed" number.
//!
//! "Judged" means a rule reads it: either a fixture run shows the rules looking it up, or its id (or id prefix)
//! is written in the rules' own code. The list of facts that are only required to exist (`REQUIRED`) does not count.
use pcopti_core::scan::{evaluate_touching, parse_time, FactFile};
use std::collections::BTreeSet;
use std::path::Path;

/// Facts that are collected on purpose and judged by no rule. They feed the report text, the support report, the
/// crash and boot views or the AI input. Each line says where it is used. A fact moves out of this list when a rule
/// starts reading it, and the test below fails until it does.
const INFO_ONLY: &[(&str, &str)] = &[
    ("startup.entry#*", "start-up entries card; local only, never judged"),
    ("reliability.records", "reliability timeline card; local only, never judged"),
    ("device.inventory", "device inventory card; local only, never judged"),
    ("app.crash", "crash groups and the support report"),
    ("app.hang", "crash groups and the support report"),
    ("crash.dump#*", "crash explainer"),
    ("crash.dump_count", "support report"),
    ("crash.dump_problem", "crash explainer"),
    ("crash.dump_write_failed", "crash explainer"),
    ("crash.full_dump_present", "support report"),
    ("crash.planned_shutdown", "context for restarts in the timeline"),
    ("crash.suspected_driver", "crash explainer"),
    ("crash.unexpected_shutdown", "context for restarts in the timeline"),
    ("startup.entry#*", "start-up entries card; local only, never judged"),
    ("device.inventory", "device inventory card; local only, never judged"),
    ("sys.windows.edition", "Windows 10 support card"),
    ("dev.driver_installed#*", "AI input timeline (what changed)"),
    ("disk.event#129", "support report"),
    ("disk.power_on_hours#*", "drive card and the support report"),
    ("disk.temp#*", "drive card and the support report"),
    ("gpu.driver_event#*", "support report and AI input"),
    ("gpu.live_report_count", "support report"),
    // Found by this test: collected and listed as required, but no rule reads WHEA 19 or 47. They are not judged.
    ("hw.thermal_shutdown", "crash explainer"),
    ("log.oldest#application", "how far back the log goes, shown in the report"),
    ("log.oldest#pnp", "how far back the log goes, shown in the report"),
    ("log.oldest#system", "how far back the log goes, shown in the report"),
    ("net.dhcp_problem", "AI input timeline"),
    ("net.dns_timeout", "AI input timeline"),
    ("net.virtual_adapters", "support report"),
    ("power.sleep", "AI input timeline"),
    ("power.standby_enter", "AI input timeline"),
    ("power.standby_exit", "AI input timeline"),
    ("power.wake", "AI input timeline"),
    ("sys.bios.date", "support report"),
    ("sys.bios.version", "support report"),
    ("sys.cpu.name", "support report and AI input header"),
    ("sys.gpu.driver_version#*", "support report and AI input header"),
    ("sys.gpu.name", "support report and AI input header"),
    ("sys.gpu.name#*", "support report and AI input header"),
    ("sys.has_battery", "decides which screens apply"),
    ("sys.locale", "report wording"),
    ("sys.machine.manufacturer", "support report"),
    ("sys.machine.model", "support report"),
    ("sys.ram_profile_on", "support report"),
    ("sys.windows.build", "support report; the known-issue matcher reads it"),
    ("sys.windows.display_version", "support report"),
    ("wifi.adapter.driver_date#*", "AI input and the new-driver view"),
    ("wifi.adapter.driver_provider#*", "AI input"),
    ("wifi.adapter.driver_version#*", "AI input and the new-driver view"),
    ("wifi.adapter.filters#*", "support report"),
    ("wifi.adapter.model#*", "AI input"),
    ("wifi.adapter.pnp_capabilities#*", "support report"),
    ("wifi.adapter.setting#*", "support report"),
    ("wifi.adapter_count", "decides whether the Wi-Fi rules apply (read as a condition, not judged)"),
    ("wifi.connect_failed", "AI input timeline"),
    ("wifi.connected", "AI input timeline"),
    ("wifi.excluded_other_interface", "AI input timeline"),
    ("wifi.limited_connectivity", "AI input timeline"),
    ("wifi.power_plan_saving#*", "support report"),
    ("wifi.security_event#*", "AI input timeline"),
    ("errors.recurring", "recurring errors digest (its own view)"),
];

/// `wifi.adapter.model#adapter-1` becomes `wifi.adapter.model#*`: one entry per kind of fact.
fn kind(id: &str) -> String {
    match id.split_once('#') {
        Some((head, tail)) if tail.chars().all(|c| c.is_ascii_digit()) && head.starts_with("hw.whea") => id.to_string(),
        Some((head, tail)) if head == "disk.event" && tail.chars().all(|c| c.is_ascii_digit()) => id.to_string(),
        Some((head, tail)) if head == "log.oldest" || head == "svc.start" => format!("{head}#{tail}"),
        Some((head, _)) => format!("{head}#*"),
        None => id.to_string(),
    }
}

fn fixtures() -> Vec<(String, FactFile, i64)> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures");
    let mut out = Vec::new();
    for dir in ["pcs", "rules"] {
        for e in std::fs::read_dir(root.join(dir)).unwrap() {
            let p = e.unwrap().path();
            let name = p.file_name().unwrap().to_string_lossy().to_string();
            if !name.ends_with(".json") || name.ends_with(".expect.json") || name.ends_with(".ai.json") {
                continue;
            }
            let Ok(file) = serde_json::from_str::<FactFile>(&std::fs::read_to_string(&p).unwrap()) else { continue };
            let exp: serde_json::Value = match std::fs::read_to_string(p.with_extension("expect.json")) {
                Ok(t) => serde_json::from_str(&t).unwrap(),
                Err(_) => continue,
            };
            let Some(now) = exp["now"].as_str().and_then(parse_time) else { continue };
            out.push((format!("{dir}/{name}"), file, now));
        }
    }
    assert!(out.len() > 10, "fixtures not found");
    out
}

/// Kinds the rules read: seen in a fixture run, or written in the rules' code before the "required facts" list.
fn judged(all: &[(String, FactFile, i64)]) -> BTreeSet<String> {
    let mut set = BTreeSet::new();
    for (_, file, now) in all {
        for id in evaluate_touching(file, *now).1 {
            set.insert(kind(&id));
        }
    }
    let src = include_str!("../src/scan/rules.rs");
    let code = src.split("// ---- what could not be checked ----").next().unwrap();
    for part in code.split('"').skip(1).step_by(2) {
        let looks_like_id = part.contains('.') && !part.contains(' ') && part.chars().all(|c| c.is_ascii_alphanumeric() || "._#-".contains(c));
        if looks_like_id && !part.starts_with("crash.freeze") {
            set.insert(kind(part.trim_end_matches('#')));
            if part.ends_with('#') {
                set.insert(format!("{}#*", part.trim_end_matches('#')));
            }
        }
    }
    set
}

#[test]
fn every_collected_fact_is_judged_by_a_rule_or_listed_as_info_only() {
    let all = fixtures();
    let judged = judged(&all);
    let info: BTreeSet<&str> = INFO_ONLY.iter().map(|(k, _)| *k).collect();
    let mut loose = BTreeSet::new();
    for (name, file, _) in &all {
        for f in &file.facts {
            let k = kind(&f.id);
            if !judged.contains(&k) && !info.contains(k.as_str()) {
                loose.insert(format!("{k} (in {name})"));
            }
        }
    }
    assert!(loose.is_empty(), "facts that no rule reads and nobody listed as info only; add a rule or an INFO_ONLY line:\n{}", loose.into_iter().collect::<Vec<_>>().join("\n"));
}

#[test]
fn the_info_only_list_does_not_hide_a_fact_a_rule_reads() {
    let all = fixtures();
    let judged = judged(&all);
    let stale: Vec<&str> = INFO_ONLY.iter().map(|(k, _)| *k).filter(|k| judged.contains(*k)).collect();
    assert!(stale.is_empty(), "a rule reads these now, remove them from INFO_ONLY: {stale:?}");
    let mut seen = BTreeSet::new();
    for (k, why) in INFO_ONLY {
        assert!(!why.is_empty(), "{k} needs a reason");
        assert!(seen.insert(*k), "{k} is listed twice");
    }
}

#[test]
fn every_fact_family_the_collector_owns_has_a_rule_or_an_info_only_entry() {
    let ps = include_str!("../../pcopti-win/assets/collect.ps1");
    let block = ps.split("$Owns = @{").nth(1).unwrap().split("\n}").next().unwrap();
    let judged = judged(&fixtures());
    let known: BTreeSet<String> = judged.into_iter().chain(INFO_ONLY.iter().map(|(k, _)| k.to_string())).collect();
    let mut loose = Vec::new();
    // Only what is inside `@( ... )`: the quoted name before the `=` is the collector's own name.
    let lists = block.lines().filter_map(|l| l.split_once("= @(").map(|(_, rest)| rest));
    for pat in lists.flat_map(|l| l.split('\'').skip(1).step_by(2)).filter(|p| p.contains('.') && !p.contains(' ')) {
        let ok = match pat.strip_suffix('*') {
            // `sys.*`, `wifi.adapter.*`, `hw.whea#*`: some known fact must live under that prefix.
            Some(prefix) => known.iter().any(|k| k.starts_with(prefix)),
            None => known.contains(&kind(pat)),
        };
        if !ok {
            loose.push(pat.to_string());
        }
    }
    assert!(loose.is_empty(), "collector facts with no rule and no INFO_ONLY entry: {loose:?}");
}
