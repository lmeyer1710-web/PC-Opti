//! A noisy PC must not stall a scan. The collector reads at most 5,000 events per group in at most 30 days; this
//! checks that even a file that ignores those limits (100,000 events in one group, or many large groups) is
//! evaluated and shown within a time budget, and that the AI input stays small.
use pcopti_core::scan::{build_input, evaluate, parse_time, view, Catalog, FactFile};
use serde_json::json;
use std::time::{Duration, Instant};

fn noisy_file(groups: usize, records: usize) -> FactFile {
    let mut facts = vec![json!({"id": "sys.windows.build", "value": "26200.7309", "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null})];
    let kinds = ["wifi.disconnected", "wifi.connected", "crash.unclean_restart", "gpu.timeout", "app.crash", "disk.event#153", "hw.whea#17", "crash.bugcheck"];
    for g in 0..groups {
        let kind = kinds[g % kinds.len()];
        let id = if kind.contains('#') { kind.to_string() } else if g < kinds.len() { kind.to_string() } else { format!("{kind}#g{g}") };
        let recs: Vec<_> = (0..records)
            .map(|i| {
                let secs = 86_000 - (i % 80_000);
                json!({"at": format!("2026-12-21T{:02}:{:02}:{:02}Z", secs / 3600 % 24, secs / 60 % 60, secs % 60), "eventId": 8003, "data": {"ReasonCode": "3", "App": "game.exe", "Module": "x.dll"}})
            })
            .collect();
        facts.push(json!({"id": id, "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null,
            "value": {"read": records, "count": records, "truncated": true, "first": "2026-12-21T00:00:00Z", "last": "2026-12-21T23:00:00Z", "records": recs}}));
    }
    serde_json::from_value(json!({"format": "pcopti.facts", "version": 1, "synthetic": true,
        "scan": {"startedAt": "2026-12-22T11:59:51Z", "finishedAt": "2026-12-22T12:00:00Z", "windowDays": 30, "utcOffsetMinutes": 0, "elevated": true, "collectorVersion": "1.0.0"},
        "collectors": [{"id": "all", "state": "ok", "ms": 900, "note": null}], "aliases": {}, "facts": facts})).unwrap()
}

fn run(file: &FactFile) -> (Duration, usize) {
    let now = parse_time("2026-12-22T12:00:00Z").unwrap();
    let t = Instant::now();
    let report = evaluate(file, now);
    let input = build_input(file, &report, now, &Catalog::default(), "");
    let v = view(file, &report, input.as_ref(), now, String::new());
    let size = input.map_or(0, |i| i.to_json().len());
    let _ = v;
    (t.elapsed(), size)
}

#[test]
fn one_group_of_a_hundred_thousand_events_is_evaluated_within_the_budget() {
    let file = noisy_file(1, 100_000);
    let (took, _) = run(&file);
    assert!(took < Duration::from_secs(5), "100k events took {took:?}");
}

#[test]
fn many_large_groups_are_evaluated_within_the_budget_and_the_ai_input_stays_small() {
    let file = noisy_file(16, 5_000);
    let (took, size) = run(&file);
    assert!(took < Duration::from_secs(5), "16 x 5,000 events took {took:?}");
    assert!(size < 400_000, "the AI input was {size} bytes for 80,000 events");
}
