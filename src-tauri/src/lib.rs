// Rust side of PC-Opti. The logic lives in two crates: pcopti-core (tweak definitions, the
// change journal and revert; tested everywhere) and pcopti-win (the real registry, PowerShell
// queries, restore points and health checks). This file only exposes them to the UI.

mod alerts;
mod drivelat;
mod bench;
mod game_tools;
mod history;
mod monitors;
mod netlog;
mod saves;
mod tray;
mod scan;
use pcopti_core::games::{self, FoundGame};
use pcopti_core::journal::{self, Journal};
use pcopti_core::tweaks::{self, ChangePreview, TweakStatus};
use pcopti_win::health::{self, Finding};
use pcopti_win::restore::{self, RestorePoint};
use pcopti_win::system::{self, SystemInfo};
use pcopti_win::winreg_impl::{self, WinRegistry};
mod updater;
mod wake;
mod watcher;

use serde::Serialize;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};

/// Registry writes and the journal are one unit; only one runs at a time.
static WRITE_LOCK: Mutex<()> = Mutex::new(());

fn journal_path() -> PathBuf {
    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join("PC-Opti").join("journal.json")
}

fn app_settings_path() -> PathBuf {
    journal_path().with_file_name("app-settings.json")
}

/// The few settings Lathe keeps itself (today: whether a restore point is made before changes). A missing or
/// damaged file reads as the defaults, which has the restore point ON.
#[tauri::command]
async fn get_app_settings() -> Result<pcopti_core::app_settings::AppSettings, String> {
    blocking(|| Ok(pcopti_core::app_settings::AppSettings::parse(&std::fs::read_to_string(app_settings_path()).unwrap_or_default()))).await
}

#[tauri::command]
async fn set_restore_point_first(enabled: bool) -> Result<(), String> {
    blocking(move || {
        let path = app_settings_path();
        let mut s = pcopti_core::app_settings::AppSettings::parse(&std::fs::read_to_string(&path).unwrap_or_default());
        if s.is_newer() {
            return Err("The settings file is from a newer Lathe, so it was left as it is.".into());
        }
        s.restore_point_first = enabled;
        pcopti_core::atomic::write(&path, s.to_text()?.as_bytes())
    })
    .await
}

/// Puts Lathe's own settings file back to its defaults. Nothing in Windows is touched; a file from a newer Lathe is left as it is.
#[tauri::command]
async fn reset_app_settings() -> Result<(), String> {
    blocking(|| {
        let path = app_settings_path();
        let fresh = pcopti_core::app_settings::reset(&std::fs::read_to_string(&path).unwrap_or_default())?;
        pcopti_core::atomic::write(&path, fresh.to_text()?.as_bytes())
    })
    .await
}

/// Runs blocking work (PowerShell, registry) off the UI thread.
pub(crate) async fn blocking<T: Send + 'static>(f: impl FnOnce() -> Result<T, String> + Send + 'static) -> Result<T, String> {
    tauri::async_runtime::spawn_blocking(f).await.map_err(|e| e.to_string())?
}

#[tauri::command]
fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[tauri::command]
async fn get_self_check() -> Result<Vec<pcopti_core::self_check::Row>, String> {
    blocking(|| {
        use pcopti_core::self_check::{compose, Backup, Inputs};
        let dir = journal_path().parent().map(|p| p.to_path_buf());
        let data_file_sizes = dir
            .and_then(|d| std::fs::read_dir(d).ok())
            .map(|rd| rd.flatten().filter_map(|e| e.metadata().ok()).filter(|m| m.is_file()).map(|m| m.len()).collect())
            .unwrap_or_default();
        let fan_service_installed = std::env::var_os("ProgramFiles")
            .map(|p| std::path::PathBuf::from(p).join("PC-Opti").join("fan-service").is_dir())
            .unwrap_or(false);
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        Ok(compose(&Inputs {
            version: env!("CARGO_PKG_VERSION").to_string(),
            data_file_sizes,
            elevated: winreg_impl::is_elevated(),
            fan_service_installed,
            backup: Backup::NotAvailable,
            last_update_check: updater::last_checked_at(),
            now,
        }))
    })
    .await
}

#[tauri::command]
fn is_elevated() -> bool {
    winreg_impl::is_elevated()
}

#[tauri::command]
async fn get_system_info() -> Result<SystemInfo, String> {
    blocking(|| Ok(system::info(&system::read_raw()?))).await
}

#[tauri::command]
async fn get_health() -> Result<Vec<Finding>, String> {
    blocking(|| {
        let raw = system::read_raw()?;
        Ok(health::findings(&raw, pcopti_win::startup::running_count(), &pcopti_win::today_local()))
    })
    .await
}

#[tauri::command]
async fn get_startup_items() -> Result<pcopti_core::startup::StartupList, String> {
    blocking(|| Ok(pcopti_win::startup::list())).await
}

/// Switches one startup program on or off, the way Task Manager does, and records it in the change log.
/// The list is read again here, so only an entry that exists right now, and is not protected, can change.
#[tauri::command]
async fn set_startup_item(id: String, enabled: bool) -> Result<bool, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let item = pcopti_win::startup::list().items.into_iter().find(|i| i.id == id).ok_or("That program is no longer in the startup list.")?;
        let path = journal_path();
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        if j.settle(&reg)? {
            j.save(&path)?;
        }
        // Windows FILETIME: 100 ns ticks since 1601.
        let filetime = (std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs()) + 11_644_473_600) * 10_000_000;
        let result = pcopti_core::startup::switch(&mut reg, &mut j, &item, enabled, winreg_impl::is_elevated(), &pcopti_win::now_local(), filetime, &mut |j| j.save(&path));
        let saved = j.save(&path);
        let changed = result?;
        saved?;
        Ok(changed)
    })
    .await
}

/// Whether Lathe starts with Windows, and whether Lathe is the one that set it up.
#[tauri::command]
async fn get_start_with_windows() -> Result<pcopti_core::autostart::State, String> {
    blocking(|| {
        let j = Journal::try_load(&journal_path())?;
        pcopti_core::autostart::state(&WinRegistry, &j)
    })
    .await
}

/// Switches "Start Lathe with Windows" on or off: one Run value for this user, written only when switched on, logged
/// first and undoable. Returns the sentence to show.
#[tauri::command]
async fn set_start_with_windows(enabled: bool) -> Result<String, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let exe = std::env::current_exe().map_err(|e| e.to_string())?.to_string_lossy().into_owned();
        let exe = exe.strip_prefix(r"\\?\").unwrap_or(&exe).to_string();
        let path = journal_path();
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        if j.settle(&reg)? {
            j.save(&path)?;
        }
        let result = pcopti_core::autostart::set(&mut reg, &mut j, enabled, &exe, &pcopti_win::now_local(), &mut |j| j.save(&path));
        let saved = j.save(&path);
        let msg = result?;
        saved?;
        Ok(msg)
    })
    .await
}

#[derive(Serialize)]
struct TweakState {
    id: &'static str,
    status: TweakStatus,
    changes: Vec<ChangePreview>,
    /// Whether this PC can have the tweak: available, not measured, not available (and why) or needs admin.
    availability: pcopti_core::availability::Availability,
    /// The line to show for `availability`, in the shared wording.
    #[serde(rename = "availabilityText")]
    availability_text: String,
}

/// Current state of every registry tweak, read live from the registry.
#[tauri::command]
async fn get_registry_tweaks() -> Result<Vec<TweakState>, String> {
    blocking(|| {
        let reg = WinRegistry;
        let win = pcopti_core::availability::WindowsInfo::read(&reg, winreg_impl::is_elevated());
        tweaks::tweak_defs()
            .iter()
            .map(|d| {
                let availability = pcopti_core::availability::check(d.id, &win);
                Ok(TweakState { id: d.id, status: tweaks::status(&reg, d)?, changes: tweaks::preview(&reg, d)?, availability_text: availability.text(), availability })
            })
            .collect()
    })
    .await
}

#[tauri::command]
async fn apply_registry_tweaks(ids: Vec<String>) -> Result<usize, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        // A log that cannot be read is an error, never an empty log: saving over it would lose the undo history.
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        // Entries left pending by a crash are settled against the registry first.
        if j.settle(&reg)? {
            j.save(&path)?;
        }
        // The log goes to disk before each value is written, so a crash in between still leaves the undo record.
        let result = journal::apply_saving(&mut reg, &mut j, &ids, &pcopti_win::now_local(), &mut |j| j.save(&path));
        // A last save, so nothing stays marked as pending if the save after a write failed.
        let saved = j.save(&path);
        let written = result?;
        saved?;
        Ok(written)
    })
    .await
}

#[tauri::command]
async fn revert_registry_tweak(id: String) -> Result<usize, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        if j.settle(&reg)? {
            j.save(&path)?;
        }
        let result = journal::revert_tweak(&mut reg, &mut j, &id);
        j.save(&path)?;
        result
    })
    .await
}

/// Values that hold a tweak's setting although Lathe has no record of setting them. The screen shows these and
/// says "Lathe didn't set this, so there is nothing to undo"; a reset is offered only where `default` is set.
#[tauri::command]
async fn get_unlogged_tweak(id: String) -> Result<Vec<journal::Unlogged>, String> {
    blocking(move || {
        let j = Journal::try_load(&journal_path())?;
        journal::unlogged(&WinRegistry, &j, &id)
    })
    .await
}

/// Puts the unlogged values of one tweak back to the Windows default, where that default is known. The screen
/// must first confirm, naming each value that will be replaced. The change is logged and can be undone.
#[tauri::command]
async fn reset_tweak_to_default(id: String) -> Result<usize, String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        let result = journal::reset_to_default(&mut reg, &mut j, &id, &pcopti_win::now_local(), &mut |j| j.save(&path));
        j.save(&path)?;
        result
    })
    .await
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct LogRow {
    id: String,
    time: String,
    area: &'static str,
    target: String,
    from: String,
    to: String,
    reverted: bool,
}

#[tauri::command]
async fn get_log() -> Result<Vec<LogRow>, String> {
    blocking(|| {
        Ok(Journal::try_load(&journal_path())?
            .entries
            .iter()
            // A change still being written has not happened yet.
            .filter(|e| !e.pending)
            .map(|e| match pcopti_core::startup::describe(e) {
                Some((target, from, to)) => LogRow { id: e.id.clone(), time: e.time.clone(), area: "startup", target, from, to, reverted: e.reverted },
                None => LogRow { id: e.id.clone(), time: e.time.clone(), area: "registry", target: e.target(), from: e.before_text(), to: e.after.to_string(), reverted: e.reverted },
            })
            .collect())
    })
    .await
}

/// The change log grouped by what changed it: one row per action with its values, which were undone, and each
/// value's undo record. Read-only.
#[tauri::command]
async fn get_tweak_history() -> Result<Vec<pcopti_core::tweak_history::TweakChange>, String> {
    blocking(|| Ok(pcopti_core::tweak_history::tweak_history(&Journal::try_load(&journal_path())?))).await
}

#[tauri::command]
async fn revert_log_entry(id: String) -> Result<(), String> {
    blocking(move || {
        let _guard = WRITE_LOCK.lock().map_err(|_| "Another change is running".to_string())?;
        let path = journal_path();
        let mut j = Journal::try_load(&path)?;
        let mut reg = WinRegistry;
        if j.settle(&reg)? {
            j.save(&path)?;
        }
        let result = journal::revert(&mut reg, &mut j, &id);
        j.save(&path)?;
        result
    })
    .await
}

#[tauri::command]
async fn get_restore_points() -> Result<Vec<RestorePoint>, String> {
    blocking(restore::list).await
}

/// Is there a recent restore point? Read-only; "unknown" when the list cannot be read. The screen offers
/// the existing create_restore_point command when `offerCreate` is true.
#[tauri::command]
async fn get_restore_check() -> Result<pcopti_core::restore_check::RestoreCheck, String> {
    blocking(|| {
        let points: Option<Vec<(String, String)>> = restore::list().ok().map(|v| v.into_iter().map(|p| (p.created, p.description)).collect());
        Ok(pcopti_core::restore_check::check(points.as_deref(), &pcopti_win::now_local()))
    })
    .await
}

#[tauri::command]
async fn create_restore_point(description: String) -> Result<(), String> {
    blocking(move || restore::create(&description)).await
}

/// The restore point made before a batch of changes. When it cannot be made, the answer says so plainly and that
/// nothing was changed, so the screen can stop and tell the person what to do instead of failing silently.
#[tauri::command]
async fn create_restore_point_before_changes(description: String) -> Result<(), String> {
    blocking(move || restore::create(&description).map_err(|e| pcopti_core::app_settings::restore_point_failed(&e))).await
}

#[tauri::command]
async fn restore_to_point(id: String) -> Result<(), String> {
    blocking(move || restore::restore(&id)).await
}

/// Whether a Claude API key is saved. The key itself is never sent to the UI.
#[tauri::command]
async fn claude_key_status() -> Result<bool, String> {
    blocking(pcopti_win::secret::is_saved).await
}

/// Stores the key in Windows Credential Manager. It goes one way: the UI can save and remove it, not read it.
#[tauri::command]
async fn claude_key_save(key: String) -> Result<(), String> {
    blocking(move || pcopti_win::secret::save(&key)).await
}

#[tauri::command]
async fn claude_key_clear() -> Result<(), String> {
    blocking(pcopti_win::secret::clear).await
}

#[tauri::command]
async fn fan_status() -> Result<serde_json::Value, String> {
    blocking(pcopti_win::fans::status).await
}

#[tauri::command]
async fn fan_setup() -> Result<String, String> {
    blocking(pcopti_win::fans::setup).await
}

#[tauri::command]
async fn fan_start_test(load: String, cpu_target: u32, gpu_target: u32) -> Result<(), String> {
    blocking(move || pcopti_win::fans::start_test(&load, cpu_target, gpu_target)).await
}

/// Opens the 3D stress window (stress.html, built from src/stress). Done here so the UI needs no extra window permission.
#[tauri::command]
async fn open_stress_window(app: tauri::AppHandle) -> Result<(), String> {
    use tauri::Manager;
    if let Some(w) = app.get_webview_window("stress") {
        return w.show().map_err(|e| e.to_string());
    }
    tauri::WebviewWindowBuilder::new(&app, "stress", tauri::WebviewUrl::App("stress.html".into()))
        .title("Lathe Block City stress test")
        .inner_size(1280.0, 720.0)
        .build()
        .map(|_| ())
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn close_stress_window(app: tauri::AppHandle) -> Result<(), String> {
    use tauri::Manager;
    match app.get_webview_window("stress") {
        Some(w) => w.close().map_err(|e| e.to_string()),
        None => Ok(()),
    }
}

/// The games from the last scan. Launching and icons name a game by id and are looked up
/// here, so the UI can never make the backend start or read an arbitrary path.
fn scanned() -> &'static Mutex<Option<Vec<FoundGame>>> {
    static SCANNED: OnceLock<Mutex<Option<Vec<FoundGame>>>> = OnceLock::new();
    SCANNED.get_or_init(|| Mutex::new(None))
}

/// Icons that could not be read this run, so they are not retried on every page load. A
/// rescan clears it.
fn failed_icons() -> &'static Mutex<Vec<String>> {
    static FAILED: Mutex<Vec<String>> = Mutex::new(Vec::new());
    &FAILED
}

fn scanned_game(id: &str) -> Result<FoundGame, String> {
    let cached = scanned().lock().unwrap_or_else(|e| e.into_inner()).as_ref().and_then(|l| games::find_game(l, id).cloned());
    if let Some(g) = cached {
        return Ok(g);
    }
    // Not scanned yet: scan once, outside the lock. A list that is already there (even an empty
    // one) is never scanned again just because the game is missing from it.
    let have_list = scanned().lock().unwrap_or_else(|e| e.into_inner()).is_some();
    if !have_list {
        let found = scan_all()?;
        let mut slot = scanned().lock().unwrap_or_else(|e| e.into_inner());
        if slot.is_none() {
            *slot = Some(found);
        }
    }
    let slot = scanned().lock().unwrap_or_else(|e| e.into_inner());
    slot.as_ref().and_then(|l| games::find_game(l, id).cloned()).ok_or_else(|| "That game is not in the scanned list. Rescan your games.".to_string())
}

/// The games the person added by hand.
#[tauri::command]
fn get_manual_games() -> Result<Vec<pcopti_core::manual_games::ManualGame>, String> {
    Ok(pcopti_core::manual_games::ManualStore::load(&manual_games_path())?.games)
}

/// The .exe files inside a folder the person chose, so they can pick the game's program. Read-only.
#[tauri::command]
async fn manual_game_candidates(folder: String) -> Result<Vec<String>, String> {
    blocking(move || {
        let dir = pcopti_core::manual_games::check_folder(&folder)?;
        Ok(pcopti_win::games::exes_in_folder(&dir))
    })
    .await
}

/// Adds a game by its program's full path. Only a list in Lathe's data folder changes; the game is not touched.
#[tauri::command]
async fn add_manual_game(exe_path: String, name: String) -> Result<pcopti_core::manual_games::ManualGame, String> {
    blocking(move || {
        let _g = WRITE_LOCK.lock().map_err(|_| "Lathe is busy. Try again.".to_string())?;
        let (dir, exe) = pcopti_core::manual_games::split_exe_path(&exe_path)?;
        if !std::path::Path::new(&dir).join(&exe).is_file() {
            return Err("Lathe cannot find that program. Check the path.".into());
        }
        let p = manual_games_path();
        let mut store = pcopti_core::manual_games::ManualStore::load(&p)?;
        let g = store.add(&exe_path, &name)?;
        store.save(&p)?;
        // The next games list includes it.
        *scanned().lock().unwrap_or_else(|e| e.into_inner()) = None;
        Ok(g)
    })
    .await
}

/// Takes a hand-added game off Lathe's list. The game's files are never touched.
#[tauri::command]
async fn remove_manual_game(id: String) -> Result<bool, String> {
    blocking(move || {
        let _g = WRITE_LOCK.lock().map_err(|_| "Lathe is busy. Try again.".to_string())?;
        let p = manual_games_path();
        let mut store = pcopti_core::manual_games::ManualStore::load(&p)?;
        let removed = store.remove(&id);
        if removed {
            store.save(&p)?;
            *scanned().lock().unwrap_or_else(|e| e.into_inner()) = None;
        }
        Ok(removed)
    })
    .await
}

/// Installed games found on this PC's drives (Steam, Epic, Xbox, EA, GOG...).
#[tauri::command]
async fn scan_games() -> Result<Vec<FoundGame>, String> {
    blocking(|| {
        let found = scan_all()?;
        *scanned().lock().unwrap_or_else(|e| e.into_inner()) = Some(found.clone());
        failed_icons().lock().unwrap_or_else(|e| e.into_inner()).clear();
        Ok(found)
    })
    .await
}

fn manual_games_path() -> PathBuf {
    journal_path().with_file_name("manual-games.json")
}

/// The launchers' games plus the ones the person added by hand (only while their program still exists).
fn scan_all() -> Result<Vec<FoundGame>, String> {
    let found = pcopti_win::games::scan()?;
    let manual = pcopti_core::manual_games::ManualStore::load(&manual_games_path()).unwrap_or_default();
    Ok(pcopti_core::manual_games::merge(found, &manual, &|p| std::path::Path::new(p).is_file()))
}

/// The power plans on this PC, the active one, and its processor limits. Read-only: Lathe never switches a plan.
#[tauri::command]
async fn get_power_plan() -> Result<pcopti_core::power_plan::PowerPlanView, String> {
    blocking(pcopti_win::power_plan::read).await
}

/// RAM, page file setting and commit use. Read-only: Lathe never resizes the page file.
#[tauri::command]
async fn get_page_file() -> Result<pcopti_core::pagefile::PageFileView, String> {
    blocking(pcopti_win::pagefile::read).await
}

/// How full the graphics card's memory is across the whole PC. Read-only; never one program's counter.
#[tauri::command]
async fn get_vram() -> Result<pcopti_core::vram::VramView, String> {
    blocking(pcopti_win::vram::read).await
}

/// The scanned games, scanning once if that has not happened yet.
fn games_scanned() -> Result<Vec<FoundGame>, String> {
    if scanned().lock().unwrap_or_else(|e| e.into_inner()).is_none() {
        let found = scan_all()?;
        let mut slot = scanned().lock().unwrap_or_else(|e| e.into_inner());
        if slot.is_none() {
            *slot = Some(found);
        }
    }
    Ok(scanned().lock().unwrap_or_else(|e| e.into_inner()).clone().unwrap_or_default())
}

/// The upscaler files in each installed game and any upgrade Lathe can verify. Read-only.
#[tauri::command]
async fn get_game_upgrades() -> Result<Vec<pcopti_core::upscaler_view::GameUpgrade>, String> {
    blocking(|| {
        let games = games_scanned()?;
        let running = pcopti_win::procs::running_exes()?;
        pcopti_win::upscalers::scan(&games, &running)
    })
    .await
}

/// Known fan, lighting, tuning, monitor and mod-manager programs that are running right now. Read-only.
#[tauri::command]
async fn get_running_tools() -> Result<Vec<pcopti_core::conflicts::RunningTool>, String> {
    blocking(|| Ok(pcopti_core::conflicts::running_tools(&pcopti_win::procs::running_exes()?))).await
}

/// The warning to show before Lathe touches fans (`"fans"`) or game files (`"gameFiles"`), or nothing.
#[tauri::command]
async fn get_conflict_warning(action: String) -> Result<Option<String>, String> {
    use pcopti_core::conflicts::{warning, Action};
    let action = match action.as_str() {
        "fans" => Action::Fans,
        "gameFiles" => Action::GameFiles,
        _ => return Err("Unknown action.".into()),
    };
    blocking(move || Ok(warning(action, &pcopti_win::procs::running_exes()?))).await
}

/// Only one swap or restore at a time.
fn upgrade_lock() -> &'static Mutex<()> {
    static LOCK: Mutex<()> = Mutex::new(());
    &LOCK
}

/// Replaces one game file with the newer, verified copy the list offered, after backing the old one up.
/// The UI names a game id and a file name; the paths and the checks all happen again here.
#[tauri::command]
async fn apply_upgrade(game_id: String, file: String) -> Result<(), String> {
    blocking(move || {
        let _one_at_a_time = upgrade_lock().lock().unwrap_or_else(|e| e.into_inner());
        let games = games_scanned()?;
        let running = pcopti_win::procs::running_exes()?;
        pcopti_win::upscale_apply::apply(&games, &game_id, &file, &running).map(|_| ())
    })
    .await
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct UpgradeBackup {
    id: String,
    /// The game's id and the file name: what `apply_upgrade` takes to swap the same file again.
    game_id: String,
    game_name: String,
    file: String,
    time: String,
    backed_up_version: String,
    can_restore: bool,
    note: Option<String>,
    /// True when the swap is gone from the game (Steam's verify put the original back, or an update replaced it).
    /// The screen then offers to apply it again instead of restore.
    reverted: bool,
    /// "backToOriginal", "replacedByGame", "inPlace" or "unknown".
    state: &'static str,
}

/// Backups of replaced files, newest first, with whether each can be put back right now.
#[tauri::command]
async fn get_upgrade_backups() -> Result<Vec<UpgradeBackup>, String> {
    blocking(|| {
        let games = games_scanned()?;
        let root = pcopti_win::upscale_apply::backups_dir();
        let running = pcopti_win::procs::running_exes().unwrap_or_default();
        use pcopti_core::upscalers::SwapState;
        Ok(pcopti_win::upscale_apply::list(&root)
            .into_iter()
            .filter(|b| !b.superseded)
            .map(|b| {
                let note = pcopti_win::upscale_apply::restore_blocker(&b, &games, &running, &root);
                let st = pcopti_win::upscale_apply::swap_state(&b, &games, &root);
                let state = match st {
                    Some(SwapState::InPlace) => "inPlace",
                    Some(SwapState::BackToOriginal) => "backToOriginal",
                    Some(SwapState::ReplacedByGame) => "replacedByGame",
                    _ => "unknown",
                };
                let reverted = st.is_some_and(|s| s.is_reverted());
                UpgradeBackup { game_id: b.manifest.game_id.clone(), id: b.id, game_name: b.game_name, file: b.file, time: b.time, backed_up_version: b.backed_up_version, can_restore: note.is_none(), note, reverted, state }
            })
            .collect())
    })
    .await
}

/// Puts a backed-up file back, if the game has not changed it since.
#[tauri::command]
async fn restore_upgrade(id: String) -> Result<(), String> {
    blocking(move || {
        let _one_at_a_time = upgrade_lock().lock().unwrap_or_else(|e| e.into_inner());
        let root = pcopti_win::upscale_apply::backups_dir();
        // Looked up by id in Lathe's own folder: the UI never supplies a path.
        let b = pcopti_win::upscale_apply::list(&root).into_iter().find(|b| b.id == id).ok_or("That backup is no longer there.")?;
        let games = games_scanned()?;
        let running = pcopti_win::procs::running_exes()?;
        pcopti_win::upscale_apply::restore(&b, &games, &running, &root)
    })
    .await
}

/// Sizes of the driver shader caches and whether this Windows can get shaders ahead of time. Read-only.
#[tauri::command]
async fn get_shader_cache() -> Result<pcopti_core::shader_cache::ShaderCacheReport, String> {
    blocking(|| Ok(pcopti_win::shader_cache::scan())).await
}

/// Starts a scanned game through its store, or its exe from its own folder.
#[tauri::command]
async fn launch_game(id: String) -> Result<(), String> {
    blocking(move || pcopti_win::launch::launch(&scanned_game(&id)?)).await
}

fn lathe_data_dir() -> PathBuf {
    journal_path().parent().map(PathBuf::from).unwrap_or_default()
}

/// The backup file's text, for the screen to save through the browser's own download. `ui` is the
/// screen's saved choices (profiles and the like) as one JSON text. Local only; nothing is sent anywhere.
#[tauri::command]
async fn backup_make(ui: Option<String>) -> Result<(String, Vec<String>), String> {
    blocking(move || {
        let created = pcopti_win::today_local();
        pcopti_win::data_backup::make(&lathe_data_dir(), env!("CARGO_PKG_VERSION"), &created, ui)
    })
    .await
}

/// Times DNS lookups on this PC and says whether a faster server is worth offering. Changes nothing.
#[tauri::command]
async fn dns_measure() -> Result<serde_json::Value, String> {
    blocking(|| {
        let (cur, verdict, tried) = pcopti_win::dns::measure()?;
        Ok(serde_json::json!({
            "adapter": cur.name,
            "currentServers": cur.servers,
            "verdict": verdict,
            "timings": tried,
            "hasBackup": pcopti_win::dns::saved_backup().is_some(),
        }))
    })
    .await
}

/// The Windows Settings pages Lathe can open. A fixed list, no changes are made on them.
#[tauri::command]
fn get_settings_shortcuts() -> &'static [pcopti_core::settings_links::SettingsPage] {
    pcopti_core::settings_links::PAGES
}

/// Opens one page from that list by id.
#[tauri::command]
async fn open_settings_page(id: String) -> Result<(), String> {
    blocking(move || pcopti_win::launch::open_settings_page(&id)).await
}

/// Per game: is a Windows graphics preference set, on a PC with two graphics cards. Read-only.
#[tauri::command]
async fn get_gpu_preferences() -> Result<pcopti_core::gpu_pref::GpuPrefReport, String> {
    blocking(|| pcopti_win::gpu_pref::report(&games_scanned()?)).await
}

/// The installed graphics driver and BIOS, with the maker's page for each. Read-only; Lathe installs nothing.
#[tauri::command]
async fn get_driver_info() -> Result<pcopti_core::driver_view::DriverView, String> {
    blocking(pcopti_win::driver_info::read).await
}

/// How much room each installed game takes, biggest first. Read-only; there is no delete command.
#[tauri::command]
async fn get_disk_report() -> Result<pcopti_core::disk_report::DiskReport, String> {
    blocking(|| {
        if scanned().lock().unwrap_or_else(|e| e.into_inner()).is_none() {
            let found = pcopti_win::games::scan()?;
            let mut slot = scanned().lock().unwrap_or_else(|e| e.into_inner());
            if slot.is_none() {
                *slot = Some(found);
            }
        }
        let games = scanned().lock().unwrap_or_else(|e| e.into_inner()).clone().unwrap_or_default();
        Ok(pcopti_win::disk_report::report(&games))
    })
    .await
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct BackupPreview {
    created: String,
    app_version: String,
    rows: Vec<pcopti_core::data_backup::PreviewRow>,
    has_ui: bool,
    note: &'static str,
}

/// Checks a chosen backup file and says what restoring would do. Writes nothing.
#[tauri::command]
async fn backup_preview(text: String) -> Result<BackupPreview, String> {
    blocking(move || {
        let b = pcopti_core::data_backup::parse(&text)?;
        let rows = pcopti_core::data_backup::preview(&b, &pcopti_win::data_backup::read_current(&lathe_data_dir()));
        Ok(BackupPreview { created: b.created, app_version: b.app_version, rows, has_ui: b.ui.is_some(), note: pcopti_core::data_backup::RESTORE_NOTE })
    })
    .await
}

/// Restores a checked backup after the person confirmed the preview. Returns the screen's saved
/// choices from the backup (if any) for the screen to apply, and the files written.
#[tauri::command]
async fn backup_restore(app: tauri::AppHandle, text: String) -> Result<(Vec<String>, Option<String>), String> {
    let out = blocking(move || {
        let b = pcopti_core::data_backup::parse(&text)?;
        let _lock = WRITE_LOCK.lock().map_err(|_| "Lathe is busy. Try again.".to_string())?;
        let written = pcopti_win::data_backup::restore(&lathe_data_dir(), &b, &pcopti_win::now_local())?;
        Ok((written, b.ui))
    })
    .await?;
    // The running app still holds its older copies in memory. Saves are paused (restore.pending) and
    // the app restarts so it reads the restored files; it removes the marker on the next start.
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(1500));
        app.restart();
    });
    Ok(out)
}

/// Switches to one of Lathe's own DNS servers after saving the current setting.
#[tauri::command]
async fn dns_apply(candidate: String) -> Result<(), String> {
    blocking(move || pcopti_win::dns::apply(&candidate)).await
}

/// Puts the saved DNS setting back.
#[tauri::command]
async fn dns_restore() -> Result<(), String> {
    blocking(pcopti_win::dns::restore).await
}

/// The tools the person added to a game's page.
#[tauri::command]
fn get_game_tools(game_id: String) -> Vec<pcopti_core::game_tools::ToolView> {
    game_tools::list(&game_id)
}

/// Adds a program to a game's page. Only a full .exe path is accepted; nothing is started.
#[tauri::command]
fn add_game_tool(game_id: String, name: String, path: String, args: Option<String>) -> Result<pcopti_core::game_tools::GameTool, String> {
    scanned_game(&game_id)?;
    game_tools::add(&game_id, &name, &path, args.as_deref().unwrap_or(""))
}

#[tauri::command]
fn update_game_tool(id: String, name: String, path: String, args: Option<String>) -> Result<pcopti_core::game_tools::GameTool, String> {
    game_tools::edit(&id, &name, &path, args.as_deref().unwrap_or(""))
}

#[tauri::command]
fn remove_game_tool(id: String) -> Result<(), String> {
    game_tools::remove(&id)
}

/// Starts a saved tool. Refused for a game with online anti-cheat.
#[tauri::command]
async fn launch_game_tool(game_id: String, id: String) -> Result<(), String> {
    blocking(move || game_tools::launch(&id, &scanned_game(&game_id)?)).await
}

/// Opens a scanned game's folder in File Explorer. It only opens: nothing is moved or deleted.
#[tauri::command]
async fn open_game_folder(id: String) -> Result<(), String> {
    blocking(move || pcopti_win::launch::open_folder(&scanned_game(&id)?)).await
}

/// What Lathe's own data files take on disk.
#[tauri::command]
async fn get_data_sizes() -> Result<Vec<pcopti_core::retention::Row>, String> {
    blocking(|| Ok(pcopti_win::retention::report(&journal_path().parent().map(PathBuf::from).unwrap_or_default()))).await
}

/// How many old log lines and scan snapshots "older than N days" (30, 90, 180 or 365) would remove. Writes nothing.
#[tauri::command]
async fn preview_trim(days: u32) -> Result<pcopti_core::retention::Preview, String> {
    blocking(move || pcopti_win::retention::preview(&journal_path().parent().map(PathBuf::from).unwrap_or_default(), days)).await
}

/// Removes them, after the screen showed the numbers. Undoable changes and "PC was fine here" snapshots stay.
#[tauri::command]
async fn trim_old_data(days: u32) -> Result<pcopti_core::retention::Preview, String> {
    blocking(move || {
        let _g = WRITE_LOCK.lock().map_err(|_| "Lathe is busy. Try again.".to_string())?;
        pcopti_win::retention::trim(&journal_path().parent().map(PathBuf::from).unwrap_or_default(), days)
    })
    .await
}

fn icon_cache_file(g: &FoundGame) -> PathBuf {
    // The exe's size and time are part of the key, so a game update with a new icon is re-read.
    let stamp = std::fs::metadata(std::path::Path::new(&g.install_dir).join(&g.exe))
        .map(|m| (m.len(), m.modified().ok().and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok()).map_or(0, |d| d.as_secs())))
        .unwrap_or((0, 0));
    let hash = format!("{}|{}|{}|{}", g.install_dir, g.exe, stamp.0, stamp.1).bytes().fold(0xcbf29ce484222325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100000001b3));
    journal_path().with_file_name("icons").join(format!("{hash:016x}.txt"))
}

/// A game's icon as a PNG data URL, read from its exe once and then kept on disk. None when
/// there is no icon (the UI shows a letter instead).
#[tauri::command]
async fn game_icon(id: String) -> Result<Option<String>, String> {
    blocking(move || {
        // One PowerShell at a time, and none for a game that already failed this run.
        static BUSY: Mutex<()> = Mutex::new(());
        let g = scanned_game(&id)?;
        let file = icon_cache_file(&g);
        if let Ok(url) = std::fs::read_to_string(&file) {
            if url.starts_with("data:image/png;base64,") {
                return Ok(Some(url));
            }
        }
        let _one = BUSY.lock().unwrap_or_else(|e| e.into_inner());
        if failed_icons().lock().unwrap_or_else(|e| e.into_inner()).contains(&id) {
            return Ok(None);
        }
        match pcopti_win::launch::icon_data_url(&g) {
            Ok(url) => {
                if let Some(dir) = file.parent() {
                    let _ = std::fs::create_dir_all(dir);
                }
                let _ = std::fs::write(&file, &url);
                Ok(Some(url))
            }
            Err(_) => {
                failed_icons().lock().unwrap_or_else(|e| e.into_inner()).push(id);
                Ok(None)
            }
        }
    })
    .await
}

#[tauri::command]
async fn fan_stop_test() -> Result<(), String> {
    blocking(pcopti_win::fans::stop_test).await
}

#[tauri::command]
async fn fan_apply() -> Result<(), String> {
    blocking(pcopti_win::fans::apply).await
}

#[tauri::command]
async fn fan_remove() -> Result<(), String> {
    blocking(pcopti_win::fans::remove).await
}

#[tauri::command]
fn watcher_status() -> watcher::Status {
    watcher::status()
}

/// The games whose profile is switched on, with the tweaks to apply. Saved to disk so the
/// watcher keeps working without the UI having been opened.
#[tauri::command]
fn watcher_set_profiles(games: Vec<pcopti_core::watcher::WatchedGame>) -> Result<(), String> {
    watcher::set_profiles(games)
}

#[tauri::command]
fn watcher_set_enabled(enabled: bool) -> Result<(), String> {
    watcher::set_enabled(enabled)
}

#[tauri::command]
fn update_status() -> updater::Status {
    updater::status()
}

/// Checks GitHub now. With `install` set, installs a newer version even when automatic
/// installing is off (the "Install now" button).
#[tauri::command]
async fn update_check(app: tauri::AppHandle, install: bool) -> Result<updater::Status, String> {
    blocking(move || Ok(updater::run(&app, if install { updater::Mode::InstallNow } else { updater::Mode::Manual }))).await
}

#[tauri::command]
fn update_set_auto(enabled: bool) {
    updater::set_auto_install(enabled)
}

/// The release notes to show now, when PC-Opti was just updated.
#[tauri::command]
async fn update_changelog() -> Result<Option<updater::ChangelogInfo>, String> {
    blocking(|| Ok(updater::changelog())).await
}

#[tauri::command]
fn update_changelog_seen() {
    updater::changelog_seen()
}

#[tauri::command]
async fn open_release_page(tag: String) -> Result<(), String> {
    blocking(move || pcopti_win::updater::open_release_page(&tag)).await
}

/// Newest live sensor sample (null until the first one arrives).
#[tauri::command]
async fn get_telemetry() -> Result<Option<serde_json::Value>, String> {
    blocking(pcopti_win::telemetry::latest).await
}

/// Startup measurement for CI: when the environment variable LATHE_STARTUP_REPORT names a file, the first
/// paint writes the page's own timing there. Without the variable (every real run) it does nothing at all.
#[tauri::command]
fn startup_mark(ms: f64) {
    if let Some(path) = std::env::var_os("LATHE_STARTUP_REPORT") {
        let _ = std::fs::write(path, format!("{:.0}", ms));
    }
}

/// What Lathe itself costs right now: its own process and the web view processes it started. The
/// CPU figure is the share of one core since the previous call, so Settings asks every few seconds.
#[tauri::command]
async fn get_self_cost() -> Result<pcopti_core::selfcost::View, String> {
    use std::sync::{Mutex, OnceLock};
    use std::time::Instant;
    static METER: OnceLock<Mutex<pcopti_core::selfcost::CpuMeter>> = OnceLock::new();
    static START: OnceLock<Instant> = OnceLock::new();
    blocking(|| {
        let procs = pcopti_win::selfcost::processes()?;
        let now = START.get_or_init(Instant::now).elapsed().as_millis() as u64;
        let mut meter = METER.get_or_init(Default::default).lock().unwrap_or_else(|e| e.into_inner());
        Ok(pcopti_core::selfcost::view(&procs, std::process::id(), now, &mut meter))
    })
    .await
}

/// One look at the Wi-Fi radio for the radar screen. Read-only; the screen asks about once a second.
#[tauri::command]
async fn radar_sample() -> Result<pcopti_core::radar_view::Snapshot, String> {
    blocking(|| Ok(pcopti_win::wifi::sample())).await
}

/// Forget the quiet level and measure it again.
#[tauri::command]
async fn radar_calibrate() -> Result<(), String> {
    blocking(|| { pcopti_win::wifi::calibrate(); Ok(()) }).await
}

/// 1 (least sensitive) to 5 (most).
#[tauri::command]
async fn radar_sensitivity(level: u8) -> Result<(), String> {
    blocking(move || { pcopti_win::wifi::set_sensitivity(level); Ok(()) }).await
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .setup(|app| {
            // The updater reads its saved state first, before anything else writes to the data folder.
            // A finished restore left a marker so nothing overwrote it; this start has read the restored files.
            let _ = std::fs::remove_file(lathe_data_dir().join(pcopti_core::data_backup::PENDING_FILE));
            tray::start(app.handle());
            updater::start(app.handle().clone());
            // An earlier restore point call may have been killed before it put its setting back.
            std::thread::spawn(|| { let _ = restore::repair(); });
            watcher::start(app.handle().clone());
            drivelat::start();
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            bench::bench_run, bench::bench_list, bench::bench_abort,
            saves::saves_status, saves::saves_download, saves::saves_for_game, saves::saves_backup, saves::saves_restore,
            scan::scan_self_test,
<<<<<<< HEAD
            scan::get_pending_restart, scan::scan_advice, scan::scan_crash_timeline, scan::get_startup_entries, scan::get_reliability_timeline, scan::get_device_inventory, scan::scan_support_report, scan::scan_report_text, scan::scan_report_save, scan::save_support_report, scan::scan_crash_groups,
=======
            scan::get_pending_restart, scan::scan_advice, scan::scan_crash_timeline, scan::get_device_inventory, scan::scan_timings, scan::get_startup_entries, scan::get_reliability_timeline, scan::scan_support_report, scan::scan_report_text, scan::scan_report_save, scan::save_support_report, scan::scan_crash_groups,
>>>>>>> origin/scanner/ui-scan-extras
            get_unlogged_tweak, reset_tweak_to_default,
            history::get_timeline, history::data_export_text, history::data_export_save, history::get_whats_new, history::get_since_fine, history::get_reset_tweaks, history::get_history_snapshots, history::compare_scans, history::mark_fine, history::clear_fine,
            app_version,
            backup_make, backup_preview, backup_restore,
            get_manual_games, manual_game_candidates, add_manual_game, remove_manual_game,
            get_settings_shortcuts, open_settings_page,
            alerts::get_alerts, alerts::dismiss_alert, alerts::snooze_alert,
            get_data_sizes, preview_trim, trim_old_data,
            get_gpu_preferences,
            tray::get_tray_enabled, tray::set_tray_enabled, tray::set_tray_status,
            is_elevated, get_self_check,
            get_system_info,
            get_health,
            get_startup_items,
            set_startup_item,
            get_registry_tweaks,
            apply_registry_tweaks,
            revert_registry_tweak,
            get_log,
            get_tweak_history,
            revert_log_entry,
            get_app_settings,
            reset_app_settings,
            set_restore_point_first,
            get_start_with_windows,
            set_start_with_windows,
            get_restore_points,
            get_restore_check,
            create_restore_point,
            create_restore_point_before_changes,
            restore_to_point,
            claude_key_status,
            claude_key_save,
            claude_key_clear,
            scan::scan_collect,
            scan::scan_claude,
            scan::scan_cancel, scan::scan_sent_log, scan::scan_feedback_add, scan::scan_feedback_list, scan::scan_feedback_remove, scan::scan_feedback_text, scan::scan_feedback_save, scan::scan_ignore, scan::scan_unignore,
            scan::scan_get_level,
            scan::scan_set_level,
            scan::scan_apply_fixes,
            scan::scan_undo_fix,
            scan::scan_left_alone,
            scan::get_known_issues, scan::scan_known_status, scan::scan_known_update,
            scan::scan_windows_support,
            scan::get_boot_history,
            monitors::get_monitors,
            wake::get_wake_report,
            drivelat::drivelat_status, drivelat::drivelat_set_enabled, drivelat::drivelat_view, drivelat::drivelat_clear,
            netlog::netlog_status, netlog::netlog_set_enabled, netlog::netlog_summary, netlog::netlog_clear,
            scan::get_error_digest,
            fan_status,
            fan_setup,
            fan_start_test,
            open_stress_window,
            close_stress_window,
            fan_stop_test,
            fan_apply,
            fan_remove,
            scan_games,
            get_game_tools,
            add_game_tool,
            update_game_tool,
            remove_game_tool,
            launch_game_tool,
            get_shader_cache,
            get_game_upgrades,
            get_power_plan,
            get_page_file,
            get_vram,
            get_upgrade_backups,
            apply_upgrade,
            get_running_tools,
            get_conflict_warning,
            restore_upgrade,
            launch_game,
            dns_measure,
            dns_apply,
            dns_restore,
            get_driver_info,
            get_disk_report,
            open_game_folder,
            game_icon,
            watcher_status,
            watcher_set_profiles,
            watcher_set_enabled,
            update_status,
            update_check,
            update_set_auto,
            update_changelog,
            update_changelog_seen,
            open_release_page,
            get_telemetry,
            radar_sample,
            get_self_cost,
            startup_mark,
            radar_calibrate,
            radar_sensitivity
        ])
        .build(tauri::generate_context!())
        .expect("error while building PC-Opti")
        .run(|_app, event| {
            // Closing PC-Opti while a game runs: put the PC back first.
            if let tauri::RunEvent::Exit = event {
                watcher::shutdown();
            }
        });
}
