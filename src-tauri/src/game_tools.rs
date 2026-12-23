//! The per-game tool list: stored on this PC, started on request, never for a game with online anti-cheat.

use pcopti_core::game_tools::{may_launch, GameTool, ToolStore, ToolView};
use pcopti_core::games::FoundGame;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};

fn path() -> PathBuf {
    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join("PC-Opti").join("game-tools.json")
}

fn store() -> &'static Mutex<ToolStore> {
    static STORE: OnceLock<Mutex<ToolStore>> = OnceLock::new();
    STORE.get_or_init(|| Mutex::new(std::fs::read_to_string(path()).ok().and_then(|s| serde_json::from_str::<ToolStore>(&s).ok()).unwrap_or_default().sanitized()))
}

fn save(s: &ToolStore) -> Result<(), String> {
    let p = path();
    if let Some(dir) = p.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = p.with_extension("json.tmp");
    std::fs::write(&tmp, serde_json::to_string_pretty(s).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, p).map_err(|e| e.to_string())
}

fn lock() -> std::sync::MutexGuard<'static, ToolStore> {
    store().lock().unwrap_or_else(|e| e.into_inner())
}

/// The game's tools, each marked when its program file is no longer where the path says.
pub fn list(game_id: &str) -> Vec<ToolView> {
    let tools: Vec<GameTool> = lock().for_game(game_id).into_iter().cloned().collect();
    pcopti_core::game_tools::view(tools, &|p| std::path::Path::new(p).is_file())
}

pub fn edit(id: &str, name: &str, path: &str, args: &str) -> Result<GameTool, String> {
    let mut s = lock();
    let mut next = s.clone();
    let tool = next.edit(id, name, path, args)?;
    save(&next)?;
    *s = next;
    Ok(tool)
}

pub fn add(game_id: &str, name: &str, path: &str, args: &str) -> Result<GameTool, String> {
    let mut s = lock();
    let mut next = s.clone();
    let tool = next.add(game_id, name, path, args)?;
    save(&next)?;
    *s = next;
    Ok(tool)
}

pub fn remove(id: &str) -> Result<(), String> {
    let mut s = lock();
    let mut next = s.clone();
    if !next.remove(id) {
        return Err("That tool is not on the list.".into());
    }
    save(&next)?;
    *s = next;
    Ok(())
}

/// Starts a saved tool for a game. The game is checked again for anti-cheat at this moment.
pub fn launch(id: &str, game: &FoundGame) -> Result<(), String> {
    let tool = lock().get(id).cloned().ok_or("That tool is not on the list.")?;
    if !tool.is_sound() {
        return Err("That tool's entry is not valid, so Lathe will not start it.".into());
    }
    if tool.game_id != game.id {
        return Err("That tool belongs to another game.".into());
    }
    if !std::path::Path::new(&tool.path).is_file() {
        return Err("That program is not there any more. Edit its path or remove it from the list.".into());
    }
    may_launch(pcopti_core::upscalers::is_online_game(&pcopti_win::upscalers::walk(std::path::Path::new(&game.install_dir)).names))?;
    pcopti_win::launch::launch_tool(&tool.path, &tool.args)
}
