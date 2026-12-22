// Automatic updates. A few seconds after PC-Opti starts, a background thread asks GitHub for
// the newest release. If it is newer, it downloads the installer, checks it, runs it silently
// and exits so the installer can replace the app and start it again.
//
// All decisions (which release, is the file trustworthy, when to retry) are in
// pcopti_core::updates and tested there; the network and files are in pcopti_win::updater.
// Nothing here can block startup or crash the app: the thread is wrapped in catch_unwind and
// every failure only becomes a status line and a longer wait before the next try.

use crate::watcher;
use pcopti_core::updates::{self, Changelog, Decision, UpdateState};
use pcopti_win::updater as net;
use serde::Serialize;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::Duration;
use tauri::{AppHandle, Emitter};

/// Wait after launch before checking, so the check never competes with the window opening.
const STARTUP_DELAY: Duration = Duration::from_secs(10);

/// Unix seconds of the last check that reached GitHub, for the Lathe self-check page.
pub(crate) fn last_checked_at() -> Option<u64> {
    Some(lock(saved()).st.last_checked_at).filter(|t| *t > 0)
}

fn data_dir() -> PathBuf {
    crate::journal_path().parent().map(|p| p.to_path_buf()).unwrap_or_else(std::env::temp_dir)
}
fn state_path() -> PathBuf {
    data_dir().join("updater.json")
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

struct Saved {
    st: UpdateState,
    /// PC-Opti's data folder already had files when this run began: not a fresh install.
    had_data: bool,
}

fn saved() -> &'static Mutex<Saved> {
    static SAVED: OnceLock<Mutex<Saved>> = OnceLock::new();
    SAVED.get_or_init(|| {
        let dir_has_files = std::fs::read_dir(data_dir()).map(|mut d| d.next().is_some()).unwrap_or(false);
        let loaded: Option<UpdateState> = std::fs::read_to_string(state_path()).ok().and_then(|s| serde_json::from_str(&s).ok());
        let had_data = dir_has_files || loaded.is_some();
        Mutex::new(Saved { st: loaded.unwrap_or_default(), had_data })
    })
}

fn save(st: &UpdateState) {
    let path = state_path();
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Ok(text) = serde_json::to_string_pretty(st) {
        let tmp = path.with_extension("json.tmp");
        if std::fs::write(&tmp, text).is_ok() {
            let _ = std::fs::rename(&tmp, path);
        }
    }
}

/// Changes the saved state and writes it.
fn update_state(f: impl FnOnce(&mut UpdateState)) -> UpdateState {
    let mut s = lock(saved());
    f(&mut s.st);
    save(&s.st);
    s.st.clone()
}

// ---------------------------------------------------------------- status

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub current: String,
    pub auto_install: bool,
    /// idle, checking, upToDate, available, installing or error.
    pub state: &'static str,
    /// The newer version, when there is one.
    pub latest: Option<String>,
    pub message: String,
    /// "Install now" can be offered: a newer installer is ready and this copy can be replaced.
    pub can_install: bool,
}

fn current() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

fn status_cell() -> &'static Mutex<Status> {
    static S: OnceLock<Mutex<Status>> = OnceLock::new();
    S.get_or_init(|| Mutex::new(Status { current: current().into(), auto_install: false, state: "idle", latest: None, message: String::new(), can_install: false }))
}

pub fn status() -> Status {
    let mut s = lock(status_cell()).clone();
    s.auto_install = lock(saved()).st.auto_install;
    s
}

fn set_status(app: &AppHandle, state: &'static str, latest: Option<String>, message: impl Into<String>, can_install: bool) {
    {
        let mut s = lock(status_cell());
        s.state = state;
        s.latest = latest;
        s.message = message.into();
        s.can_install = can_install;
    }
    let _ = app.emit("update-status", status());
}

pub fn set_auto_install(enabled: bool) {
    update_state(|s| s.auto_install = enabled);
}

// ---------------------------------------------------------------- the check

#[derive(PartialEq, Clone, Copy)]
pub enum Mode {
    /// The check at launch: obeys the Settings switch and the back-off.
    Startup,
    /// The user pressed "Check for updates": obeys the switch, ignores the back-off.
    Manual,
    /// The user pressed "Install now": installs whatever is newer, switch or not.
    InstallNow,
}

static BUSY: AtomicBool = AtomicBool::new(false);

/// Checks for an update and installs it when allowed. Blocking; call it from a thread.
pub fn run(app: &AppHandle, mode: Mode) -> Status {
    if BUSY.swap(true, Ordering::SeqCst) {
        return status();
    }
    let result = catch_unwind(AssertUnwindSafe(|| check(app, mode)));
    BUSY.store(false, Ordering::SeqCst);
    if result.is_err() {
        set_status(app, "error", None, "The update check hit an unexpected problem", false);
    }
    status()
}

/// Set when a download or an install failed during this check.
static STEP_FAILED: AtomicBool = AtomicBool::new(false);

/// Clears the failure count when a check ends without a failure. Reaching GitHub is not
/// enough: a download that keeps failing must keep backing off.
struct ClearFailuresOnSuccess;
impl Drop for ClearFailuresOnSuccess {
    fn drop(&mut self) {
        if !STEP_FAILED.load(Ordering::SeqCst) {
            update_state(|s| s.failures = 0);
        }
    }
}

fn failed(app: &AppHandle, text: String) {
    STEP_FAILED.store(true, Ordering::SeqCst);
    update_state(|s| {
        s.failures = s.failures.saturating_add(1);
        s.last_failure_at = now();
    });
    set_status(app, "error", None, text, false);
}

fn check(app: &AppHandle, mode: Mode) {
    let (auto, skip) = {
        let s = lock(saved());
        (s.st.auto_install, !updates::should_check(&s.st, now(), mode != Mode::Startup))
    };
    if skip {
        return;
    }
    set_status(app, "checking", None, "Checking for updates", false);
    let releases = match net::fetch_releases() {
        Ok(r) => r,
        Err(e) => return failed(app, e),
    };
    STEP_FAILED.store(false, Ordering::SeqCst);
    update_state(|s| s.last_checked_at = now());
    let _clear = ClearFailuresOnSuccess;
    let plan = match updates::decide(current(), &releases) {
        Decision::UpToDate => return set_status(app, "upToDate", None, "PC-Opti is up to date", false),
        // Often a release whose installers are still being built; the next launch tries again.
        Decision::Refused(why) => return set_status(app, "available", None, why, false),
        Decision::Install(p) => p,
    };

    // Replacing this copy only works for the per-user installer's own folder.
    let exe = std::env::current_exe().ok();
    let local = std::env::var("LOCALAPPDATA").unwrap_or_default();
    let replaceable = exe.as_ref().is_some_and(|e| updates::is_nsis_install(&e.to_string_lossy(), &local));
    if !replaceable {
        return set_status(app, "available", Some(plan.version.clone()), format!("Version {} is available. This copy was not installed with the PC-Opti installer, so download it from GitHub", plan.version), false);
    }
    if mode != Mode::InstallNow && !auto {
        return set_status(app, "available", Some(plan.version.clone()), format!("Version {} is available", plan.version), true);
    }
    // Never update under a running game. The next launch tries again.
    if !watcher::status().running.is_empty() {
        return set_status(app, "available", Some(plan.version.clone()), format!("Version {} will install when no game is running", plan.version), true);
    }
    if mode != Mode::InstallNow && !updates::may_install(&lock(saved()).st, &plan.version, now()) {
        return set_status(app, "available", Some(plan.version.clone()), format!("Version {} did not install last time; it will be tried again tomorrow", plan.version), true);
    }

    set_status(app, "installing", Some(plan.version.clone()), format!("Downloading version {}", plan.version), false);
    let installer = match net::download(&plan) {
        Ok(p) => p,
        Err(e) => return failed(app, e),
    };
    let Some(exe) = exe else { return failed(app, "Could not find PC-Opti's own file".into()) };
    update_state(|s| s.install_attempt = Some((plan.version.clone(), now())));
    set_status(app, "installing", Some(plan.version.clone()), format!("Installing version {}; PC-Opti will restart", plan.version), false);
    if let Err(e) = net::run_installer(&installer, &plan, &exe) {
        return failed(app, e);
    }

    // Let the installer start, then leave so it can replace the files. Exit also puts back
    // anything the game watcher changed.
    std::thread::sleep(Duration::from_millis(1500));
    app.exit(0);
}

/// Starts the launch-time check in the background.
pub fn start(app: AppHandle) {
    drop(lock(saved())); // read the saved state (and whether the data folder existed) before anything writes
    std::thread::Builder::new()
        .name("updater".into())
        .spawn(move || {
            std::thread::sleep(STARTUP_DELAY);
            run(&app, Mode::Startup);
        })
        .ok();
}

// ---------------------------------------------------------------- release notes

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ChangelogInfo {
    pub version: String,
    pub tag: String,
    /// None when GitHub could not be reached or has no notes for this version.
    pub body: Option<String>,
}

/// The release notes to show at this launch, if the app was just updated.
pub fn changelog() -> Option<ChangelogInfo> {
    let (last, had_data) = {
        let s = lock(saved());
        (s.st.last_seen_version.clone(), s.had_data)
    };
    match updates::changelog_action(current(), last.as_deref(), had_data) {
        Changelog::Nothing => None,
        Changelog::Remember => {
            update_state(|s| s.last_seen_version = Some(current().to_string()));
            None
        }
        Changelog::Show => {
            let tag = format!("v{}", current());
            let body = net::fetch_release(&tag).ok().and_then(|r| r.body).map(|b| b.trim().to_string()).filter(|b| !b.is_empty());
            Some(ChangelogInfo { version: current().to_string(), tag, body })
        }
    }
}

pub fn changelog_seen() {
    update_state(|s| s.last_seen_version = Some(current().to_string()));
}
