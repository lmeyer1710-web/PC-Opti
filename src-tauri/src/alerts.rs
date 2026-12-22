//! Commands for the alerts list on Home. The list is kept in %APPDATA%\PC-Opti\alerts.json and is
//! filled from real scan findings only. Nothing here shows a pop-up.

use pcopti_core::alerts::{Alert, AlertStore, Candidate, Past};
use serde::Serialize;
use std::sync::Mutex;

/// One reader or writer of the file at a time.
static LOCK: Mutex<()> = Mutex::new(());

fn path() -> std::path::PathBuf {
    crate::journal_path().with_file_name("alerts.json")
}

fn now() -> i64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AlertsView {
    alerts: Vec<Alert>,
    history: Vec<Past>,
    /// Exactly the alerts shown above; never more.
    count: usize,
}

fn view(s: &AlertStore) -> AlertsView {
    let t = now();
    AlertsView { alerts: s.visible(t).into_iter().cloned().collect(), history: s.history.clone(), count: s.count(t) }
}

/// Called after a scan with its findings. A finding becomes an alert only with evidence.
pub fn sync_from_scan(findings: &[pcopti_core::scan::FindingView]) {
    let found: Vec<Candidate> = findings
        .iter()
        .map(|f| Candidate { key: f.id.clone(), source: "scan".into(), title: f.title.to_string(), text: f.line.to_string(), severity: f.severity.to_string(), evidence: f.evidence.len() })
        .collect();
    let _g = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let p = path();
    if let Ok(mut s) = AlertStore::load(&p) {
        s.sync(&found, now());
        let _ = s.save(&p);
    }
}

#[tauri::command]
pub async fn get_alerts() -> Result<AlertsView, String> {
    crate::blocking(|| {
        let _g = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        Ok(view(&AlertStore::load(&path())?))
    })
    .await
}

#[tauri::command]
pub async fn dismiss_alert(key: String) -> Result<AlertsView, String> {
    crate::blocking(move || {
        let _g = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let p = path();
        let mut s = AlertStore::load(&p)?;
        s.dismiss(&key, now());
        s.save(&p)?;
        Ok(view(&s))
    })
    .await
}

/// `hours` must be 1, 24 or 168.
#[tauri::command]
pub async fn snooze_alert(key: String, hours: i64) -> Result<AlertsView, String> {
    crate::blocking(move || {
        let _g = LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let p = path();
        let mut s = AlertStore::load(&p)?;
        s.snooze(&key, hours, now())?;
        s.save(&p)?;
        Ok(view(&s))
    })
    .await
}
