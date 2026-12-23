//! Runs Lathe's rules on one scan file and prints what they find. For testers and CI; reads one file, changes nothing, no network.
//!
//!   cargo run -p pcopti-core --example scan_fixture -- <scan.json> [--now 2026-12-22T10:00:00Z] [--json]
//!
//! The scan is a `pcopti.facts` file such as the ones in crates/pcopti-core/tests/fixtures. See `scan::fixture_report` for how
//! the time is chosen. Exit code: 0 when it ran, 2 for a bad argument or an unreadable file.
fn fail(msg: &str) -> ! {
    eprintln!("{msg}");
    std::process::exit(2);
}

fn main() {
    let mut args = std::env::args().skip(1);
    let (mut path, mut now, mut json) = (None, None, false);
    while let Some(a) = args.next() {
        match a.as_str() {
            "--now" => now = Some(args.next().unwrap_or_else(|| fail("--now needs a time such as 2026-12-22T10:00:00Z"))),
            "--json" => json = true,
            s if s.starts_with("--") => fail(&format!("unknown option {s}")),
            s => path = Some(s.to_string()),
        }
    }
    let path = path.unwrap_or_else(|| fail("usage: scan_fixture <scan.json> [--now TIME] [--json]"));
    match pcopti_core::scan::fixture_report(&path, now.as_deref(), json) {
        Ok(t) => print!("{t}"),
        Err(e) => fail(&e),
    }
}
