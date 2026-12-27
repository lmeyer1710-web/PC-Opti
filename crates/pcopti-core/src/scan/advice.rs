//! "What you can do" for each rule: one to three safe steps in plain words, each backed by a Microsoft page the
//! person can open. Written by hand, never by the AI. A rule with no primary source says "no known safe fix"
//! and lists no steps. No step is a command, a registry edit or a promise of speed.

use serde::Serialize;

#[derive(Clone, Copy, Debug, Serialize)]
pub struct Link {
    pub title: &'static str,
    pub url: &'static str,
}

#[derive(Clone, Copy, Debug)]
pub struct Advice {
    pub rule: &'static str,
    /// Plain steps, at most three. Empty when there is no known safe fix.
    pub steps: &'static [&'static str],
    /// Where each step comes from: Microsoft's own pages.
    pub links: &'static [Link],
    /// The step is about Lathe's own Undo list, which is its own source.
    pub lathe_own: bool,
}

const NONE: &str = "No known safe fix from a primary source. This does not mean there is nothing to look at.";
/// What anyone can do when there is no sourced fix: nothing risky, and a way to learn more.
const LEARN_MORE: &str = "Note the time it happens and run the scan again to see whether it repeats, or check your PC or device maker's support page for your model.";

const BLUE: Link = Link { title: "Microsoft: troubleshooting Windows unexpected restarts and stop code errors", url: "https://support.microsoft.com/en-us/windows/resolving-blue-screen-errors-in-windows-60b01860-58f2-be66-7516-5c45a66ae3c6" };
const BLUE_PRO: Link = Link { title: "Microsoft Learn: stop error or blue screen troubleshooting", url: "https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/stop-error-or-blue-screen-error-troubleshooting" };
const DUMP: Link = Link { title: "Microsoft Learn: configure system failure and recovery options", url: "https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/configure-system-failure-and-recovery-options" };
const TDR: Link = Link { title: "Microsoft Learn: TDR registry keys (for driver testing)", url: "https://learn.microsoft.com/en-us/windows-hardware/drivers/display/tdr-registry-keys" };
const WLAN_REPORT: Link = Link { title: "Microsoft: analyze the wireless network report", url: "https://support.microsoft.com/en-us/windows/experience/connectivity-networking/analyze-the-wireless-network-report" };
const WLAN_FIX: Link = Link { title: "Microsoft Learn: wireless network connectivity issues troubleshooting", url: "https://learn.microsoft.com/en-us/troubleshoot/windows-client/networking/wireless-network-connectivity-issues-troubleshooting" };
const CHKDSK: Link = Link { title: "Microsoft Learn: chkdsk", url: "https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/chkdsk" };
const VERIFIER: Link = Link { title: "Microsoft Learn: Driver Verifier", url: "https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/verifier" };
const TESTSIGN: Link = Link { title: "Microsoft Learn: test signing", url: "https://learn.microsoft.com/en-us/windows-hardware/drivers/install/test-signing" };
const STARTUP: Link = Link { title: "Microsoft: configure startup applications in Windows", url: "https://support.microsoft.com/en-us/windows/experience/startup-boot/configure-startup-applications-in-windows" };
const FREE_SPACE: Link = Link { title: "Microsoft: free up space for Windows updates", url: "https://support.microsoft.com/en-us/help/4013876" };
const UPDATE_FIX: Link = Link { title: "Microsoft: troubleshoot problems updating Windows", url: "https://support.microsoft.com/en-us/help/10164" };

const WIFI_STEPS: &[&str] = &[
    "Make the Windows wireless network report, which lists each disconnect with its reason.",
    "Read Microsoft's wireless troubleshooting guide for the reason it shows.",
];

pub const ADVICE: &[Advice] = &[
    Advice { rule: "crash.bugcheck", steps: &["Note the stop code from the blue screen or from this report.", "Follow Microsoft's blue screen steps for that code."], links: &[BLUE, BLUE_PRO], lathe_own: false },
    Advice { rule: "crash.power-loss", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "crash.freeze", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "crash.no-evidence", steps: &["Microsoft describes the crash dump options and what each one keeps. Choose one so the next crash leaves a record."], links: &[DUMP], lathe_own: false },
    Advice { rule: "hw.whea-fatal", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "hw.whea-corrected", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "gpu.hang", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "gpu.tdr-override", steps: &["Microsoft says these timeout values are for testing and debugging drivers. If you did not set one for that, it is a setting to review."], links: &[TDR], lathe_own: false },
    Advice { rule: "gpu.throttle", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "wifi.driver-drops", steps: WIFI_STEPS, links: &[WLAN_REPORT, WLAN_FIX], lathe_own: false },
    Advice { rule: "wifi.after-sleep", steps: WIFI_STEPS, links: &[WLAN_REPORT, WLAN_FIX], lathe_own: false },
    Advice { rule: "wifi.power-saving", steps: WIFI_STEPS, links: &[WLAN_REPORT, WLAN_FIX], lathe_own: false },
    Advice { rule: "wifi.new-driver", steps: WIFI_STEPS, links: &[WLAN_REPORT, WLAN_FIX], lathe_own: false },
    Advice { rule: "net.upstream-down", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "svc.disabled", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "boot.nondefault", steps: &["Microsoft says test signing is for driver developers. If you did not turn it on for that, it is a setting to review."], links: &[TESTSIGN], lathe_own: false },
    Advice { rule: "driver.verifier-on", steps: &["Driver Verifier is a testing tool. Microsoft's page explains what it checks and how to stop it."], links: &[VERIFIER], lathe_own: false },
    Advice { rule: "disk.system-low", steps: &["Microsoft's page lists safe ways to free space on the Windows drive, such as Storage settings and Disk Cleanup. Nothing is deleted for you."], links: &[FREE_SPACE], lathe_own: false },
    Advice { rule: "game.anticheat", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "display.refresh-below-max", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "update.repeated-failure", steps: &["Microsoft's page walks through the Windows Update troubleshooter and the common causes of failed installs."], links: &[UPDATE_FIX], lathe_own: false },
    Advice { rule: "disk.errors", steps: &["Back up what matters first.", "Microsoft's chkdsk page describes how to check a drive for errors."], links: &[CHKDSK], lathe_own: false },
    Advice { rule: "disk.health", steps: &["Back up what matters first.", "Microsoft's chkdsk page describes how to check a drive for errors."], links: &[CHKDSK], lathe_own: false },
    Advice { rule: "boot.slower", steps: &["Microsoft describes how to see which apps start with Windows and turn some off."], links: &[STARTUP], lathe_own: false },
    Advice { rule: "battery.worn", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "cpu.firmware-limited", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "ram.speed-below-rated", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "gpu.driver-old", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "saves.documents-onedrive", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "memory.low-virtual", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "memory.low-virtual-repeated", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "defender.game-exclusions", steps: &[], links: &[], lathe_own: false },
    Advice { rule: "self.tweak-suspect", steps: &["Open Restore and log and look at the change Lathe made just before the first failure. It can be undone there."], links: &[], lathe_own: true },
];

/// What the person can do about a rule, or `None` for a rule that has no entry.
pub fn advice_for(rule: &str) -> Option<AdviceView> {
    ADVICE.iter().find(|a| a.rule == rule).map(|a| AdviceView {
        rule: a.rule,
        steps: a.steps.to_vec(),
        links: a.links.to_vec(),
        note: if a.steps.is_empty() { Some(NONE) } else { None },
        learn_more: if a.steps.is_empty() { Some(LEARN_MORE) } else { None },
    })
}

#[derive(Clone, Debug, Serialize)]
pub struct AdviceView {
    pub rule: &'static str,
    pub steps: Vec<&'static str>,
    pub links: Vec<Link>,
    /// "No known safe fix from a primary source..." when there are no steps.
    pub note: Option<&'static str>,
    /// One safe way to learn more, given when there are no steps.
    pub learn_more: Option<&'static str>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scan::severity::TABLE;

    #[test]
    fn every_rule_has_an_entry_and_no_entry_is_for_an_unknown_rule() {
        for (rule, ..) in TABLE {
            assert_eq!(ADVICE.iter().filter(|a| a.rule == *rule).count(), 1, "{rule}");
        }
        for a in ADVICE {
            assert!(TABLE.iter().any(|(r, ..)| *r == a.rule), "{} is not a rule", a.rule);
        }
    }

    #[test]
    fn steps_have_a_primary_source_and_rules_without_one_say_no_known_safe_fix() {
        for a in ADVICE {
            assert!(a.steps.len() <= 3, "{}", a.rule);
            if a.steps.is_empty() {
                assert!(a.links.is_empty(), "{}: links with no steps", a.rule);
                let v = advice_for(a.rule).unwrap();
                assert_eq!(v.note, Some(NONE), "{}", a.rule);
                assert!(v.note.unwrap().starts_with("No known safe fix from a primary source") && v.note.unwrap().contains("not mean there is nothing"), "{}", a.rule);
                assert!(v.learn_more.is_some_and(|l| l.contains("support page") || l.contains("run the scan again")), "{}", a.rule);
            } else {
                assert!(a.lathe_own || !a.links.is_empty(), "{} has steps and no source", a.rule);
                assert!(advice_for(a.rule).unwrap().note.is_none() && advice_for(a.rule).unwrap().learn_more.is_none());
            }
            for l in a.links {
                assert!(l.url.starts_with("https://learn.microsoft.com/en-us/") || l.url.starts_with("https://support.microsoft.com/en-us/"), "{}: {}", a.rule, l.url);
                assert!(!l.url.contains(' ') && !l.url.contains("answers/questions"), "{}: a forum thread is not a primary source", a.rule);
            }
        }
    }

    #[test]
    fn steps_are_plain_words_never_commands_or_speed_promises() {
        for a in ADVICE {
            for s in a.steps {
                let l = s.to_lowercase();
                for bad in ["`", "netsh", "reg add", "regedit", "powershell", "bcdedit", "sfc ", "dism", "chkdsk /", "faster", "boost", "speed up", "fps", "guarantee", "will fix", "http"] {
                    assert!(!l.contains(bad), "{}: {s}", a.rule);
                }
            }
        }
    }
}
