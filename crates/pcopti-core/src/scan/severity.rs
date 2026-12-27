//! Why each rule has the severity it has. "problem" (shown as high) is reserved for what is known to lose work or
//! data or to be a hardware fault the PC itself reported: a blue screen, a restart with no crash record, a freeze
//! that needed the power button, a fatal hardware error, a drive error or a drive's own failure report. Everything
//! that is a clue, a setting, a network symptom or a trend is "warn". The tests keep the table and the code the same
//! and make sure a single corrected or informational event can never raise anything to "problem".

/// `(rule id, severity, the evidence that earns it)`.
pub const TABLE: &[(&str, &str, &str)] = &[
    ("crash.bugcheck", "problem", "Windows recorded a blue screen (Kernel-Power 41 with a stop code, or WER 1001) in 30 days"),
    ("crash.power-loss", "problem", "Two or more restarts with no crash record and no power-button press"),
    ("crash.freeze", "problem", "Two or more restarts ended with the power button"),
    ("hw.whea-fatal", "problem", "A fatal hardware error record (WHEA) in 30 days"),
    ("disk.errors", "problem", "Three or more drive retry events (disk 153) in a week"),
    ("disk.health", "problem", "The drive's own health, error count or wear status is outside normal"),
    ("crash.no-evidence", "warn", "Crash dumps are off, so the next crash leaves nothing; a setting, not a fault"),
    ("hw.whea-corrected", "warn", "Three or more corrected hardware errors in a week; Windows fixed each one"),
    ("gpu.hang", "warn", "Three or more graphics driver timeouts in a week"),
    ("gpu.tdr-override", "warn", "A graphics timeout override is set; a setting"),
    ("gpu.throttle", "warn", "A one-moment snapshot of the card slowing itself down"),
    ("wifi.driver-drops", "warn", "Most disconnects came with a driver reason; a clue, not proof"),
    ("wifi.after-sleep", "warn", "Most disconnects came within two minutes of waking"),
    ("wifi.power-saving", "warn", "Power saving is on and drops follow waking"),
    ("wifi.new-driver", "warn", "Drops at least doubled since a driver change; timing, not proof"),
    ("net.upstream-down", "warn", "A probe to the router or internet did not answer; the fault is past the PC"),
    ("svc.disabled", "warn", "A service is Disabled; some are off on purpose"),
    ("boot.nondefault", "warn", "A boot option Windows does not use by default"),
    ("driver.verifier-on", "warn", "Driver Verifier is on; a test tool"),
    ("battery.worn", "warn", "Full-charge capacity under 70% of design capacity; ordinary wear, shorter time off the charger, not a fault"),
    ("boot.slower", "warn", "The last three starts took half as long again; a trend"),
    ("self.tweak-suspect", "warn", "A first failure within 72 hours of a PC-Opti change; a flag to look"),
    ("disk.system-low", "warn", "The Windows drive has under 11 GB free, below what Microsoft says feature updates typically need; a setting of space, not a fault"),
    ("game.anticheat", "warn", "Secure Boot is off, or there is no TPM 2.0; some newer online games check for both; a setting, never a fault"),
    ("display.refresh-below-max", "info", "Windows lists a higher refresh rate for the screen at the same size than the one set; a setting, not a fault"),
    ("update.repeated-failure", "info", "Three or more failed update installs in 14 days; the source is a weak archive page, so info only"),
    ("cpu.firmware-limited", "info", "Windows logged that firmware held the processor below its speed; reported by the PC, a note not a fault"),
    ("gpu.driver-old", "info", "The graphics driver's build date is a year or more before the scan; a date, not a fault"),
    ("ram.speed-below-rated", "info", "The memory runs at least a tenth below the speed its modules report; a setting, not a fault"),
    ("saves.documents-onedrive", "info", "The Documents folder is kept in OneDrive, where game saves stored there are synced; a note, not a fault"),
    ("memory.low-virtual", "info", "Windows logged one or two low virtual memory events in 30 days; a note, not a fault"),
    ("memory.low-virtual-repeated", "warn", "Windows logged low virtual memory three or more times in 30 days; a trend"),
    ("defender.game-exclusions", "info", "Windows Security skips a game library folder; it is not scanned, which may be on purpose"),
];

/// The severity of a rule, or `None` for a rule that is not in the table.
pub fn severity_of(rule: &str) -> Option<&'static str> {
    TABLE.iter().find(|(r, ..)| *r == rule).map(|(_, s, _)| *s)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::fact::{parse_time, FactFile};
    use crate::scan::rules::evaluate;
    use crate::scan::view::rule_text;
    use serde_json::{json, Value};
    use std::path::Path;

    #[test]
    fn the_table_matches_what_the_report_shows() {
        for (rule, sev, why) in TABLE {
            assert_eq!(rule_text(rule).1, *sev, "{rule}");
            assert!(why.len() > 20, "{rule} needs its evidence written down");
        }
        let mut ids: Vec<&str> = TABLE.iter().map(|(r, ..)| *r).collect();
        ids.sort();
        ids.dedup();
        assert_eq!(ids.len(), TABLE.len(), "a rule is listed once");
        let source = include_str!("view.rs");
        let body = source.split("pub(super) fn rule_text").nth(1).unwrap().split("\n}\n").next().unwrap();
        let in_code = body.lines().filter(|l| l.trim_start().starts_with("\"") && l.contains("=> (\"")).count();
        assert_eq!(in_code, TABLE.len(), "every rule with its own text is in the table, and the other way round");
    }

    #[test]
    fn high_is_only_for_crashes_fatal_hardware_errors_and_drive_faults() {
        let allowed = ["crash.bugcheck", "crash.power-loss", "crash.freeze", "hw.whea-fatal", "disk.errors", "disk.health"];
        for (rule, sev, _) in TABLE {
            assert_eq!(*sev == "problem", allowed.contains(rule), "{rule} is {sev}");
        }
    }

    fn laptop() -> (Value, i64) {
        let p = Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures/pcs/healthy-laptop.json");
        let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
        (serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap(), parse_time(exp["now"].as_str().unwrap()).unwrap())
    }

    fn group(id: &str, n: usize) -> Value {
        let recs: Vec<Value> = (0..n).map(|i| json!({"at": format!("2026-12-20T1{i}:00:00Z"), "eventId": 1, "data": {}})).collect();
        json!({"id": id, "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null,
            "value": {"read": n, "count": n, "truncated": false, "first": null, "last": null, "records": recs}})
    }

    #[test]
    fn one_or_two_corrected_or_informational_events_never_make_a_high_finding() {
        let (mut raw, now) = laptop();
        let facts = raw["facts"].as_array_mut().unwrap();
        let drop_ids = ["hw.whea#17", "hw.whea#19", "hw.whea#47", "gpu.timeout", "disk.event#153", "crash.bugcheck", "wifi.disconnected"];
        facts.retain(|f| !drop_ids.contains(&f["id"].as_str().unwrap_or("")));
        for id in ["hw.whea#17", "hw.whea#19"] {
            facts.push(group(id, 1));
        }
        facts.push(group("hw.whea#47", 0));
        facts.push(group("gpu.timeout", 2));
        facts.push(group("disk.event#153", 2));
        facts.push(group("wifi.disconnected", 1));
        let file: FactFile = serde_json::from_value(raw).unwrap();
        let report = evaluate(&file, now);
        for f in &report.findings {
            assert_ne!(severity_of(f.rule), Some("problem"), "{} was raised by a single mild event", f.rule);
        }
        assert!(report.findings.iter().all(|f| f.rule != "disk.errors" && f.rule != "hw.whea-corrected" && f.rule != "gpu.hang"), "{:?}", report.findings.iter().map(|f| f.rule).collect::<Vec<_>>());
    }
}
