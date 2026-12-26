//! If Lathe itself crashes, leave a cleaned note in the data folder and offer it at the next start. Nothing is sent.

use std::path::PathBuf;

fn note_path() -> PathBuf {
    crate::journal_path().with_file_name("crash-note.txt")
}

fn seen_path() -> PathBuf {
    crate::journal_path().with_file_name("crash-note-seen.txt")
}

fn private_names() -> Vec<String> {
    ["USERNAME", "COMPUTERNAME", "USERDOMAIN"].iter().filter_map(|k| std::env::var(k).ok()).collect()
}

/// Installs the panic hook. The earlier hook still runs, so the usual message and any other handler are kept. Writing
/// the note is best effort: a failure to write is ignored, because a crash must not cause a second one.
pub fn install() {
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let at = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0);
        let where_ = info.location().map(|l| format!("{}:{}", l.file(), l.line())).unwrap_or_default();
        let message = if let Some(s) = info.payload().downcast_ref::<&str>() {
            (*s).to_string()
        } else if let Some(s) = info.payload().downcast_ref::<String>() {
            s.clone()
        } else {
            "an error without text".to_string()
        };
        let text = pcopti_core::crash_note::note(env!("CARGO_PKG_VERSION"), &pcopti_core::scan::fmt_time(at), &where_, &message, &private_names());
        let _ = pcopti_core::atomic::write(&note_path(), text.as_bytes());
        previous(info);
    }));
}

/// The crash note left by an earlier run, or nothing. It stays until the person dismisses it.
#[tauri::command]
pub fn crash_note_pending() -> Option<String> {
    std::fs::read_to_string(note_path()).ok().filter(|t| !t.trim().is_empty())
}

/// Moves the note aside so it is not offered again. The copy stays in the data folder.
#[tauri::command]
pub fn crash_note_dismiss() -> Result<(), String> {
    match std::fs::rename(note_path(), seen_path()) {
        Ok(()) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(e) => {
            // A rename can fail when the old copy is open; removing the note still stops it being offered.
            std::fs::remove_file(note_path()).map_err(|_| format!("Could not put the note away: {e}"))
        }
    }
}
