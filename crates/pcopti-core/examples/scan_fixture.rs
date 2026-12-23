//! Runs Lathe's rules on one scan file and prints what they find. For testers and CI; reads one file, changes nothing, no network.
//!
//!   cargo run -p pcopti-core --example scan_fixture -- <scan.json> [--now 2026-12-22T10:00:00Z] [--json]
//!
//! The scan is a `pcopti.facts` file such as the ones in crates/pcopti-core/tests/fixtures. Without `--now` the time comes from
//! the `now` in a sibling `<name>.expect.json`, and failing that the current time. Like the fixture tests, facts that do not say
//! whether the PC is managed by an organisation are filled in as "no" (a PC at home), and facts without `readAt` get the scan time.
//! Exit code: 0 when it ran, 2 for a bad argument or an unreadable file.
use pcopti_core::scan::{evaluate, finding_title, parse_time, Fact, FactFile};
use std::path::Path;

fn fail(msg: &str) -> ! {
    eprintln!("{msg}");
    std::process::exit(2);
}

fn main() {
    let mut args = std::env::args().skip(1);
    let mut path = None;
    let mut now_arg = None;
    let mut json = false;
    while let Some(a) = args.next() {
        match a.as_str() {
            "--now" => now_arg = Some(args.next().unwrap_or_else(|| fail("--now needs a time such as 2026-12-22T10:00:00Z"))),
            "--json" => json = true,
            s if s.starts_with("--") => fail(&format!("unknown option {s}")),
            s => path = Some(s.to_string()),
        }
    }
    let path = path.unwrap_or_else(|| fail("usage: scan_fixture <scan.json> [--now TIME] [--json]"));
    let text = std::fs::read_to_string(&path).unwrap_or_else(|e| fail(&format!("cannot read {path}: {e}")));
    let mut file: FactFile = serde_json::from_str(&text).unwrap_or_else(|e| fail(&format!("{path} is not a scan file: {e}")));

    let sibling = Path::new(&path).with_extension("expect.json");
    let from_expect = std::fs::read_to_string(&sibling).ok().and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok()).and_then(|v| v["now"].as_str().map(str::to_string));
    let now_text = now_arg.or(from_expect);
    let now = match &now_text {
        Some(t) => parse_time(t).unwrap_or_else(|| fail(&format!("cannot read the time {t}"))),
        None => std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0),
    };
    let stamp = now_text.unwrap_or_else(|| pcopti_core::scan::fmt_time(now));

    for (id, v) in [("sys.domain_joined", serde_json::json!(false)), ("sys.mdm_enrollments", serde_json::json!(0))] {
        if !file.facts.iter().any(|f| f.id == id) {
            file.facts.push(serde_json::from_value::<Fact>(serde_json::json!({"id": id, "value": v, "state": "ok", "readAt": stamp})).unwrap());
        }
    }
    for f in file.facts.iter_mut() {
        if f.read_at.is_none() {
            f.read_at = Some(stamp.clone());
        }
    }

    let r = evaluate(&file, now);
    if json {
        println!("{}", serde_json::to_string_pretty(&r).unwrap());
        return;
    }
    println!("{path}, judged at {stamp}");
    if r.findings.is_empty() {
        println!("No findings.");
    }
    for f in &r.findings {
        let sev = pcopti_core::scan::severity_of(f.rule).unwrap_or("?");
        println!("- {} [{}] {}", f.rule, sev, finding_title(f.rule));
        println!("    evidence: {}", f.evidence.join(", "));
    }
    println!("Automatic fixes allowed: {}", if r.automatic_fixes.is_empty() { "none".into() } else { r.automatic_fixes.join(", ") });
    println!("Not checked: {}", if r.not_checked.is_empty() { "nothing".into() } else { r.not_checked.join(", ") });
}
