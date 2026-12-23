// The game watcher: a background thread that looks at the running programs every couple of
// seconds, applies a game's profile when the game starts and undoes exactly that when it quits.
// The decisions live in pcopti_core::watcher (tested); this file is the clock, the process
// list, the files and the events to the UI.

use crate::{journal_path, WRITE_LOCK};
use pcopti_core::journal::Journal;
use pcopti_core::watcher::{apply_session_saving, release_session, Action, Machine, Owned, WatchedGame};
use pcopti_win::winreg_impl::WinRegistry;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter};

const POLL: Duration = Duration::from_millis(2500);
/// A game must be gone this long before its profile is undone, so a launcher hand-off or a
/// game relaunching itself does not flip the tweaks off and on.
const DEBOUNCE_MS: u64 = 8000;

#[derive(Clone, Serialize, Deserialize)]
struct Config {
    enabled: bool,
    games: Vec<WatchedGame>,
}

fn data_dir() -> PathBuf {
    journal_path().parent().map(|p| p.to_path_buf()).unwrap_or_else(std::env::temp_dir)
}
fn config_path() -> PathBuf {
    data_dir().join("watcher.json")
}
fn owned_path() -> PathBuf {
    data_dir().join("watcher-owned.json")
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn config() -> &'static Mutex<Config> {
    static CONFIG: OnceLock<Mutex<Config>> = OnceLock::new();
    CONFIG.get_or_init(|| {
        let loaded = std::fs::read_to_string(config_path()).ok().and_then(|s| serde_json::from_str(&s).ok());
        Mutex::new(loaded.unwrap_or(Config { enabled: true, games: Vec::new() }))
    })
}

fn running() -> &'static Mutex<Vec<String>> {
    static RUNNING: OnceLock<Mutex<Vec<String>>> = OnceLock::new();
    RUNNING.get_or_init(|| Mutex::new(Vec::new()))
}

fn save_config(c: &Config) -> Result<(), String> {
    let path = config_path();
    pcopti_core::data_backup::guard(&path)?;
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = path.with_extension("json.tmp");
    std::fs::write(&tmp, serde_json::to_string_pretty(c).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

// ---------------------------------------------------------------- commands

#[derive(Serialize)]
pub struct Status {
    enabled: bool,
    pub running: Vec<String>,
}

pub fn status() -> Status {
    Status { enabled: lock(config()).enabled, running: lock(running()).clone() }
}

pub fn set_profiles(games: Vec<WatchedGame>) -> Result<(), String> {
    pcopti_core::watcher::validate_profiles(&games)?;
    let mut c = lock(config());
    c.games = games;
    save_config(&c)
}

pub fn set_enabled(enabled: bool) -> Result<(), String> {
    let mut c = lock(config());
    c.enabled = enabled;
    save_config(&c)
}

// ---------------------------------------------------------------- events

#[derive(Clone, Serialize)]
struct Event {
    /// "applied", "reverted" or "failed".
    kind: &'static str,
    id: String,
    name: String,
    message: String,
}

fn event(app: &AppHandle, kind: &'static str, id: &str, name: &str, message: String) {
    let _ = app.emit("watcher-event", Event { kind, id: id.to_string(), name: name.to_string(), message });
}

// ---------------------------------------------------------------- doing the work

/// Set when PC-Opti is closing, so no game that starts in the last moments gets tweaks that
/// nothing would undo.
static SHUTDOWN: AtomicBool = AtomicBool::new(false);
/// Set while the watcher owns tweaks it could not put back; the poll loop tries again.
static LEFTOVERS: AtomicBool = AtomicBool::new(false);
const RETRY_EVERY: Duration = Duration::from_secs(30);

/// Switches a game's tweaks on. Always writes through the journal, so every change shows in
/// Restore & log and can be reverted by hand too.
fn apply(app: &AppHandle, id: &str, name: &str, tweaks: &[String]) {
    let _guard = lock_write();
    if SHUTDOWN.load(Ordering::SeqCst) {
        return;
    }
    let jpath = journal_path();
    // A file that cannot be read is not an empty one: saving over it would lose the history.
    let (mut journal, mut owned) = match (Journal::try_load(&jpath), Owned::try_load(&owned_path())) {
        (Ok(j), Ok(o)) => (j, o),
        (Err(e), _) | (_, Err(e)) => return event(app, "failed", id, name, format!("nothing was changed: {e}")),
    };
    let mut reg = WinRegistry;
    // Entries a crash left pending are settled against the registry first.
    match journal.settle(&reg) {
        Ok(true) => {
            if let Err(e) = journal.save(&jpath) {
                return event(app, "failed", id, name, format!("nothing was changed: {e}"));
            }
        }
        Ok(false) => {}
        Err(e) => return event(app, "failed", id, name, format!("nothing was changed: {e}")),
    }
    // The list of what the watcher owns and the log both go to disk before each value is written.
    let report = apply_session_saving(&mut reg, &mut journal, &mut owned, tweaks, &pcopti_win::now_local(), &mut |j, o| o.save(&owned_path()).and(j.save(&jpath)));
    // Save once more at the end, so whatever was written can be reverted even if a write failed.
    let saved = owned.save(&owned_path()).and(journal.save(&jpath));
    if !report.applied.is_empty() || !report.already_on.is_empty() {
        event(app, "applied", id, name, format!("{} changed, {} already on", report.applied.len(), report.already_on.len()));
    }
    let mut problems: Vec<String> = report.failed.iter().map(|(t, e)| format!("{t}: {e}")).collect();
    if let Err(e) = saved {
        problems.push(format!("could not save the log: {e}"));
    }
    if !problems.is_empty() {
        event(app, "failed", id, name, problems.join("; "));
    }
}

/// Undoes the watcher's changes for these tweaks. True when nothing was left behind.
fn revert(app: Option<&AppHandle>, id: &str, name: &str, tweaks: &[String]) -> bool {
    let _guard = lock_write();
    let jpath = journal_path();
    let (mut journal, mut owned) = match (Journal::try_load(&jpath), Owned::try_load(&owned_path())) {
        (Ok(j), Ok(o)) => (j, o),
        (Err(e), _) | (_, Err(e)) => {
            LEFTOVERS.store(true, Ordering::SeqCst);
            if let Some(app) = app {
                event(app, "failed", id, name, format!("could not undo the changes: {e}"));
            }
            return false;
        }
    };
    let mut reg = WinRegistry;
    if let Ok(true) = journal.settle(&reg) {
        let _ = journal.save(&jpath);
    }
    let report = release_session(&mut reg, &mut journal, &mut owned, tweaks);
    let saved = owned.save(&owned_path()).and(journal.save(&jpath));
    let mut problems: Vec<String> = report.failed.iter().map(|(t, e)| format!("{t}: {e}")).collect();
    if let Err(e) = saved {
        problems.push(format!("could not save the log: {e}"));
    }
    let clean = problems.is_empty();
    LEFTOVERS.store(!clean || !owned.is_empty(), Ordering::SeqCst);
    match app {
        Some(app) => {
            event(app, "reverted", id, name, format!("{} reverted", report.reverted.len()));
            if !clean {
                event(app, "failed", id, name, format!("could not undo everything ({}); it will retry while PC-Opti runs", problems.join("; ")));
            }
        }
        None if !clean => eprintln!("PC-Opti: could not undo everything the game watcher changed: {}", problems.join("; ")),
        None => {}
    }
    clean
}

fn lock_write() -> MutexGuard<'static, ()> {
    WRITE_LOCK.lock().unwrap_or_else(|e| e.into_inner())
}

/// Undoes everything the watcher still owns. Used when PC-Opti starts (a crash or a hard
/// kill left a session open).
pub fn release_all(app: Option<&AppHandle>) {
    match Owned::try_load(&owned_path()) {
        Ok(owned) => {
            let tweaks = owned.tweak_ids();
            if !tweaks.is_empty() {
                revert(app, "", "previous session", &tweaks);
            }
        }
        Err(e) => eprintln!("PC-Opti: {e}"),
    }
}

/// PC-Opti is closing: stop the watcher from applying anything more, then put the PC back.
pub fn shutdown() {
    // The flag is checked under the write lock, so an apply already in progress finishes (and
    // is undone below) and none starts afterwards.
    SHUTDOWN.store(true, Ordering::SeqCst);
    drop(lock_write());
    release_all(None);
}

/// Tries again to undo what an earlier revert could not, unless a running game wants it.
fn retry_leftovers(app: &AppHandle, machine: &Machine) {
    let tweaks: Vec<String> = match Owned::try_load(&owned_path()) {
        Ok(o) => {
            let wanted = machine.wanted_tweaks();
            o.tweak_ids().into_iter().filter(|t| !wanted.contains(t)).collect()
        }
        Err(_) => return,
    };
    if tweaks.is_empty() {
        // Nothing owned that no game wants: nothing left to retry.
        if Owned::try_load(&owned_path()).is_ok_and(|o| o.is_empty()) {
            LEFTOVERS.store(false, Ordering::SeqCst);
        }
        return;
    }
    if revert(None, "", "", &tweaks) {
        event(app, "reverted", "", "an earlier game", format!("{} reverted", tweaks.len()));
    }
}

fn tick(app: &AppHandle, machine: &mut Machine, started: Instant, last_retry: &mut Instant) {
    if SHUTDOWN.load(Ordering::SeqCst) {
        return;
    }
    let cfg = lock(config()).clone();
    if LEFTOVERS.load(Ordering::SeqCst) && last_retry.elapsed() >= RETRY_EVERY {
        *last_retry = Instant::now();
        retry_leftovers(app, machine);
    }
    // Cheap path: nothing to watch for and nothing to undo.
    if (!cfg.enabled || cfg.games.is_empty()) && machine.running_ids().is_empty() {
        return;
    }
    let procs: HashSet<String> = match pcopti_win::procs::running_exes() {
        Ok(p) => p,
        Err(_) => return, // try again next time; keep whatever is applied
    };
    let now = started.elapsed().as_millis() as u64;
    for action in machine.tick(now, cfg.enabled, &cfg.games, &procs) {
        match action {
            Action::Apply { id, name, tweaks } => apply(app, &id, &name, &tweaks),
            Action::Revert { id, name, release } => {
                revert(Some(app), &id, &name, &release);
            }
        }
    }
    let ids = machine.running_ids();
    let changed = {
        let mut r = lock(running());
        let changed = *r != ids;
        *r = ids.clone();
        changed
    };
    if changed {
        let _ = app.emit("watcher-running", ids);
    }
}

pub fn start(app: AppHandle) {
    std::thread::Builder::new()
        .name("game-watcher".into())
        .spawn(move || {
            // First, undo anything a previous run left behind.
            let _ = catch_unwind(AssertUnwindSafe(|| release_all(Some(&app))));
            let mut machine = Machine::new(DEBOUNCE_MS);
            let started = Instant::now();
            let mut last_retry = Instant::now();
            loop {
                // A bug or a bad value must never take the app down; skip the tick and carry on.
                let _ = catch_unwind(AssertUnwindSafe(|| tick(&app, &mut machine, started, &mut last_retry)));
                std::thread::sleep(POLL);
            }
        })
        .ok();
}
