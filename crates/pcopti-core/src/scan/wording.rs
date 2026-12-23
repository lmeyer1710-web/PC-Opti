//! Wording audit: every fixed sentence the scan can show is checked against the product's writing rules.
//!
//! The rules (from the product criteria): no promise of speed (fps, latency, "boost"), no hype words, no claim
//! that a setting "fixes" a problem it only might help, plain words. A phrase that appears here may still be
//! used to *deny* a promise ("does not change in-game ping"), so the list is of promising phrases, not topics.

use super::view::{manual_steps, rule_text};

/// Lower-case phrases no shipped sentence may contain.
pub const BANNED: &[&str] = &[
    "boost",
    "free fps",
    "speed up",
    "speed-up",
    "supercharge",
    "turbocharge",
    "unlock",
    "guarantee",
    "maximize",
    "maximise",
    "blazing",
    "lightning",
    "instantly fix",
    "will fix",
    "will make your",
    "optimize your",
    "optimise your",
    "more fps",
    "higher fps",
    "lower ping",
    "ping will",
    "no more lag",
    "lag-free",
    "stutter-free",
    "crush",
    "massive",
    "huge",
];

/// Every id of a rule that can produce a finding, read from the rule file so a new rule cannot be forgotten.
fn rule_ids() -> Vec<String> {
    let src = include_str!("rules.rs");
    let mut ids = Vec::new();
    for part in src.split("finding(\"").skip(1) {
        if let Some(id) = part.split('"').next() {
            if id.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '.' || c == '-' || c == '_') && !ids.contains(&id.to_string()) {
                ids.push(id.to_string());
            }
        }
    }
    ids
}

fn check(what: &str, text: &str, bad: &mut Vec<String>) {
    let t = text.to_lowercase();
    for b in BANNED {
        if t.contains(b) {
            bad.push(format!("{what}: \"{b}\" in \"{text}\""));
        }
    }
}

#[test]
fn every_rule_has_its_own_text() {
    let ids = rule_ids();
    assert!(ids.len() >= 15, "found only {} rule ids", ids.len());
    for id in &ids {
        let (_, _, title, ..) = rule_text(id);
        assert_ne!(title, "A rule found something", "rule {id} has no text in view.rs");
    }
}

#[test]
fn no_rule_text_promises_speed_or_uses_hype() {
    let mut bad = Vec::new();
    for id in rule_ids() {
        let (_area, _sev, title, line, why) = rule_text(&id);
        for (part, text) in [("title", title), ("line", line), ("why", why)] {
            check(&format!("{id} {part}"), text, &mut bad);
        }
    }
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

#[test]
fn no_manual_step_promises_speed_or_uses_hype() {
    let mut bad = Vec::new();
    for s in manual_steps() {
        check(&format!("{} title", s.id), &s.title, &mut bad);
        check(&format!("{} line", s.id), &s.line, &mut bad);
        check(&format!("{} text", s.id), &s.text, &mut bad);
        for (i, item) in s.items.iter().enumerate() {
            check(&format!("{} item {i}", s.id), item, &mut bad);
        }
    }
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

#[test]
fn only_real_trouble_is_called_a_problem() {
    // "problem" is the strongest word on the screen. Each of these rules needs repeated, recorded events (crashes,
    // fatal hardware errors, a driver that dropped the connection again and again, a drive reporting errors).
    // Adding a rule here is a deliberate choice, so a new rule cannot quietly become a "problem".
    let allowed = [
        "crash.bugcheck", "crash.power-loss", "crash.freeze", "hw.whea-fatal", "wifi.driver-drops", "wifi.new-driver",
        "net.upstream-down", "disk.errors", "disk.health",
    ];
    for id in rule_ids() {
        let (_, sev, ..) = rule_text(&id);
        if sev == "problem" {
            assert!(allowed.contains(&id.as_str()), "{id} is shown as a problem; add it here only if it is real trouble");
        }
    }
}
