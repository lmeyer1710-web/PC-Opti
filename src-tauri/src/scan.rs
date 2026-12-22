//! The full scan: run the read-only collector, apply the rules, and optionally ask Claude to explain.
//!
//! This release only reports. Nothing here changes a setting. The facts of the last scan stay in memory (never
//! on disk) so the Claude step can use them after the person has seen what would be sent.

use pcopti_ai::{analyse, Analysis, AnthropicTransport, Model};
use pcopti_core::scan::{self, AiInput, FactFile, Report, ScanReportView};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

struct Session {
    file: FactFile,
    #[allow(dead_code)]
    report: Report,
    input: Option<AiInput>,
    now: scan::Time,
}

static SESSION: Mutex<Option<Session>> = Mutex::new(None);
static RUNNING: AtomicBool = AtomicBool::new(false);

/// Only these words may be turned into text for Claude; the screen offers exactly this list.
const SYMPTOMS: [(&str, &str); 5] = [("wifi", "Wi-Fi drops"), ("crash", "crashes or restarts"), ("freeze", "freezes"), ("slow", "slow"), ("all", "just check everything")];

#[derive(Deserialize)]
pub struct Options {
    #[serde(default)]
    symptoms: Vec<String>,
    #[serde(default)]
    note: String,
    #[serde(default)]
    ai: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Collect {
    report: ScanReportView,
    sent_text: Option<String>,
    claude_status: &'static str,
}

#[derive(Serialize)]
pub struct ClaudeAnswer {
    opinions: Vec<scan::OpinionView>,
    claude: &'static str,
    note: Option<String>,
}

fn now_secs() -> scan::Time {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs() as scan::Time).unwrap_or(0)
}

/// What the person said, in words we chose, followed by their own note.
fn description(o: &Options) -> String {
    let said: Vec<&str> = o.symptoms.iter().filter_map(|s| SYMPTOMS.iter().find(|(k, _)| k == s).map(|(_, l)| *l)).collect();
    let mut out = String::new();
    if !said.is_empty() {
        out.push_str(&format!("The person says: {}. ", said.join(", ")));
    }
    out.push_str(o.note.trim());
    out
}

struct Guard;
impl Drop for Guard {
    fn drop(&mut self) {
        RUNNING.store(false, Ordering::SeqCst);
    }
}

#[tauri::command]
pub async fn scan_collect(options: Options) -> Result<Collect, String> {
    if RUNNING.swap(true, Ordering::SeqCst) {
        return Err("A scan is already running.".into());
    }
    let _guard = Guard;
    let collected = crate::blocking(pcopti_win::collector::collect).await?;
    let file: FactFile = serde_json::from_str(&collected.facts_json).map_err(|e| format!("The scan result could not be read: {e}"))?;
    let now = now_secs();
    let report = scan::evaluate(&file, now);
    let steps = scan::manual_steps();
    let key_saved = if options.ai { crate::blocking(pcopti_win::secret::is_saved).await.unwrap_or(false) } else { false };
    let input = scan::build_input(&file, &report, now, &scan::catalog(&steps), &description(&options));
    let sent = (options.ai && key_saved).then(|| input.as_ref().map(|i| i.to_json())).flatten();
    let view = scan::view(&file, &report, input.as_ref(), now, sent.clone().unwrap_or_default());
    let claude_status = if !options.ai { "off" } else if !key_saved { "nokey" } else { "ok" };
    *SESSION.lock().unwrap() = Some(Session { file, report, input, now });
    Ok(Collect { report: view, sent_text: sent, claude_status })
}

#[tauri::command]
pub async fn scan_claude() -> Result<ClaudeAnswer, String> {
    let (file, input, now) = {
        let s = SESSION.lock().unwrap();
        let s = s.as_ref().ok_or("There is no scan to explain. Run a scan first.")?;
        (s.file.clone(), s.input.clone(), s.now)
    };
    let key = crate::blocking(pcopti_win::secret::load).await?.ok_or("No Claude key is saved.")?;
    let transport = AnthropicTransport::new(key);
    match analyse(&transport, Model::Opus, input.as_ref()).await {
        Analysis::Done { checked, .. } => {
            let opinions = scan::opinions(&checked, &file, now, &scan::manual_steps());
            Ok(ClaudeAnswer { opinions, claude: "ok", note: None })
        }
        Analysis::NotRun { why, .. } => Ok(ClaudeAnswer { opinions: vec![], claude: "failed", note: Some(why.message().into()) }),
    }
}

/// Stops the collector if a scan is running. Harmless otherwise.
#[tauri::command]
pub fn scan_cancel() {
    pcopti_win::collector::cancel();
}
