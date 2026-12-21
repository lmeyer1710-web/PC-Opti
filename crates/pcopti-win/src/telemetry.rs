//! Live sensor readings: one long-running PowerShell process samples Windows performance counters
//! about once a second and prints one JSON line per sample. This module keeps the newest line.
//!
//! GPU load uses the same counters as Task Manager (\GPU Engine(*)\Utilization Percentage):
//! per GPU and engine type (3D, copy, video decode...), the utilisation of every process is added
//! up, and the busiest engine is the GPU's load. CPU load and clock use \Processor Information,
//! also as Task Manager does. GPU temperature and clock come from nvidia-smi when it's installed.

use serde_json::Value;
use std::sync::{Mutex, OnceLock};

/// Exposed so it can be checked for syntax in CI.
pub const SCRIPT: &str = include_str!("../assets/telemetry.ps1");

static LATEST: Mutex<Option<Value>> = Mutex::new(None);
static STARTED: OnceLock<Result<(), String>> = OnceLock::new();

/// Starts the sampler once; it exits by itself when the app closes.
#[cfg(windows)]
fn start() -> Result<(), String> {
    use std::io::{BufRead, BufReader};
    use std::os::windows::process::CommandExt;
    use std::process::{Command, Stdio};
    let path = crate::powershell::fans_dir().parent().map(|p| p.join("telemetry.ps1")).ok_or("No data folder")?;
    std::fs::create_dir_all(path.parent().unwrap()).map_err(|e| e.to_string())?;
    std::fs::write(&path, SCRIPT).map_err(|e| format!("Could not write the sensor script: {e}"))?;
    let mut child = Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(&path)
        .args(["-Parent", &std::process::id().to_string()])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .creation_flags(0x0800_0000)
        .spawn()
        .map_err(|e| format!("Could not start the sensor reader: {e}"))?;
    let out = child.stdout.take().ok_or("No sensor output")?;
    std::thread::spawn(move || {
        for line in BufReader::new(out).lines().map_while(Result::ok) {
            if let Ok(v) = serde_json::from_str::<Value>(&line) {
                *LATEST.lock().unwrap() = Some(v);
            }
        }
    });
    Ok(())
}

#[cfg(not(windows))]
fn start() -> Result<(), String> {
    Err(crate::NOT_WINDOWS.into())
}

/// The newest sample, or None while the first one (about 2 seconds) is still coming.
pub fn latest() -> Result<Option<Value>, String> {
    STARTED.get_or_init(start).clone()?;
    Ok(LATEST.lock().unwrap().clone())
}

#[cfg(test)]
mod tests {
    #[test]
    fn script_reads_the_counters_task_manager_uses() {
        assert!(super::SCRIPT.contains(r"\GPU Engine(*)\Utilization Percentage"));
        assert!(super::SCRIPT.contains("% Processor Utility"));
        assert!(super::SCRIPT.contains("Get-Process -Id $Parent"));
    }
}
