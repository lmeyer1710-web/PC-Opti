//! The drive latency timeline: while it is switched on, reads Windows' own disk counters every
//! 30 seconds and keeps numbers and times only (see `pcopti_core::drivelat`). Off by default;
//! nothing is installed, nothing leaves the PC.

use crate::{blocking, journal_path};
use pcopti_core::drivelat::{self, DriveView, Log};
use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::Duration;

const EVERY: Duration = Duration::from_secs(30);
/// The file is written about every five minutes while running, and when sampling stops.
const SAVE_EVERY: u32 = 10;

static ENABLED: AtomicBool = AtomicBool::new(false);
static RUNNING: AtomicBool = AtomicBool::new(false);
static LOG: Mutex<Option<Log>> = Mutex::new(None);
/// Why sampling stopped by itself (counters not available), shown in the status.
static PROBLEM: Mutex<Option<String>> = Mutex::new(None);
/// This many failed readings in a row stop sampling.
const MAX_FAILURES: u32 = 5;

fn set_problem(p: Option<String>) {
    if let Ok(mut g) = PROBLEM.lock() {
        *g = p;
    }
}

fn log_path() -> PathBuf {
    journal_path().with_file_name("drive-latency-log.json")
}
fn settings_path() -> PathBuf {
    journal_path().with_file_name("drive-latency-settings.json")
}

#[derive(Serialize, Deserialize, Default)]
struct Settings {
    enabled: bool,
}

fn unix_now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

/// Loads the log into memory once. A log that cannot be read stops sampling instead of being overwritten.
fn with_log<T>(f: impl FnOnce(&mut Log) -> T) -> Result<T, String> {
    let mut g = LOG.lock().map_err(|_| "The drive log is busy".to_string())?;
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

/// Called at app start: resumes sampling if the user had it on.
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
        // The counter query is opened here, on the thread that uses it.
        match pcopti_win::drivecounters::Reader::new() {
            Ok(mut reader) => {
                let (mut n, mut failures) = (0u32, 0u32);
                while ENABLED.load(Ordering::SeqCst) {
                    match reader.read(unix_now()) {
                        Ok(Some(s)) => {
                            failures = 0;
                            if with_log(|l| l.push(s)).is_err() {
                                // A damaged log file: stop here and leave it as it is.
                                ENABLED.store(false, Ordering::SeqCst);
                                break;
                            }
                            n += 1;
                            if n % SAVE_EVERY == 0 {
                                save_log();
                            }
                        }
                        // The first reading only primes the rate counters.
                        Ok(None) => {}
                        Err(e) => {
                            failures += 1;
                            if failures >= MAX_FAILURES {
                                set_problem(Some(format!("Drive latency stopped: {e}")));
                                ENABLED.store(false, Ordering::SeqCst);
                                break;
                            }
                        }
                    }
                    std::thread::sleep(EVERY);
                }
            }
            Err(e) => {
                set_problem(Some(format!("Drive latency could not start: {e}")));
                ENABLED.store(false, Ordering::SeqCst);
            }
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
    /// Why sampling is not running although it is switched on (a damaged log file), if so.
    problem: Option<String>,
}

fn status_now() -> Status {
    let loaded = LOG.lock().map_or(false, |g| g.is_some());
    let problem = if loaded { None } else { Log::try_load(&log_path()).err() }.or_else(|| PROBLEM.lock().ok().and_then(|g| g.clone()));
    Status { enabled: ENABLED.load(Ordering::SeqCst) && problem.is_none(), problem }
}

#[tauri::command]
pub async fn drivelat_status() -> Result<Status, String> {
    blocking(|| Ok(status_now())).await
}

/// Switches sampling on or off, and remembers the choice for the next start.
#[tauri::command]
pub async fn drivelat_set_enabled(enabled: bool) -> Result<Status, String> {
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
        // Switching off only asks the loop to stop: a reading already under way may still finish
        // and be saved, up to 30 seconds later.
        set_problem(None);
        ENABLED.store(enabled, Ordering::SeqCst);
        if enabled {
            spawn_loop();
        }
        Ok(status_now())
    })
    .await
}

/// Figures, slowest moments and a timeline per drive for the last `hours` hours (1 to 168).
#[tauri::command]
pub async fn drivelat_view(hours: u32) -> Result<Vec<DriveView>, String> {
    blocking(move || {
        let now = unix_now();
        let since = now.saturating_sub(hours.clamp(1, 168) as u64 * 3600);
        with_log(|l| drivelat::view(l, since, now))
    })
    .await
}

/// Deletes the saved samples (the user asked to clear the log).
#[tauri::command]
pub async fn drivelat_clear() -> Result<(), String> {
    blocking(|| {
        let mut g = LOG.lock().map_err(|_| "The drive log is busy".to_string())?;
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
