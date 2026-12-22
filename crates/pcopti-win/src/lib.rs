//! Windows-only parts of PC-Opti. On other systems every function returns an error
//! saying so, so the app still builds and the UI falls back to sample data.

pub mod apply_probe;
pub mod collector;
pub mod driver_info;
pub mod disk_report;
pub mod fans;
pub mod games;
pub mod gpu_pref;
pub mod health;
pub mod launch;
pub mod power_plan;
pub mod powershell;
pub mod procs;
pub mod restore;
pub mod retention;
pub mod secret;
pub mod selfcost;
pub mod shader_cache;
pub mod system;
pub mod updater;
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

pub fn today_local() -> String {
    chrono::Local::now().format("%Y-%m-%d").to_string()
}
