//! The rules. Each one reads facts and says "this fired, and here is the evidence", or says nothing.
//! There is no scoring and no AI: the same facts always give the same findings.
//!
//! What a rule does not do: a fact that was not read (denied, timed out, missing) never counts as "fine".
//! The rule stays quiet and the fact is listed in `not_checked` so the report can say so.

use super::fact::{FactFile, Facts, Record, Time};
use serde::Serialize;

const DAY: i64 = 86_400;
const HOUR: i64 = 3_600;
const MINUTE: i64 = 60;
/// How far back event facts are looked at. The collector's window is the same.
const WINDOW_DAYS: i64 = 30;

/// Driver-side Wi-Fi disconnect reasons (WLAN ReasonCode, decimal): the driver or the radio gave up, the user did not.
const DRIVER_REASONS: [&str; 4] = ["229378", "229387", "229388", "229391"];

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Finding {
    /// Stable id of the rule, such as `wifi.driver-drops`.
    pub rule: &'static str,
    /// Facts behind it. `id` means the whole fact; `id@N` means record N of an event fact (newest first).
    pub evidence: Vec<String>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub findings: Vec<Finding>,
    /// Setting ids that meet the rule-based part of the automatic-fix test (plan section 9). The app still has
    /// to check the live conditions: no game running, no restart pending, restore point possible and so on.
    pub automatic_fixes: Vec<String>,
    /// Sorted ids of facts that were needed but not read. These are "not checked", never "passed".
    pub not_checked: Vec<String>,
    /// Sorted ids of facts that at least one rule looked at. A fact that was read but is not here was collected
    /// and never judged, so it must not be counted as a passed check.
    pub evaluated: Vec<String>,
}

/// Run every rule on one scan. `now` is when the scan is judged, in seconds since 1970 UTC.
pub fn evaluate(file: &FactFile, now: Time) -> Report {
    evaluate_touching(file, now).0
}

/// Like [`evaluate`], and also the ids of the facts the rules looked at (not the ones only listed as not
/// checked afterwards). The coverage test uses it to keep `coverage::EVALUATED` true.
pub fn evaluate_touching(file: &FactFile, now: Time) -> (Report, Vec<String>) {
    let f = Facts::new(file, now);
    let mut findings = Vec::new();
    for rule in [
        crash_bugcheck,
        crash_power_loss,
        crash_freeze,
        crash_no_evidence,
        hw_whea_fatal,
        hw_whea_corrected,
        gpu_hang,
        gpu_tdr_override,
        gpu_throttle,
        wifi_driver_drops,
        wifi_after_sleep,
        wifi_power_saving,
        wifi_new_driver,
        net_upstream_down,
        svc_disabled,
        boot_nondefault,
        driver_verifier_on,
        disk_errors,
        disk_health,
        boot_slower,
        battery_worn,
        game_anticheat,
        self_tweak_suspect,
        low_virtual_memory,
        display_refresh_below_max,
        update_repeated_failure,
        disk_system_low,
        defender_game_exclusions,
        documents_in_onedrive,
        cpu_firmware_limited,
        ram_below_rated,
        gpu_driver_old,
    ] {
        if let Some(x) = rule(&f) {
            findings.push(x);
        }
    }
    let fixes = automatic_fixes(&f, &findings);
    // Taken before the not-checked list is built: listing what could not be read is not judging it.
    let touched = f.touched();
    let not_checked = not_checked(&f);
    (Report { automatic_fixes: fixes, not_checked, findings, evaluated: touched.clone() }, touched)
}

fn finding(rule: &'static str, evidence: Vec<String>) -> Option<Finding> {
    Some(Finding { rule, evidence })
}

fn refs(id: &str, recs: &[Record]) -> Vec<String> {
    recs.iter().map(|r| format!("{id}@{}", r.index)).collect()
}

// ---- crashes ----

fn code<'a>(r: &'a Record, key: &str) -> Option<&'a str> {
    r.data.get(key).map(|s| s.as_str())
}

/// Event 41 records that carry a stop code (the code is decimal; 0 means no blue screen was recorded).
fn k41_bugchecks(f: &Facts) -> Vec<Record> {
    f.records("crash.unclean_restart", WINDOW_DAYS).into_iter().filter(|r| code(r, "BugcheckCode").is_some_and(|c| c != "0")).collect()
}

/// Restarts with no stop code and no power-button press. A missing field is not a 0: older Windows versions
/// did not write the button time, and then nothing can be said.
fn k41_power_loss(f: &Facts) -> Vec<Record> {
    f.records("crash.unclean_restart", WINDOW_DAYS)
        .into_iter()
        .filter(|r| code(r, "BugcheckCode") == Some("0") && code(r, "PowerButtonTimestamp") == Some("0"))
        .collect()
}

fn crash_bugcheck(f: &Facts) -> Option<Finding> {
    let k41 = k41_bugchecks(f);
    let wer = f.records("crash.bugcheck", WINDOW_DAYS);
    if k41.is_empty() && wer.is_empty() {
        return None;
    }
    // The same blue screen shows in two logs; the rule fires once, and cites every record in the window.
    let mut ev = refs("crash.unclean_restart", &k41);
    ev.extend(refs("crash.bugcheck", &wer));
    finding("crash.bugcheck", ev)
}

fn crash_power_loss(f: &Facts) -> Option<Finding> {
    let loss = k41_power_loss(f);
    if loss.len() < 2 {
        return None;
    }
    finding("crash.power-loss", refs("crash.unclean_restart", &loss))
}

/// Code 0 but the power button was held: the PC hung and the user forced it off.
fn crash_freeze(f: &Facts) -> Option<Finding> {
    let hung: Vec<Record> = f
        .records("crash.unclean_restart", WINDOW_DAYS)
        .into_iter()
        .filter(|r| code(r, "BugcheckCode") == Some("0") && code(r, "PowerButtonTimestamp").is_some_and(|t| t != "0"))
        .collect();
    if hung.len() < 2 {
        return None;
    }
    finding("crash.freeze", refs("crash.unclean_restart", &hung))
}

/// Dumps are off, or Windows said it could not set them up: the next crash would leave nothing to read.
fn crash_no_evidence(f: &Facts) -> Option<Finding> {
    if f.number("crash.config.dump_type") == Some(0) {
        return finding("crash.no-evidence", vec!["crash.config.dump_type".into()]);
    }
    let failed = f.records("crash.dump_setup_failed", WINDOW_DAYS);
    if !failed.is_empty() {
        return finding("crash.no-evidence", refs("crash.dump_setup_failed", &failed));
    }
    None
}

// ---- hardware ----

fn hw_whea_fatal(f: &Facts) -> Option<Finding> {
    let mut ev = Vec::new();
    for n in [18, 20, 46] {
        let id = format!("hw.whea#{n}");
        ev.extend(refs(&id, &f.records(&id, WINDOW_DAYS)));
    }
    if ev.is_empty() { None } else { finding("hw.whea-fatal", ev) }
}

/// Three or more corrected errors in a week. Errors within a minute after boot are the firmware starting up.
fn hw_whea_corrected(f: &Facts) -> Option<Finding> {
    let boot = f.time("sys.boot_time");
    // Events 17, 19 and 47 all say "A corrected hardware error has occurred" (19: processor, 47: memory; 17: PCIe).
    // Source: that event text, as Windows logs it. Microsoft's WHEA documentation describes corrected errors but does
    // not list event IDs, so the IDs are unsourced there. Information only: nothing is predicted, and a part is never named.
    let mut ev = Vec::new();
    let mut n = 0;
    for id in ["hw.whea#17", "hw.whea#19", "hw.whea#47"] {
        let k = f.records(id, 7).into_iter().filter(|r| !boot.is_some_and(|b| (0..=MINUTE).contains(&(r.at - b)))).count();
        if k > 0 {
            ev.push(id.to_string());
        }
        n += k;
    }
    if n >= 3 { finding("hw.whea-corrected", ev) } else { None }
}

fn gpu_hang(f: &Facts) -> Option<Finding> {
    if f.records("gpu.timeout", 7).len() >= 3 { finding("gpu.hang", vec!["gpu.timeout".into()]) } else { None }
}

/// A TDR override may be deliberate, so this is a question to the user, never an automatic change.
fn gpu_tdr_override(f: &Facts) -> Option<Finding> {
    for id in ["gpu.config.tdr_delay", "gpu.config.tdr_level"] {
        if f.value(id).is_some() {
            return finding("gpu.tdr-override", vec![id.into()]);
        }
    }
    None
}

/// What the card said at the moment of the scan. A thermal slowdown or a power brake means it was holding itself back
/// because of heat or a power fault. A power cap alone is normal under load, idle clocks are not a limit, and the
/// general `hw_slowdown` bit can also appear during a clock change, so none of those count.
const THROTTLE_REASONS: [&str; 3] = ["thermal_hw", "thermal_sw", "power_brake"];

fn gpu_throttle(f: &Facts) -> Option<Finding> {
    let mut ids: Vec<&str> = f.ids().copied().filter(|id| id.starts_with("gpu.throttle#")).collect();
    ids.sort();
    let hit: Vec<String> = ids
        .into_iter()
        .filter(|id| f.fresh(id, FRESH))
        .filter(|id| f.value(id).and_then(|v| v.as_array()).is_some_and(|a| a.iter().any(|r| r.as_str().is_some_and(|r| THROTTLE_REASONS.contains(&r)))))
        .map(|s| s.to_string())
        .collect();
    if hit.is_empty() { None } else { finding("gpu.throttle", hit) }
}

// ---- Wi-Fi ----

fn drops(f: &Facts) -> Vec<Record> {
    f.records("wifi.disconnected", WINDOW_DAYS)
}

/// "Most" needs a real sample: at least five drops, and more than half of them.
fn most(part: usize, all: usize) -> bool {
    all >= 5 && part * 2 > all
}

/// Drops that began within two minutes after the PC woke up.
fn slept(f: &Facts, drops: &[Record]) -> usize {
    let wakes = f.records("power.resume", WINDOW_DAYS);
    drops.iter().filter(|d| wakes.iter().any(|w| (0..=2 * MINUTE).contains(&(d.at - w.at)))).count()
}

/// Whether the drop rate after the newest Wi-Fi driver install is at least double the rate before it.
fn rate_rose(f: &Facts, drops: &[Record]) -> bool {
    let Some(inst) = f.records("wifi.driver_installed", WINDOW_DAYS).first().map(|r| r.at) else { return false };
    let t = f.now - inst; // age of the install in seconds
    if t <= 0 {
        return false;
    }
    // The quiet period before the install must be known: the Wi-Fi log has to reach back at least a week before it.
    // A log that starts later says nothing about the rate before, which is unknown and not zero.
    match f.time("log.oldest#wlan") {
        Some(oldest) if inst - oldest >= 7 * DAY => {}
        _ => return false,
    }
    let before = drops.iter().filter(|d| d.at < inst).count() as f64 / ((WINDOW_DAYS * DAY - t) as f64 / DAY as f64).max(1.0);
    let after = drops.iter().filter(|d| d.at >= inst).count();
    after >= 5 && after as f64 / (t as f64 / DAY as f64) >= 2.0 * before
}

fn wifi_driver_drops(f: &Facts) -> Option<Finding> {
    let d = drops(f);
    let by_driver = d.iter().filter(|r| code(r, "ReasonCode").is_some_and(|c| DRIVER_REASONS.contains(&c))).count();
    if !most(by_driver, d.len()) {
        return None;
    }
    // The reason code alone is the driver's report, not proof. A second sign is needed: the adapter reset
    // itself, or the drops started after a driver change.
    let reset = !f.records("wifi.adapter_reset", WINDOW_DAYS).is_empty();
    let rose = rate_rose(f, &d);
    if !reset && !rose {
        return None;
    }
    let mut ev = vec!["wifi.disconnected".to_string()];
    if reset {
        ev.push("wifi.adapter_reset".into());
    }
    if rose {
        ev.push("wifi.driver_installed@0".into());
    }
    finding("wifi.driver-drops", ev)
}

fn wifi_after_sleep(f: &Facts) -> Option<Finding> {
    let d = drops(f);
    if most(slept(f, &d), d.len()) { finding("wifi.after-sleep", vec!["wifi.disconnected".into(), "power.resume".into()]) } else { None }
}

fn wifi_power_saving(f: &Facts) -> Option<Finding> {
    // Adapters are numbered by the collector; check every one it wrote.
    let on: Vec<String> = f.ids().filter(|id| id.starts_with("wifi.adapter.power_off_allowed#") && f.text(id) == Some("Enabled")).map(|s| s.to_string()).collect();
    let d = drops(f);
    if on.is_empty() || !most(slept(f, &d), d.len()) {
        return None;
    }
    let mut ev = on;
    ev.sort();
    ev.push("wifi.disconnected".into());
    finding("wifi.power-saving", ev)
}

fn wifi_new_driver(f: &Facts) -> Option<Finding> {
    if rate_rose(f, &drops(f)) { finding("wifi.new-driver", vec!["wifi.driver_installed@0".into(), "wifi.disconnected".into()]) } else { None }
}

/// Watch mode logs, at the moment of a Wi-Fi drop, whether the router and an outside address answered a probe.
/// If either did not, the fault is upstream of the adapter and its settings. A probe counts only if it was read
/// in this scan (same freshness as the fix gate) and was observed within the 30-day window: a missing,
/// unreadable, undated or old probe says nothing.
fn net_upstream_down(f: &Facts) -> Option<Finding> {
    let down: Vec<String> = ["watch.router_ok", "watch.internet_ok"]
        .into_iter()
        .filter(|id| f.flag(id) == Some(false) && f.fresh(id, FRESH) && f.observed_within(id, WINDOW_DAYS))
        .map(|s| s.to_string())
        .collect();
    if down.is_empty() { None } else { finding("net.upstream-down", down) }
}

// ---- settings ----

fn svc_disabled(f: &Facts) -> Option<Finding> {
    let mut ev: Vec<String> = f.ids().filter(|id| id.starts_with("svc.start#") && f.number(id) == Some(4)).map(|s| s.to_string()).collect();
    ev.sort();
    if ev.is_empty() { None } else { finding("svc.disabled", ev) }
}

fn boot_nondefault(f: &Facts) -> Option<Finding> {
    if f.flag("boot.option#testsigning") == Some(true) { finding("boot.nondefault", vec!["boot.option#testsigning".into()]) } else { None }
}

fn driver_verifier_on(f: &Facts) -> Option<Finding> {
    let on = f.value("driver.verifier.drivers").and_then(|v| v.as_array()).is_some_and(|a| !a.is_empty());
    if on { finding("driver.verifier-on", vec!["driver.verifier.drivers".into()]) } else { None }
}

fn disk_errors(f: &Facts) -> Option<Finding> {
    if f.records("disk.event#153", 7).len() >= 3 { finding("disk.errors", vec!["disk.event#153".into()]) } else { None }
}

fn median(mut v: Vec<i64>) -> i64 {
    v.sort_unstable();
    v[v.len() / 2]
}

/// The newest three starts took at least half as long again as the earlier ones in the window, and at least
/// 20 seconds more. Uses medians so one odd start moves nothing, and needs three earlier starts to compare with.
/// It says it got slower, never why.
fn boot_slower(f: &Facts) -> Option<Finding> {
    // Newest first. A record with no readable BootTime (milliseconds) is left out.
    // Sorted here by time: the order of records in a file is whatever the collector got from Windows.
    let mut starts: Vec<(Time, i64)> = f.records("boot.time", WINDOW_DAYS).iter().filter_map(|r| Some((r.at, code(r, "BootTime")?.parse::<i64>().ok()?))).filter(|(_, t)| *t > 0).collect();
    starts.sort_by(|a, b| b.0.cmp(&a.0));
    let times: Vec<i64> = starts.into_iter().map(|(_, t)| t).collect();
    if times.len() < 6 {
        return None;
    }
    let (recent, earlier) = (median(times[..3].to_vec()), median(times[3..].to_vec()));
    if recent * 2 >= earlier * 3 && recent - earlier >= 20_000 { finding("boot.slower", vec!["boot.time".into()]) } else { None }
}

/// What the drive says about itself. No prediction: a drive can fail with no warning, and a quiet answer here
/// is "nothing reported", never "this drive is fine". Per drive (numbered by the collector, no names):
/// the health status is Warning or Unhealthy, uncorrected read/write errors were counted, or 90% or more of
/// the rated write endurance is used.
fn disk_health(f: &Facts) -> Option<Finding> {
    let mut ev: Vec<String> = Vec::new();
    for id in f.ids() {
        let bad = if id.starts_with("disk.health#") {
            f.text(id).is_some_and(|h| matches!(h, "Warning" | "Unhealthy"))
        } else if id.starts_with("disk.media_errors#") {
            f.number(id).is_some_and(|n| n > 0)
        } else if id.starts_with("disk.wear#") {
            f.number(id).is_some_and(|n| n >= 90)
        } else if id.starts_with("disk.latency_max_ms#") {
            // Microsoft's own note: a single request over 10 seconds is worth a look.
            f.number(id).is_some_and(|n| n > 10_000)
        } else {
            false
        };
        if bad {
            ev.push(id.to_string());
        }
    }
    ev.sort();
    if ev.is_empty() { None } else { finding("disk.health", ev) }
}

/// A graphics driver whose build date is a year or more before the scan. The date is the one Windows records for the
/// installed driver (Win32_VideoController.DriverDate). A year is Lathe's own cut-off, not a Microsoft or maker rule.
/// This only says the date; it does not say a newer driver exists for this card, that it would help, or that anything is
/// wrong. Microsoft's own basic and virtual adapters are skipped because their dates are fixed and old.
pub const GPU_DRIVER_OLD_DAYS: i64 = 365;

fn gpu_driver_old(f: &Facts) -> Option<Finding> {
    let mut ev: Vec<String> = Vec::new();
    let mut ids: Vec<&str> = f.ids().map(|i| *i).filter(|i| i.starts_with("sys.gpu.driver_date#")).collect();
    ids.sort_unstable();
    for id in ids {
        let alias = id.trim_start_matches("sys.gpu.driver_date#");
        if f.text(&format!("sys.gpu.name#{alias}")).is_some_and(|n| n.to_ascii_lowercase().contains("microsoft")) {
            continue;
        }
        let Some(date) = f.time(id) else { continue };
        let now = f.now;
        if date <= now && (now - date) / 86_400 >= GPU_DRIVER_OLD_DAYS {
            ev.push(id.to_string());
        }
    }
    if ev.is_empty() { None } else { finding("gpu.driver-old", ev) }
}

/// Memory runs at least a tenth slower than the speed its modules report. Information only: the modules'
/// "reported" speed may be the standard one, and a faster profile (XMP, EXPO) is the maker's and the person's
/// call. Needs both readings; a blank is never treated as 0.
fn ram_below_rated(f: &Facts) -> Option<Finding> {
    let (cfg, rated) = ("ram.configured_mts", "ram.rated_mts");
    let (c, r) = (f.number(cfg)?, f.number(rated)?);
    if !(c > 0 && r > 0 && c * 10 <= r * 9 && f.fresh(cfg, FRESH) && f.fresh(rated, FRESH)) {
        return None;
    }
    finding("ram.speed-below-rated", vec![cfg.to_string(), rated.to_string()])
}

/// Resource-Exhaustion-Detector event 2004: "Windows successfully diagnosed a low virtual memory condition" (Microsoft
/// Learn, Event ID 2004 - Resource Exhaustion Detector). One in 30 days is information; three or more is worth a look.
/// It never says which program used the memory and never says the page file is the cause: it points at the page-file
/// setting only as a place to check.
fn low_virtual_memory(f: &Facts) -> Option<Finding> {
    let recs = f.records("mem.low_virtual", 30);
    if recs.is_empty() {
        return None;
    }
    let rule = if recs.len() >= 3 { "memory.low-virtual-repeated" } else { "memory.low-virtual" };
    let mut ev = refs("mem.low_virtual", &recs);
    if f.value("crash.config.page_files").is_some() {
        ev.push("crash.config.page_files".into());
    }
    finding(rule, ev)
}

/// Whole hertz, from thousandths of a hertz: 143 981 and 144 000 are both "144 Hz" to a person.
fn whole_hz(millihz: i64) -> i64 {
    (millihz + 500) / 1000
}

/// A monitor runs at a lower refresh rate than the highest one Windows lists for it at the same size. Both numbers
/// must have been read; a blank one is "not known", never a pass and never a finding. Each monitor is judged alone.
fn display_refresh_below_max(f: &Facts) -> Option<Finding> {
    let mut ev: Vec<String> = Vec::new();
    let mut ids: Vec<&str> = f.ids().copied().filter(|id| id.starts_with("display.refresh_millihz#")).collect();
    ids.sort();
    for id in ids {
        let which = &id["display.refresh_millihz#".len()..];
        let max_id = format!("display.max_refresh_millihz#{which}");
        if let (Some(cur), Some(max)) = (f.number(id), f.number(&max_id)) {
            if cur > 0 && whole_hz(cur) < whole_hz(max) {
                ev.push(id.to_string());
                ev.push(max_id);
            }
        }
    }
    if ev.is_empty() { None } else { finding("display.refresh-below-max", ev) }
}

/// WindowsUpdateClient event 20, "Installation failure: Windows failed to install the following update with error",
/// three or more times in 14 days (Microsoft Learn archive, "Event ID 20 - WUA Update Installation", Windows Server
/// 2008 page dated 2010-02-02, the only Microsoft page found for the id; the event is still logged by current Windows,
/// which that page does not say). Counts failed attempts, not different updates: one stuck update retried daily counts
/// each time. It says updates failed to install, never why, and promises nothing about fixing it.
/// Info level only, because the source is weak: raise it only after a real scan shows event 20 on a current PC.
fn update_repeated_failure(f: &Facts) -> Option<Finding> {
    if f.records("update.install_failed", 14).len() >= 3 { finding("update.repeated-failure", vec!["update.install_failed".into()]) } else { None }
}

/// Free space on the Windows drive, in whole GB, below what Microsoft says updates typically need: "feature updates
/// require 6 GB - 11 GB or more of free space, while quality updates require 2 GB - 3 GB or more" (Microsoft Support,
/// "Free up space for Windows updates", page read 2026-12-22). 11 GB is the top of the feature-update range. This says
/// space is tight for updating, never that anything is broken or slow; a fact that could not be read does not fire.
pub const SYSTEM_FREE_LOW_GB: i64 = 11;

fn disk_system_low(f: &Facts) -> Option<Finding> {
    if f.number("disk.system_free_gb").is_some_and(|gb| gb < SYSTEM_FREE_LOW_GB) { finding("disk.system-low", vec!["disk.system_free_gb".into()]) } else { None }
}

/// Windows Security is told not to scan one or more folders inside a game library (Steam, Epic, GOG, Xbox and similar).
/// Many people add these on purpose to stop a game stuttering or a mod being removed. A folder that is not scanned is
/// not looked at, so a harmful file put there would not be caught; this says only that the exclusion exists. It never
/// asks anyone to remove it, and never says the exclusion is wrong. Windows shows the list only to an administrator:
/// without admin the fact is denied and this stays silent and the report says it was not checked.
fn defender_game_exclusions(f: &Facts) -> Option<Finding> {
    let n = f.value("defender.exclusions")?.get("game_folders")?.as_array().map_or(0, |a| a.len());
    if n > 0 { finding("defender.game-exclusions", vec!["defender.exclusions".into()]) } else { None }
}

/// The Documents folder is inside OneDrive (Known Folder Move). Many games keep saves under Documents, and a synced
/// folder can hold a save back while it uploads or make a second copy when two PCs disagree. This says where the
/// folder is, never that a save is at risk, and it is unverified on a real PC. Only yes or no is read: the path has the
/// user name in it and is not kept.
fn documents_in_onedrive(f: &Facts) -> Option<Finding> {
    if f.flag("sys.documents_in_onedrive") == Some(true) { finding("saves.documents-onedrive", vec!["sys.documents_in_onedrive".into()]) } else { None }
}

/// Kernel-Processor-Power event 37: "The speed of processor x in group y is being limited by system firmware"
/// (a Warning; Microsoft Learn, "Kernel processor power Event ID 37", updated 2026-02-12, a Windows Server 2016 page
/// that says the platform decided the OS cannot use part of the frequency range). It shows only when repeated, three
/// or more times in the last 7 days, because a single one is common and means little. It never goes above "info" and
/// predicts nothing: it says the firmware limited the processor, not why, and not how much it costs.
fn cpu_firmware_limited(f: &Facts) -> Option<Finding> {
    if f.records("cpu.firmware_limited", 7).len() >= 3 { finding("cpu.firmware-limited", vec!["cpu.firmware_limited".into()]) } else { None }
}

/// A laptop battery that now holds under 70% of the charge it was designed for. Both readings must be sane:
/// a zero, or a full charge above the design, is a failed read and says nothing. A battery's wear is normal
/// ageing, so this is information and never a fault.
fn battery_worn(f: &Facts) -> Option<Finding> {
    let (design, full) = (f.number("battery.design_capacity")?, f.number("battery.full_capacity")?);
    if design <= 0 || full <= 0 || full > design {
        return None;
    }
    if full * 10 < design * 7 { finding("battery.worn", vec!["battery.design_capacity".into(), "battery.full_capacity".into()]) } else { None }
}

/// Some online games refuse to start unless Secure Boot is on and a TPM 2.0 is present. Only a fact that was
/// read as "off" or "absent" counts: Secure Boot "not set" is a PC in legacy BIOS mode, which is not the same
/// as off, and a TPM query that was denied says nothing. This is explained, never changed: a wrong BIOS
/// change can leave a PC unable to start.
fn game_anticheat(f: &Facts) -> Option<Finding> {
    let mut ev = Vec::new();
    if f.number("sys.secure_boot") == Some(0) {
        ev.push("sys.secure_boot".to_string());
    }
    if f.flag("sys.tpm.present") == Some(false) {
        ev.push("sys.tpm.present".to_string());
    } else if f.flag("sys.tpm.present") == Some(true) && f.text("sys.tpm.version").is_some_and(|v| !v.starts_with("2.")) {
        ev.push("sys.tpm.version".to_string());
    }
    if ev.is_empty() { None } else { finding("game.anticheat", ev) }
}


/// The first failure came within 72 hours after a change PC-Opti made. This is a flag to look, not a verdict.
fn self_tweak_suspect(f: &Facts) -> Option<Finding> {
    let mut fails: Vec<(Time, String)> = Vec::new();
    let bug = k41_bugchecks(f);
    let wer = f.records("crash.bugcheck", WINDOW_DAYS);
    fails.extend(bug.iter().map(|r| (r.at, format!("crash.unclean_restart@{}", r.index))));
    fails.extend(wer.iter().map(|r| (r.at, format!("crash.bugcheck@{}", r.index))));
    let loss = k41_power_loss(f);
    if loss.len() > 1 {
        fails.extend(loss.iter().map(|r| (r.at, format!("crash.unclean_restart@{}", r.index))));
    }
    let (first_at, first_ref) = fails.iter().min_by_key(|(at, _)| *at)?.clone();
    let change = f.records("journal.change", WINDOW_DAYS).into_iter().find(|j| j.at < first_at && first_at - j.at <= 72 * HOUR)?;
    finding("self.tweak-suspect", vec![format!("journal.change@{}", change.index), first_ref])
}

// ---- automatic fixes ----

/// Services whose disabled state is fixed without asking (plan section 9). Any other disabled service is a question.
/// How old a fact may be and still count as read in this scan. A scan takes well under a minute.
const FRESH: i64 = HOUR;

const AUTO_SERVICES: [&str; 3] = ["Dhcp", "Dnscache", "EventLog"];

fn automatic_fixes(f: &Facts, findings: &[Finding]) -> Vec<String> {
    // Not managed by an organisation: both facts must have been read, and say "no". Unknown counts as managed.
    let managed_known_free = f.flag("sys.domain_joined") == Some(false) && f.number("sys.mdm_enrollments") == Some(0);
    if !managed_known_free {
        return vec![];
    }
    // A drive that reports errors blocks every automatic fix: a restore point means heavy writing (condition 10).
    if findings.iter().any(|x| x.rule == "disk.errors" || x.rule == "disk.health") {
        return vec![];
    }
    // The facts must have been read in this scan, not carried over from an earlier one (condition 2).
    if !(f.fresh("sys.domain_joined", FRESH) && f.fresh("sys.mdm_enrollments", FRESH)) {
        return vec![];
    }
    // A fact the policy sets is not ours to change (condition 5). `policy` is null for most settings today, so
    // for those the two machine facts above are the guard; "unknown" is not treated as "set".
    let allowed = |id: &str| f.fresh(id, FRESH) && f.get(id).is_some_and(|x| matches!(x.policy.as_deref(), None | Some("none")));
    let mut out = Vec::new();
    for x in findings {
        match x.rule {
            "svc.disabled" => {
                for id in &x.evidence {
                    if id.strip_prefix("svc.start#").is_some_and(|s| AUTO_SERVICES.contains(&s)) && allowed(id) {
                        out.push(id.clone());
                    }
                }
            }
            // Dumps off, and a page file exists to write them to.
            "crash.no-evidence" if f.number("crash.config.dump_type") == Some(0) => {
                let page_file = f.value("crash.config.page_files").and_then(|v| v.as_array()).is_some_and(|a| !a.is_empty());
                if page_file && allowed("crash.config.dump_type") && f.fresh("crash.config.page_files", FRESH) {
                    out.push("crash.dump_type".into());
                }
            }
            _ => {}
        }
    }
    out
}

// ---- what could not be checked ----

/// Facts every scan must hold. A missing one means a collector did not finish, and is reported as not checked.
const REQUIRED: &[&str] = &[
    "sys.windows.build", "sys.cpu.name", "sys.boot_time", "sys.has_battery", "log.oldest#system", "log.oldest#application",
    "log.oldest#wlan", "log.oldest#pnp", "crash.config.dump_type", "crash.config.page_files", "crash.unclean_restart",
    "crash.bugcheck", "crash.dump_setup_failed", "crash.dump_count", "hw.whea#17", "hw.whea#18", "hw.whea#19", "hw.whea#20",
    "hw.whea#46", "hw.whea#47", "gpu.timeout", "disk.event#153", "journal.change", "gpu.config.tdr_level", "gpu.config.tdr_delay",
    "boot.option#testsigning", "driver.verifier.drivers", "svc.start#Dhcp", "svc.start#Dnscache", "power.resume", "wifi.adapter_count",
];
/// Needed only when the PC has a Wi-Fi adapter (or it is not known that it has none).
const REQUIRED_WIFI: &[&str] = &[
    "svc.start#WlanSvc", "svc.start#NlaSvc", "wifi.power_plan_saving#ac", "wifi.disconnected", "wifi.adapter_reset", "wifi.driver_installed",
];

fn not_checked(f: &Facts) -> Vec<String> {
    let wifi = f.number("wifi.adapter_count") != Some(0);
    let mut out: Vec<String> = f.unread_ids();
    for id in REQUIRED.iter().chain(if wifi { REQUIRED_WIFI } else { &[] }.iter()) {
        if !f.exists(id) {
            out.push(id.to_string());
        }
    }
    // A driver install is there but the Wi-Fi log is too short to say what came before it.
    if let Some(inst) = f.records("wifi.driver_installed", WINDOW_DAYS).first() {
        if !f.time("log.oldest#wlan").is_some_and(|o| inst.at - o >= 7 * DAY) {
            out.push("wifi.driver_installed".into());
        }
    }
    out.sort();
    out.dedup();
    out
}
