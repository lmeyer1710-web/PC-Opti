//! PC-Opti core: what each registry tweak changes, and a journal that records the
//! value before every write so any change can be undone.
//!
//! Nothing here touches Windows. The registry is reached through the [`Registry`]
//! trait; the app implements it with the real registry and the tests with memory.

pub mod data_backup;
pub mod dns;
pub mod alerts;
pub mod bench;
pub mod game_readiness;
pub mod drivelat;
pub mod app_error;
pub mod applog;
pub mod availability;
pub mod conflicts;
pub mod driver_view;
pub mod app_settings;
pub mod autostart;
pub mod atomic;
pub mod edid;
pub mod disk_report;
pub mod fast_startup;
pub mod data_export;
pub mod failure_log;
pub mod game_tools;
pub mod games;
pub mod manual_games;
pub mod gpu_pref;
pub mod history;
pub mod journal;
pub mod netlog;
pub mod power_plan;
pub mod radar;
pub mod radar_view;
pub mod pagefile;
pub mod parse;
pub mod registry;
pub mod restore_check;
pub mod restore_frequency;
pub mod saves;
pub mod saves_manifest;
pub mod retention;
pub mod scan;
pub mod settings_links;
pub mod schema;
pub mod self_check;
pub mod startup;
pub mod sent_log;
pub mod scan_compare;
pub mod selfcost;
pub mod shader_cache;
pub mod tray;
pub mod tweak_history;
pub mod tweaks;
pub mod updates;
pub mod usb_map;
pub mod wake;
pub mod crash_note;
pub mod vram;
pub mod upscaler_view;
pub mod upscalers;
pub mod watcher;
pub mod whats_new;

pub use journal::{apply, revert, Journal, JournalEntry};
pub use registry::{Hive, MemoryRegistry, RegValue, Registry};
pub use tweaks::{find, status, tweak_defs, RegOp, TweakDef, TweakStatus};

#[cfg(test)]
mod tests;
#[cfg(test)]
mod repair_tests;
#[cfg(test)]
mod repair_tests_extra;
#[cfg(test)]
mod repair_tests_crash;

#[cfg(test)]
mod registry_tests;
mod path_audit;

#[cfg(test)]
mod no_admin;
mod undo_complete;
