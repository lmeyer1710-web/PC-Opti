//! The optional tray icon. Off by default: when it is off, no icon, menu or timer exists. The setting
//! lives in %APPDATA%\PC-Opti\tray.json. The menu opens Lathe or tells the screen what to show; it
//! does not change anything on the PC.

use pcopti_core::tray::{self, Status, TraySetting};
use std::path::PathBuf;
use std::sync::Mutex;
use tauri::image::Image;
use tauri::menu::{IsMenuItem, Menu, MenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager, Wry};

const ID: &str = "lathe-tray";
/// The last colour shown, so a new icon starts with the right one.
static STATUS: Mutex<Option<u8>> = Mutex::new(None);

fn setting_path() -> PathBuf {
    crate::journal_path().with_file_name("tray.json")
}

fn code(s: Status) -> u8 {
    match s {
        Status::Good => 0,
        Status::Notice => 1,
        Status::Warn => 2,
    }
}

fn decode(c: u8) -> Status {
    match c {
        1 => Status::Notice,
        2 => Status::Warn,
        _ => Status::Good,
    }
}

fn current() -> Status {
    STATUS.lock().ok().and_then(|g| *g).map_or(Status::Good, decode)
}

fn icon(s: Status) -> Image<'static> {
    Image::new_owned(tray::icon_rgba(s), tray::ICON_SIZE, tray::ICON_SIZE)
}

fn show_window(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
    }
}

fn on_menu(app: &AppHandle, id: &str) {
    match id {
        "open" => show_window(app),
        // The screen decides what to open or start; the tray only asks.
        "quick-scan" | "games" => {
            show_window(app);
            let _ = app.emit("tray-action", id);
        }
        "quit" => app.exit(0),
        _ => {}
    }
}

fn create(app: &AppHandle) -> Result<(), String> {
    if app.tray_by_id(ID).is_some() {
        return Ok(());
    }
    let items: Vec<MenuItem<Wry>> = tray::MENU.iter().map(|(id, label)| MenuItem::with_id(app, *id, *label, true, None::<&str>)).collect::<Result<_, _>>().map_err(|e| e.to_string())?;
    let refs: Vec<&dyn IsMenuItem<Wry>> = items.iter().map(|i| i as &dyn IsMenuItem<Wry>).collect();
    let menu = Menu::with_items(app, &refs).map_err(|e| e.to_string())?;
    let s = current();
    TrayIconBuilder::with_id(ID)
        .icon(icon(s))
        .tooltip(tray::tooltip(s))
        .menu(&menu)
        .on_menu_event(|app, ev| on_menu(app, ev.id.as_ref()))
        .build(app)
        .map(|_| ())
        .map_err(|e| e.to_string())
}

/// Called once at start: creates the icon only if the person turned it on.
pub fn start(app: &AppHandle) {
    if TraySetting::load(&setting_path()).enabled {
        let _ = create(app);
    }
}

#[tauri::command]
pub fn get_tray_enabled() -> bool {
    TraySetting::load(&setting_path()).enabled
}

#[tauri::command]
pub fn set_tray_enabled(app: AppHandle, on: bool) -> Result<bool, String> {
    TraySetting { enabled: on }.save(&setting_path())?;
    if on {
        create(&app)?;
    } else {
        // Dropping the handle removes the icon; nothing keeps running afterwards.
        drop(app.remove_tray_by_id(ID));
    }
    Ok(on)
}

/// The screen reports how many warnings and notices are showing; the icon colour follows. A no-op while the tray is off.
#[tauri::command]
pub fn set_tray_status(app: AppHandle, warn: usize, notice: usize) {
    let s = tray::status(warn, notice);
    if let Ok(mut g) = STATUS.lock() {
        *g = Some(code(s));
    }
    if let Some(t) = app.tray_by_id(ID) {
        let _ = t.set_icon(Some(icon(s)));
        let _ = t.set_tooltip(Some(tray::tooltip(s)));
    }
}
