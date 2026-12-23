//! docs/fact-format.md must stay true: every fact the collector writes is named in it, and every fact it names is
//! written by the collector, except the ones listed here as planned (a documented fact nobody collects yet).
use std::collections::BTreeSet;
use std::path::Path;

/// Documented but not collected yet. The test also fails if one of these starts being collected, so the list shrinks.
const PLANNED: &[&str] = &[
    "boot.option", "display.count", "game.anticheat", "journal.change", "ram.configured_mts", "ram.module_count", "ram.rated_mts",
    "ram.total_bytes", "display.hdr", "display.height", "display.max_refresh_millihz", "display.refresh_millihz", "display.width", "sys.secure_boot", "sys.tpm.present", "sys.tpm.version", "watch.internet_ok", "watch.router_ok",
];

fn read(rel: &str) -> String {
    std::fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join(rel)).unwrap_or_else(|e| panic!("{rel}: {e}"))
}

fn is_id_char(c: char) -> bool {
    c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '.'
}

/// Quoted dotted ids such as `'disk.system_free_gb'` or `"disk.wear#$id"`, with any `#...` suffix cut off.
fn quoted_ids(text: &str) -> BTreeSet<String> {
    let mut out = BTreeSet::new();
    let chars: Vec<char> = text.chars().collect();
    for (i, &q) in chars.iter().enumerate() {
        if q != '\'' && q != '"' {
            continue;
        }
        let mut j = i + 1;
        while j < chars.len() && is_id_char(chars[j]) {
            j += 1;
        }
        let id: String = chars[i + 1..j].iter().collect();
        let closes = j < chars.len() && (chars[j] == q || chars[j] == '#');
        if closes && id.contains('.') && id.chars().next().is_some_and(|c| c.is_ascii_lowercase()) && !id.ends_with('.') {
            out.insert(id);
        }
    }
    out
}

fn collected() -> BTreeSet<String> {
    let ps = read("../pcopti-win/assets/collect.ps1");
    let mut not_facts: BTreeSet<String> = BTreeSet::new();
    for part in ps.split("$Collectors['").skip(1) {
        not_facts.insert(part.split('\'').next().unwrap().to_string());
    }
    for n in ["pcopti.facts", "pcopti.aliases"] {
        not_facts.insert(n.to_string());
    }
    let added: BTreeSet<String> = ps
        .split("Add-").skip(1)
        .filter_map(|r| r.split_once(' ').map(|(_, rest)| rest))
        .filter_map(|rest| quoted_ids(rest.split_whitespace().next().unwrap_or("")).into_iter().next())
        .collect();
    quoted_ids(&ps).into_iter().filter(|i| added.contains(i) || !not_facts.contains(i)).collect()
}

/// Facts are named in the first cell of a table row; prose and rule names elsewhere are not facts.
fn documented() -> BTreeSet<String> {
    let doc = read("../../docs/fact-format.md");
    let mut out = BTreeSet::new();
    for line in doc.lines().filter(|l| l.starts_with("| `")) {
        let cell = line.trim_start_matches('|').split('|').next().unwrap_or("");
        for part in cell.split('`').skip(1).step_by(2) {
            let id = part.split('#').next().unwrap_or("");
            let whole = !id.is_empty() && id.chars().all(is_id_char);
            if whole && id.contains('.') && !id.starts_with('.') && id.chars().next().is_some_and(|c| c.is_ascii_lowercase()) {
                out.insert(id.to_string());
            }
        }
    }
    out
}

#[test]
fn every_collected_fact_is_in_the_format_doc() {
    let doc = documented();
    let missing: Vec<_> = collected().into_iter().filter(|i| !doc.contains(i)).collect();
    assert!(missing.is_empty(), "docs/fact-format.md does not name these collected facts: {missing:?}");
}

#[test]
fn every_documented_fact_is_collected_or_listed_as_planned() {
    let got = collected();
    let stale: Vec<_> = documented().into_iter().filter(|i| !got.contains(i) && !PLANNED.contains(&i.as_str())).collect();
    assert!(stale.is_empty(), "docs/fact-format.md names facts the collector does not write (add to PLANNED if intended): {stale:?}");
    let done: Vec<_> = PLANNED.iter().filter(|p| got.contains(**p)).collect();
    assert!(done.is_empty(), "now collected, remove from PLANNED: {done:?}");
}

#[test]
fn the_parser_sees_the_facts_it_should() {
    let got = collected();
    for id in ["crash.bugcheck", "disk.wear", "wifi.power_plan_saving", "svc.start", "sys.gpu.driver_version"] {
        assert!(got.contains(id), "{id} not found in the collector");
    }
    assert!(!got.contains("crash.events"), "a collector name is not a fact");
}
