//! How well supported each rule is, stored with the rule and shown in "How Lathe decided".
//!
//! - `documented`: a Microsoft or maker page says what the thing means or what the setting does.
//! - `measured`: this PC itself recorded it (an event, a counter, a setting it holds), so the fact is not in doubt;
//!   what it means is still only as strong as the rule's own wording.
//! - `anecdote`: it rests on reports from people or on a weak source. It can only ever be information.
//!
//! The test below holds the line: a finding that needs attention or is high (warn or problem) must rest on a
//! documented or measured tier, never on an anecdote. A rule with no tier fails the test.

/// `(rule id, tier, what earns that tier)`.
pub const TABLE: &[(&str, &str, &str)] = &[
    ("crash.bugcheck", "measured", "Windows' own record of a blue screen on this PC"),
    ("crash.power-loss", "measured", "Windows' own record of restarts with no crash entry on this PC"),
    ("crash.freeze", "measured", "Windows' own record that the power button ended the session on this PC"),
    ("hw.whea-fatal", "measured", "The PC's own fatal hardware error record"),
    ("disk.errors", "measured", "Drive retry events recorded on this PC"),
    ("disk.health", "measured", "The drive's own health report, read from the drive"),
    ("crash.no-evidence", "documented", "Microsoft documents crash dump settings and what a missing dump means"),
    ("hw.whea-corrected", "measured", "Corrected hardware error events recorded on this PC"),
    ("gpu.hang", "measured", "Graphics driver timeout events recorded on this PC"),
    ("gpu.tdr-override", "documented", "Microsoft documents the graphics timeout (TDR) registry settings"),
    ("gpu.throttle", "measured", "The card's own slowdown flags, read at the moment of the scan"),
    ("wifi.driver-drops", "measured", "Disconnect events with their reason codes recorded on this PC"),
    ("wifi.after-sleep", "measured", "Disconnect and wake times recorded on this PC"),
    ("wifi.power-saving", "measured", "The adapter's power setting and disconnect times, both read on this PC"),
    ("wifi.new-driver", "measured", "Driver install time and disconnect times recorded on this PC"),
    ("net.upstream-down", "measured", "A probe from this PC to the router or internet that did not answer"),
    ("svc.disabled", "documented", "Microsoft documents each service's default start type"),
    ("boot.nondefault", "documented", "Microsoft documents the boot options and their defaults"),
    ("driver.verifier-on", "documented", "Microsoft documents Driver Verifier as a test tool that is off by default"),
    ("battery.worn", "measured", "Design and full-charge capacity read from the battery"),
    ("boot.slower", "measured", "Start times recorded by Windows on this PC"),
    ("self.tweak-suspect", "measured", "Failure times and Lathe's own change log, both on this PC"),
    ("disk.system-low", "documented", "Microsoft states the free space a feature update typically needs"),
    ("game.anticheat", "measured", "Secure Boot and TPM state read from this PC; that some games ask for them is each game maker's published requirement"),
    ("saves.documents-onedrive", "measured", "The Documents folder location is read from Windows; whether it matters for a save is unverified"),
    ("memory.low-virtual", "documented", "Microsoft documents Resource-Exhaustion-Detector event 2004 for low virtual memory"),
    ("memory.low-virtual-repeated", "documented", "Same documented event, shown as needs-attention only when it repeats"),
    ("update.repeated-failure", "anecdote", "The event meaning rests on a weak archive page, so this stays information"),
    ("defender.game-exclusions", "measured", "Read straight from Windows Security's exclusion list; it states only that the exclusion exists"),
    ("cpu.firmware-limited", "measured", "Windows' own processor power events recorded on this PC"),
    ("display.refresh-below-max", "measured", "The refresh rate set and the rates Windows lists for the screen, both read on this PC"),
    ("gpu.driver-old", "measured", "The driver build date Windows records for the installed graphics driver on this PC"),
    ("ram.speed-below-rated", "measured", "The memory's running speed and the speed its modules report, both read on this PC")
];

/// The tier of a rule, or `None` for a rule that is not in the table.
pub fn tier_of(rule: &str) -> Option<&'static str> {
    TABLE.iter().find(|(r, ..)| *r == rule).map(|(_, t, _)| *t)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::severity;

    #[test]
    fn every_rule_has_one_tier_and_the_two_tables_list_the_same_rules() {
        let mut ours: Vec<&str> = TABLE.iter().map(|(r, ..)| *r).collect();
        let mut theirs: Vec<&str> = severity::TABLE.iter().map(|(r, ..)| *r).collect();
        ours.sort();
        theirs.sort();
        let n = ours.len();
        ours.dedup();
        assert_eq!(ours.len(), n, "a rule is listed once");
        assert_eq!(ours, theirs, "a rule with a severity needs a tier, and a tier needs a rule");
        for (rule, tier, why) in TABLE {
            assert!(["documented", "measured", "anecdote"].contains(tier), "{rule}: unknown tier {tier}");
            assert!(why.len() > 20, "{rule} needs what earns its tier written down");
        }
    }

    #[test]
    fn needs_attention_or_higher_never_rests_on_an_anecdote() {
        for (rule, sev, _) in severity::TABLE {
            if *sev == "warn" || *sev == "problem" {
                let tier = tier_of(rule).unwrap_or_else(|| panic!("{rule} has no tier"));
                assert!(tier == "documented" || tier == "measured", "{rule} is {sev} but its evidence is only {tier}");
            }
        }
    }

    #[test]
    fn an_anecdote_is_only_ever_information() {
        for (rule, tier, _) in TABLE {
            if *tier == "anecdote" {
                assert_eq!(severity::severity_of(rule), Some("info"), "{rule}");
            }
        }
    }
}
