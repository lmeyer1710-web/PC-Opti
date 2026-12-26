//! One game's readiness list, put together from checks Lathe already runs for that game. Read-only: it reads the
//! game's folder properties and the save backups Lathe already made, and changes nothing.
//! Checks that have no per-game reader yet are listed as "not measured", never "ok".

use pcopti_core::game_readiness::{compose, drive_reading, Check, Reading, Readiness, State};

fn saves_reading(s: &crate::saves::GameSaves) -> Reading {
    let (state, text) = if let Some(b) = s.backups.first() {
        (State::Ok, format!("The newest backup of this game's saves is from {}.", b.taken_at))
    } else if !s.list_downloaded {
        (State::NotMeasured, "Lathe does not have the list of save folders yet, so it cannot tell where this game keeps its saves.".to_string())
    } else if !s.known || s.folders.is_empty() {
        (State::NotMeasured, "Lathe did not find a save folder for this game.".to_string())
    } else {
        (State::NeedsAttention, "This game has saves and Lathe has not backed them up. A backup is a copy; nothing is changed or deleted.".to_string())
    };
    Reading { check: Check::Saves, state, text }
}

/// The readiness rows for one game, in the order the game's page shows them.
#[tauri::command]
pub async fn get_game_readiness(id: String) -> Result<Readiness, String> {
    let game = {
        let id = id.clone();
        crate::blocking(move || crate::scanned_game(&id)).await?
    };
    let dir = game.install_dir.clone();
    let kind = crate::blocking(move || Ok(pcopti_win::drivekind::kind_of(std::path::Path::new(&dir)))).await?;
    let mut readings = vec![drive_reading(kind)];
    if let Ok(s) = crate::saves::saves_for_game(id).await {
        readings.push(saves_reading(&s));
    }
    Ok(compose(readings))
}
