//! Lathe's own log file in the data folder: read it filtered, copy it as cleaned text, open its folder. Nothing is uploaded.

use pcopti_core::applog::{self, Level};
use std::io::Write;
use std::path::PathBuf;

fn log_path() -> PathBuf {
    crate::journal_path().with_file_name("lathe.log")
}

fn now() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}

fn lines() -> Vec<applog::Line> {
    let file = std::fs::read_to_string(log_path()).unwrap_or_default();
    applog::parse(&file, pcopti_win::local_to_epoch)
}

fn private_names() -> Vec<String> {
    ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect()
}

/// Adds one line. Best effort: a log that cannot be written must never break what Lathe was doing.
pub fn write(level: Level, text: &str) {
    let path = log_path();
    if let Ok(old) = std::fs::read_to_string(&path) {
        if old.len() > applog::MAX_BYTES {
            let _ = pcopti_core::atomic::write(&path, applog::trimmed(&old).as_bytes());
        }
    }
    let line = applog::format_line(&pcopti_win::now_local(), level, text, &private_names());
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(&path) {
        let _ = f.write_all(line.as_bytes());
    }
}

fn parse_level(s: &str) -> Level {
    Level::from_word(&s.to_uppercase()).unwrap_or(Level::Info)
}

/// Log lines at `min_level` ("info", "warn" or "error") or above, newest first, from the last `hours` hours.
#[tauri::command]
pub fn get_app_log(min_level: String, hours: Option<u32>) -> Vec<applog::Line> {
    applog::filter(&lines(), parse_level(&min_level), hours, now())
}

/// The same lines as cleaned text to copy, oldest first.
#[tauri::command]
pub fn copy_app_log(min_level: String, hours: Option<u32>) -> String {
    applog::copy_text(&get_app_log(min_level, hours), pcopti_win::epoch_to_local)
}

/// Opens the folder that holds the log, in Explorer.
#[tauri::command]
pub async fn open_log_folder() -> Result<(), String> {
    let dir = log_path().parent().map(|p| p.to_path_buf()).ok_or("Could not find the data folder.")?;
    crate::blocking(move || pcopti_win::launch::open_dir(&dir).map(|_| ())).await
}
