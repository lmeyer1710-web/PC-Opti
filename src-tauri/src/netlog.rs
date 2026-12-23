//! The network quality log: while it is switched on, probes the router and one outside address
//! every 10 seconds and keeps the answers (numbers and times only, see `pcopti_core::netlog`).
//! Off by default and off until the user turns it on; nothing is sent anywhere but the two pings.

use crate::{blocking, journal_path};
use pcopti_core::netlog::{self, Log, Sample, Summary};
use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::Duration;

const EVERY: Duration = Duration::from_secs(10);
/// The file is written about once a minute while running, and when probing stops.
const SAVE_EVERY: u32 = 6;

static ENABLED: AtomicBool = AtomicBool::new(false);
static RUNNING: AtomicBool = AtomicBool::new(false);
static LOG: Mutex<Option<Log>> = Mutex::new(None);

fn log_path() -> PathBuf {
    journal_path().with_file_name("net-quality-log.json")
}
fn settings_path() -> PathBuf {
    journal_path().with_file_name("net-quality-settings.json")
}

#[derive(Serialize, Deserialize, Default)]
struct Settings {
    enabled: bool,
}

fn unix_now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

/// Loads the log into memory once. A log that cannot be read stops probing instead of being overwritten.
fn with_log<T>(f: impl FnOnce(&mut Log) -> T) -> Result<T, String> {
    let mut g = LOG.lock().map_err(|_| "The network log is busy".to_string())?;
    if g.is_none() {
        *g = Some(Log::try_load(&log_path())?);
    }
    Ok(f(g.as_mut().expect("loaded above")))
}

fn save_log() {
    if let Ok(g) = LOG.lock() {
        if let Some(l) = g.as_ref() {
            let _ = l.save(&log_path());
        }
    }
}

/// Called at app start: resumes probing if the user had it on.
pub(crate) fn start() {
    let on = std::fs::read_to_string(settings_path()).ok().and_then(|s| serde_json::from_str::<Settings>(&s).ok()).is_some_and(|s| s.enabled);
    if on {
        ENABLED.store(true, Ordering::SeqCst);
        spawn_loop();
    }
}

fn spawn_loop() {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| {
        let mut n = 0u32;
        while ENABLED.load(Ordering::SeqCst) {
            let s: Sample = pcopti_win::netprobe::sample(unix_now());
            if with_log(|l| l.push(s)).is_err() {
                // A damaged log file: stop here and leave it as it is.
                ENABLED.store(false, Ordering::SeqCst);
                break;
            }
            n += 1;
            if n % SAVE_EVERY == 0 {
                save_log();
            }
            std::thread::sleep(EVERY);
        }
        save_log();
        RUNNING.store(false, Ordering::SeqCst);
        // Switched back on while this loop was ending: start again.
        if ENABLED.load(Ordering::SeqCst) {
            spawn_loop();
        }
    });
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    enabled: bool,
    /// Why probing is not running although it is switched on (a damaged log file), if so.
    problem: Option<String>,
    /// Which address is pinged, so the screen can say it plainly.
    outside_address: String,
}

fn status_now() -> Status {
    // Once the log is in memory it was readable; otherwise look at the file (a damaged one is reported).
    let loaded = LOG.lock().map_or(false, |g| g.is_some());
    let problem = if loaded { None } else { Log::try_load(&log_path()).err() };
    Status { enabled: ENABLED.load(Ordering::SeqCst) && problem.is_none(), problem, outside_address: pcopti_win::netprobe::OUTSIDE.map(|b| b.to_string()).join(".") }
}

#[tauri::command]
pub async fn netlog_status() -> Result<Status, String> {
    blocking(|| Ok(status_now())).await
}

/// Switches probing on or off, and remembers the choice for the next start.
#[tauri::command]
pub async fn netlog_set_enabled(enabled: bool) -> Result<Status, String> {
    blocking(move || {
        if enabled {
            // A damaged log is reported, not replaced.
            with_log(|_| ())?;
        }
        let path = settings_path();
        if let Some(dir) = path.parent() {
            let _ = std::fs::create_dir_all(dir);
        }
        std::fs::write(&path, serde_json::to_string(&Settings { enabled }).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        ENABLED.store(enabled, Ordering::SeqCst);
        if enabled {
            spawn_loop();
        }
        Ok(status_now())
    })
    .await
}

/// Router and internet figures and outages for the last `hours` hours (1 to 48).
#[tauri::command]
pub async fn netlog_summary(hours: u32) -> Result<Summary, String> {
    blocking(move || {
        let since = unix_now().saturating_sub(hours.clamp(1, 48) as u64 * 3600);
        with_log(|l| netlog::summarize_to(l, since, unix_now()))
    })
    .await
}

/// Deletes the saved samples (the user asked to clear the log).
#[tauri::command]
pub async fn netlog_clear() -> Result<(), String> {
    blocking(|| {
        let mut g = LOG.lock().map_err(|_| "The network log is busy".to_string())?;
        *g = Some(Log::default());
        drop(g);
        match std::fs::remove_file(log_path()) {
            Ok(()) => Ok(()),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(e.to_string()),
        }
    })
    .await
}
