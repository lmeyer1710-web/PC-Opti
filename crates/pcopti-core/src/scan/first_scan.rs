//! What the first scan reads, written as data so the first-scan page cannot drift from the collector.
//!
//! Each item names the collectors (as they are named in `collect.ps1`) that do the reading. The test below fails if
//! a collector exists that no item mentions, or an item names a collector that does not exist, so a new reading
//! cannot be added without the page saying so. `admin` is only "some" where the collector itself says a reading
//! needs administrator rights; nothing has been run on a real PC yet, so everything else says "unverified" and
//! the page must not promise that no admin is needed.

use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanItem {
    /// A short name for what is read, in plain words.
    pub area: &'static str,
    /// One sentence on what is looked at.
    pub reads: &'static str,
    /// "some": part of this needs administrator rights and says "not checked" without them. "unverified": not yet
    /// tested on a real PC, so no promise either way.
    pub admin: &'static str,
    /// The collectors in `collect.ps1` that read it.
    pub collectors: &'static [&'static str],
}

pub const PLAN: &[PlanItem] = &[
    PlanItem { area: "This PC", reads: "Windows version, BIOS, processor, memory and graphics card names and settings.", admin: "unverified", collectors: &["system"] },
    PlanItem { area: "Windows logs", reads: "How far back each Windows log goes, so a quiet log is not mistaken for a healthy PC.", admin: "unverified", collectors: &["logs"] },
    PlanItem { area: "Crashes and restarts", reads: "Blue screens, restarts with no record, crash dumps (their headers only) and graphics driver resets.", admin: "unverified", collectors: &["crash.events", "crash.files", "crash.config"] },
    PlanItem { area: "Reliability history", reads: "Windows' own Reliability Monitor records: which app or part of Windows failed and when (no message text).", admin: "unverified", collectors: &["reliability"] },
    PlanItem { area: "Errors that repeat", reads: "Which Windows errors keep coming back on several days (counts only, no message text).", admin: "unverified", collectors: &["errors.recurring"] },
    PlanItem { area: "Drives", reads: "Each drive's own health report, wear and error counters, and the Windows drive's free space.", admin: "some", collectors: &["storage"] },
    PlanItem { area: "Windows Security exclusions", reads: "Which folders Windows Security skips when it scans, only where they cover a game library (the last two parts of each folder name).", admin: "some", collectors: &["defender"] },
    PlanItem { area: "Parts of this PC", reads: "The model names of the graphics card, monitors, audio, USB controllers, drives and network adapters. Names only: no serial numbers, MAC addresses or IP addresses.", admin: "unverified", collectors: &["devices"] },
    PlanItem { area: "Battery", reads: "Design and full-charge capacity on a laptop.", admin: "unverified", collectors: &["battery"] },
    PlanItem { area: "Start-up times", reads: "How long recent Windows starts took, as Windows recorded it.", admin: "unverified", collectors: &["boot"] },
    PlanItem { area: "Programs that start with Windows", reads: "The programs listed to start with Windows: each entry's name, its file name (not the folder) and who signed the file, read from the file with no online check.", admin: "unverified", collectors: &["startup"] },
    PlanItem { area: "Memory", reads: "How much memory is fitted, how many modules, and the speed it runs at against the speed the modules report.", admin: "unverified", collectors: &["memory"] },
    PlanItem { area: "Wi-Fi", reads: "The adapter and its driver, power settings, and connects and drops with their reason codes (network names are replaced).", admin: "unverified", collectors: &["wifi.adapters", "wifi.events"] },
    PlanItem { area: "Network and power", reads: "Power plan settings, whether network services start, and DNS and address problems Windows logged.", admin: "unverified", collectors: &["net.context"] },
    PlanItem { area: "Graphics card slowdown", reads: "Whether an NVIDIA card says it is slowing itself down right now (only if its own tool is installed).", admin: "unverified", collectors: &["gpu.throttle"] },
];

/// The plan, for the first-scan page.
pub fn first_scan_plan() -> &'static [PlanItem] {
    PLAN
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    fn collector_names() -> BTreeSet<String> {
        let ps = std::fs::read_to_string(std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../pcopti-win/assets/collect.ps1")).unwrap();
        ps.split("$Collectors['").skip(1).map(|p| p.split('\'').next().unwrap().to_string()).collect()
    }

    #[test]
    fn every_collector_is_on_the_page_and_every_page_item_has_a_real_collector() {
        let real = collector_names();
        assert!(real.len() >= 10, "the collector names were found");
        let said: BTreeSet<String> = PLAN.iter().flat_map(|i| i.collectors.iter().map(|c| c.to_string())).collect();
        assert_eq!(real.difference(&said).collect::<Vec<_>>(), Vec::<&String>::new(), "a collector the first-scan page does not mention");
        assert_eq!(said.difference(&real).collect::<Vec<_>>(), Vec::<&String>::new(), "the page names a collector that does not exist");
        let mut once: Vec<&str> = PLAN.iter().flat_map(|i| i.collectors.iter().copied()).collect();
        once.sort();
        let n = once.len();
        once.dedup();
        assert_eq!(once.len(), n, "a collector is listed under one item");
    }

    #[test]
    fn the_page_never_promises_no_admin_and_says_what_it_reads_in_a_sentence() {
        for i in PLAN {
            assert!(i.admin == "some" || i.admin == "unverified", "{}: {}", i.area, i.admin);
            assert!(i.reads.ends_with('.') && i.reads.len() > 25, "{}", i.area);
        }
    }
}
