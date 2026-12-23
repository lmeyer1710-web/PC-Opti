//! Runs the bundled read-only fact collector (assets/collect.ps1) and returns what it wrote.
//!
//! The script changes nothing on the PC. It writes one facts file and one file of real network and adapter
//! names into a fresh folder; both are read into memory and the folder is deleted straight away, so nothing
//! about the scan stays on disk. The real names never leave this PC.

/// Exposed so CI can check it parses and a test can check it stays read-only.
pub const SCRIPT: &str = include_str!("../assets/collect.ps1");

/// The whole run may not take longer than this. Each collector inside has its own, shorter limit.
pub const LIMIT_SECS: u64 = 300;

static CANCEL: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The file the running script watches. Its appearing means "stop now, keep what you have".
static CANCEL_FILE: std::sync::Mutex<Option<std::path::PathBuf>> = std::sync::Mutex::new(None);

/// After a cancel, how long the script gets to finish cleanly before it is killed.
pub const CANCEL_GRACE_SECS: u64 = 15;

/// Stops a scan that is running. The script keeps what it has read, marks the rest as cancelled and exits, and the
/// facts come back labelled partial. If it does not exit in `CANCEL_GRACE_SECS`, it is killed and the scan is an error.
/// Nothing is changed on the PC either way.
pub fn cancel() {
    CANCEL.store(true, std::sync::atomic::Ordering::SeqCst);
    if let Some(p) = CANCEL_FILE.lock().ok().and_then(|g| g.clone()) {
        let _ = std::fs::write(p, b"stop");
    }
}

pub struct Collected {
    /// `pcopti.facts` JSON, with aliases (network-1, adapter-1) in place of real names.
    pub facts_json: String,
    /// Which alias is which real name, for the screen on this PC only. Never sent, never saved.
    pub aliases_json: String,
}

/// Adds facts to a finished facts file. A file that cannot be read as JSON is returned as it was, so a surprise
/// in the extra facts can never hide what the script found.
pub fn add_facts(facts_json: &str, extra: Vec<serde_json::Value>) -> String {
    let Ok(mut doc) = serde_json::from_str::<serde_json::Value>(facts_json) else { return facts_json.to_string() };
    let Some(list) = doc.get_mut("facts").and_then(|f| f.as_array_mut()) else { return facts_json.to_string() };
    for f in extra {
        let id = f.get("id").and_then(|i| i.as_str()).unwrap_or("").to_string();
        if !list.iter().any(|x| x.get("id").and_then(|i| i.as_str()) == Some(id.as_str())) {
            list.push(f);
        }
    }
    serde_json::to_string(&doc).unwrap_or_else(|_| facts_json.to_string())
}

#[cfg(windows)]
pub fn collect() -> Result<Collected, String> {
    use std::io::Read;
    use std::os::windows::process::CommandExt;
    use std::process::{Command, Stdio};
    use std::time::{Duration, Instant};
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    CANCEL.store(false, std::sync::atomic::Ordering::SeqCst);
    let base = crate::powershell::fans_dir().parent().map(|p| p.join("scan")).ok_or("No data folder")?;
    // Old folders from a scan that was cut short.
    let _ = std::fs::remove_dir_all(&base);
    let dir = base.join(format!("run-{}", std::process::id()));
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not create {}: {e}", dir.display()))?;
    let result = run_in(&dir);
    if let Ok(mut g) = CANCEL_FILE.lock() {
        *g = None;
    }
    let _ = std::fs::remove_dir_all(&base);
    return result;

    fn run_in(dir: &std::path::Path) -> Result<Collected, String> {
        let script = dir.join("collect.ps1");
        // Windows PowerShell 5.1 reads a script as ANSI unless it starts with a UTF-8 byte order mark.
        let mut bytes = vec![0xEF, 0xBB, 0xBF];
        bytes.extend_from_slice(SCRIPT.as_bytes());
        std::fs::write(&script, bytes).map_err(|e| format!("Could not write the scan script: {e}"))?;
        let (facts, aliases) = (dir.join("facts.json"), dir.join("facts.aliases.json"));
        let cancel_file = dir.join("cancel.flag");
        if let Ok(mut g) = CANCEL_FILE.lock() {
            *g = Some(cancel_file.clone());
        }
        // A cancel that came in before the file was known still counts.
        if CANCEL.load(std::sync::atomic::Ordering::SeqCst) {
            let _ = std::fs::write(&cancel_file, b"stop");
        }
        let mut child = Command::new("powershell.exe")
            .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"])
            .arg(&script)
            .arg("-OutFile").arg(&facts)
            .arg("-AliasFile").arg(&aliases)
            .arg("-CancelFile").arg(&cancel_file)
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .map_err(|e| format!("Could not start PowerShell: {e}"))?;
        let (mut so, mut se) = (child.stdout.take().unwrap(), child.stderr.take().unwrap());
        let out_t = std::thread::spawn(move || { let mut b = Vec::new(); let _ = so.read_to_end(&mut b); b });
        let err_t = std::thread::spawn(move || { let mut b = Vec::new(); let _ = se.read_to_end(&mut b); b });
        let start = Instant::now();
        let mut cancelled_at: Option<Instant> = None;
        let status = loop {
            match child.try_wait().map_err(|e| e.to_string())? {
                Some(st) => break st,
                None if CANCEL.load(std::sync::atomic::Ordering::SeqCst) && cancelled_at.get_or_insert_with(Instant::now).elapsed() > Duration::from_secs(CANCEL_GRACE_SECS) => {
                    // It did not stop by itself: no partial result, and nothing was changed.
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("The scan was cancelled. Nothing was changed.".into());
                }
                None if start.elapsed() > Duration::from_secs(LIMIT_SECS) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("The scan took more than five minutes and was stopped. Nothing was changed.".into());
                }
                None => std::thread::sleep(Duration::from_millis(100)),
            }
        };
        let _ = out_t.join();
        let err = String::from_utf8_lossy(&err_t.join().unwrap_or_default()).trim().to_string();
        if !status.success() {
            return Err(if err.is_empty() { "The scan script failed.".into() } else { format!("The scan script failed: {err}") });
        }
        let facts_json = std::fs::read_to_string(&facts).map_err(|e| format!("The scan wrote no result: {e}"))?;
        // Displays come from the display-config API, which PowerShell cannot call: read here and added to the file.
        let now = chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string();
        let extra = match crate::monitors::read() {
            Ok(m) => crate::monitors::facts(&m, &now),
            Err(_) => crate::monitors::failed_facts(&now),
        };
        let facts_json = add_facts(&facts_json, extra);
        // A missing alias file only means there were no names to replace.
        let aliases_json = std::fs::read_to_string(&aliases).unwrap_or_else(|_| "{}".into());
        Ok(Collected { facts_json, aliases_json })
    }
}

#[cfg(not(windows))]
pub fn collect() -> Result<Collected, String> {
    Err(crate::NOT_WINDOWS.into())
}

#[cfg(test)]
mod tests {
    use super::{add_facts, SCRIPT};

    /// The script must not be able to change anything. These verbs would; the only write is the output file.
    #[test]
    fn the_script_has_a_total_time_budget_and_skips_what_it_cannot_start_in_time() {
        let s = SCRIPT;
        assert!(s.contains("$TotalBudgetSeconds"));
        assert!(s.contains("state = 'skipped'"), "a collector that never started is listed, not dropped");
        assert!(s.contains("[Math]::Min($CollectorTimeoutSeconds, $left)"), "no collector may run past the budget");
    }

    #[test]
    fn the_script_stops_cleanly_when_the_cancel_file_appears_and_labels_the_result_partial() {
        let s = SCRIPT;
        assert!(s.contains("$CancelFile"));
        assert!(s.contains("state = 'cancelled'"), "collectors that did not run are listed as cancelled");
        assert!(s.contains("partial = $cancelled"), "the facts file says it is partial");
        assert!(s.contains("WaitOne(200)"), "a cancel is noticed while a collector is running");
        assert!(super::CANCEL_GRACE_SECS >= 5 && super::CANCEL_GRACE_SECS < super::LIMIT_SECS);
    }

    #[test]
    fn the_script_has_no_write_verbs() {
        let lines: Vec<&str> = SCRIPT.lines().filter(|l| !l.trim_start().starts_with('#')).collect();
        let body = lines.join("\n").to_lowercase();
        for bad in [
            "set-itemproperty", "new-itemproperty", "remove-item", "remove-itemproperty", "set-service", "stop-service", "start-service",
            "restart-service", "new-service", "invoke-webrequest", "invoke-restmethod", "start-process", "set-content", "add-content",
            "out-file", "reg add", "reg delete", "netsh", "sc config", "clear-eventlog", "wevtutil", "set-netadapter", "disable-", "enable-",
            "restart-computer", "stop-computer",
        ] {
            assert!(!body.contains(bad), "the collector contains {bad}");
        }
    }

    /// A noisy PC must not stall a scan: the window, the events per query and the time per query are all capped.
    #[test]
    fn the_script_caps_the_window_the_events_and_the_time_per_query() {
        assert!(SCRIPT.contains("[ValidateRange(1, 30)][int]$Days = 30"), "the window is at most 30 days");
        assert!(SCRIPT.contains("$MaxCount = 5000"));
        assert!(SCRIPT.contains("$ReadBudgetSeconds = 10"));
        assert!(SCRIPT.contains("$clock.Elapsed.TotalSeconds -ge $ReadBudgetSeconds"), "a query stops reading at its budget");
        assert!(SCRIPT.contains("$stopped.Value"), "a query that stopped early is marked truncated");
    }

    #[test]
    fn the_script_keeps_names_out_of_the_facts_file() {
        assert!(SCRIPT.contains("-AliasFile") && SCRIPT.contains("CreateNew"));
    }
}

#[cfg(test)]
mod throttle_tests {
    use super::add_facts;
    #[test]
    fn extra_facts_are_added_once_and_a_bad_file_is_left_alone() {
        let base = r#"{"format":"pcopti.facts","version":1,"facts":[{"id":"sys.cpu.name","value":"x","state":"ok"}]}"#;
        let extra = vec![serde_json::json!({"id":"display.count","value":2,"state":"ok"})];
        let once = add_facts(base, extra.clone());
        let doc: serde_json::Value = serde_json::from_str(&once).unwrap();
        assert_eq!(doc["facts"].as_array().unwrap().len(), 2);
        // Adding the same id again does not duplicate it.
        assert_eq!(serde_json::from_str::<serde_json::Value>(&add_facts(&once, extra)).unwrap()["facts"].as_array().unwrap().len(), 2);
        assert_eq!(add_facts("not json", vec![]), "not json");
        assert_eq!(add_facts(r#"{"facts":5}"#, vec![]), r#"{"facts":5}"#);
    }

    #[test]
    fn the_gpu_throttle_collector_only_reads_and_asks_nvidia_smi_by_known_field_names() {
        let s = super::SCRIPT;
        assert!(s.contains("$Collectors['gpu.throttle']"));
        assert!(s.contains("'gpu.throttle' = @('gpu.throttle#*')"), "its facts must be listed as owned, so a timeout reads as not checked");
        for field in ["hw_thermal_slowdown", "sw_thermal_slowdown", "hw_power_brake_slowdown", "sw_power_cap"] {
            assert!(s.contains(field), "{field}");
        }
        assert!(s.contains("clocks_event_reasons") && s.contains("clocks_throttle_reasons"), "newer and older driver names");
        // Only the read-only query form is used, never a setting.
        assert!(s.contains("--query-gpu=") && !s.contains("--applications-clocks") && !s.contains("-pl ") && !s.contains("--power-limit"));
    }
}

#[cfg(test)]
mod errors_tests {
    #[test]
    fn the_recurring_errors_collector_is_owned_and_keeps_no_message_text() {
        let s = super::SCRIPT;
        assert!(s.contains("$Collectors['errors.recurring']"));
        assert!(s.contains("'errors.recurring' = @('errors.recurring')"), "owned, so a timeout reads as not checked");
        let body = &s[s.find("$Collectors['errors.recurring']").unwrap()..s.find("$Collectors['crash.files']").unwrap()];
        assert!(body.contains("Level=2") && body.contains("'local_only'"));
        // Only the source name and id are taken from an event, never its data or text.
        assert!(!body.contains("Read-EventData") && !body.contains("Message") && !body.contains("-Verbose"));
    }
}
