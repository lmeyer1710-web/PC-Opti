//! Windows-only parts of PC-Opti. On other systems every function returns an error
//! saying so, so the app still builds and the UI falls back to sample data.

pub mod apply_probe;
pub mod bench_conditions;
pub mod collector;
pub mod data_backup;
pub mod dns;
pub mod driver_info;
pub mod disk_report;
pub mod fast_startup;
pub mod failure_log;
pub mod fans;
pub mod drivecounters;
pub mod games;
pub mod gpu_pref;
pub mod health;
pub mod known_list;
pub mod launch;
pub mod netprobe;
pub mod diskfree;
pub mod drivekind;
pub mod monitors;
pub mod pagefile;
pub mod power_plan;
pub mod powershell;
pub mod procs;
pub mod restore;
pub mod saves;
pub mod startup;
pub mod retention;
pub mod secret;
pub mod selfcost;
pub mod shader_cache;
pub mod system;
pub mod updater;
pub mod wake_report;
pub mod vram;
pub mod upscale_apply;
pub mod upscalers;
pub mod wifi;
pub mod telemetry;
pub mod winreg_impl;

pub use pcopti_core::Registry;

#[cfg(not(windows))]
pub const NOT_WINDOWS: &str = "This feature needs Windows.";

/// Local time as "YYYY-MM-DD HH:MM:SS".
pub fn now_local() -> String {
    chrono::Local::now().format("%Y-%m-%d %H:%M:%S").to_string()
}

/// Seconds since 1970 to "YYYY-MM-DD HH:MM:SS" local time; the reverse of `local_to_epoch`.
pub fn epoch_to_local(at: i64) -> String {
    use chrono::TimeZone;
    chrono::Local.timestamp_opt(at, 0).single().map(|d| d.format("%Y-%m-%d %H:%M:%S").to_string()).unwrap_or_default()
}

/// "YYYY-MM-DD HH:MM:SS" local time to seconds since 1970, or None for text that is not that layout.
pub fn local_to_epoch(s: &str) -> Option<i64> {
    use chrono::TimeZone;
    let n = chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%d %H:%M:%S").ok()?;
    chrono::Local.from_local_datetime(&n).earliest().map(|d| d.timestamp())
}

pub fn today_local() -> String {
    chrono::Local::now().format("%Y-%m-%d").to_string()
}
