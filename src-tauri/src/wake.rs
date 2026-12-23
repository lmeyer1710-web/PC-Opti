//! The "Who woke my PC" command. Read-only. It only raises the Windows administrator prompt when the screen says
//! the person pressed the button that allows it; a "no" at the prompt changes nothing.

use pcopti_core::wake::WakeReport;
use pcopti_win::wake_report::{self, WakeError};

/// Errors are one of `needs-admin`, `declined`, or a plain sentence, so the screen can offer the right next step.
#[tauri::command]
pub async fn get_wake_report(ask: bool) -> Result<WakeReport, String> {
    crate::blocking(move || {
        wake_report::read(ask).map_err(|e| match e {
            WakeError::NeedsAdmin => "needs-admin".to_string(),
            WakeError::Declined => "declined".to_string(),
            WakeError::Failed(_) => e.message(),
        })
    })
    .await
}
