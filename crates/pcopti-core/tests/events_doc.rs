//! docs/events.md must stay true: every fixture it names exists, and every event-backed fact a rule reads is listed.
use std::path::Path;

fn doc() -> String {
    std::fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join("../../docs/events.md")).expect("docs/events.md")
}

#[test]
fn every_fixture_the_event_doc_names_exists() {
    let d = doc();
    let mut n = 0;
    for part in d.split('`') {
        if part.starts_with("tests/fixtures/") {
            n += 1;
            assert!(Path::new(env!("CARGO_MANIFEST_DIR")).join(part).exists(), "docs/events.md names a fixture that is not there: {part}");
        }
    }
    assert!(n >= 15, "the doc names its fixtures");
}

#[test]
fn every_event_fact_a_rule_reads_is_in_the_doc_with_a_source_word() {
    let d = doc();
    for id in [
        "crash.unclean_restart", "crash.bugcheck", "crash.dump_setup_failed", "hw.whea#17", "hw.whea#18", "hw.whea#19", "hw.whea#20", "hw.whea#46",
        "hw.whea#47", "gpu.timeout", "disk.event#153", "update.install_failed", "cpu.firmware_limited", "mem.low_virtual", "wifi.disconnected", "wifi.adapter_reset", "wifi.driver_installed", "power.resume", "boot.time",
    ] {
        let row = d.lines().find(|l| l.starts_with(&format!("| `{id}`"))).unwrap_or_else(|| panic!("{id} is not in docs/events.md"));
        assert!(["Microsoft", "Manifest", "Event text", "Unsourced", "unsourced"].iter().any(|w| row.contains(w)), "{id}: no source stated");
    }
}
