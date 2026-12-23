//! Live sensor readings: one long-running PowerShell process samples Windows performance counters
//! about once a second and prints one JSON line per sample. This module keeps the newest line.
//!
//! GPU load uses the same counters as Task Manager (\GPU Engine(*)\Utilization Percentage):
//! per GPU and engine type (3D, copy, video decode...), the utilisation of every process is added
//! up, and the busiest engine is the GPU's load. CPU load and clock use \Processor Information,
//! also as Task Manager does. GPU temperature and clock come from nvidia-smi when it's installed.
//! `gpuThrottle` is the card's clock-event-reason bit mask from nvidia-smi (null when it cannot be read): 0x8 is a
//! hardware slowdown, 0x40 a hardware thermal slowdown and 0x80 a power brake.

use serde_json::Value;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

/// Exposed so it can be checked for syntax in CI.
pub const SCRIPT: &str = include_str!("../assets/telemetry.ps1");

/// When nobody has asked for a sample for this long, the sampler sleeps. Nothing is read, no counters, no
/// nvidia-smi. The window being minimized or on another virtual desktop is the usual reason.
const IDLE_AFTER: Duration = Duration::from_secs(5);

/// A sample older than this is not shown: after a pause the screen says "no reading" instead of an old number.
const STALE_AFTER: Duration = Duration::from_secs(5);

static LATEST: Mutex<Option<(Instant, Value)>> = Mutex::new(None);
static LAST_ASKED: Mutex<Option<Instant>> = Mutex::new(None);
static STARTED: OnceLock<Result<(), String>> = OnceLock::new();

/// True when the sampler should sleep: nobody has asked for a sample lately.
fn should_pause(now: Instant, last_asked: Option<Instant>) -> bool {
    last_asked.is_none_or(|t| now.saturating_duration_since(t) > IDLE_AFTER)
}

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
                *LATEST.lock().unwrap() = Some((Instant::now(), v));
            }
        }
    });
    // The sampler looks for this file before each reading and sleeps while it exists. It ends with
    // the app: the thread stops when the file can no longer be written or the app exits.
    let pause = path.with_file_name("telemetry.pause");
    let _ = std::fs::remove_file(&pause);
    std::thread::spawn(move || loop {
        let want = should_pause(Instant::now(), *LAST_ASKED.lock().unwrap());
        let _ = if want { std::fs::write(&pause, b"") } else { std::fs::remove_file(&pause).or(Ok(())) };
        std::thread::sleep(Duration::from_secs(1));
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
    *LAST_ASKED.lock().unwrap() = Some(Instant::now());
    Ok(LATEST.lock().unwrap().as_ref().filter(|(t, _)| t.elapsed() <= STALE_AFTER).map(|(_, v)| v.clone()))
}

#[cfg(test)]
mod tests {
    #[test]
    fn script_reads_the_counters_task_manager_uses() {
        assert!(super::SCRIPT.contains(r"\GPU Engine(*)\Utilization Percentage"));
        assert!(super::SCRIPT.contains("% Processor Utility"));
        assert!(super::SCRIPT.contains("Get-Process -Id $Parent"));
    }

    #[test]
    fn script_reads_the_clock_event_reasons_once_by_either_driver_name_and_never_runs_what_it_reads() {
        let sc = super::SCRIPT;
        assert!(sc.contains("clocks_event_reasons.active") && sc.contains("clocks_throttle_reasons.active"));
        assert!(sc.contains("gpuThrottle = $null"), "the key is always there, null when unreadable");
        // Only an exact hex number is accepted, and it is converted, not evaluated.
        assert!(sc.contains("-match '^0[xX]([0-9a-fA-F]{1,16})$'"));
        assert!(sc.contains("[Convert]::ToUInt64($matches[1], 16)"));
        // A driver that answers neither name is not asked again every second.
        assert!(sc.contains("$reasonFields = @()"));
        for forbidden in ["Invoke-Expression", "iex ", "Start-Process"] {
            assert!(!sc.to_lowercase().contains(&forbidden.to_lowercase()), "{forbidden}");
        }
    }

    #[test]
    fn script_sleeps_while_the_pause_file_exists() {
        assert!(super::SCRIPT.contains("telemetry.pause"));
        assert!(super::SCRIPT.contains("Start-Sleep"));
    }

    #[test]
    fn sleeps_when_nobody_asked_lately_and_wakes_when_asked() {
        use std::time::{Duration, Instant};
        let now = Instant::now();
        assert!(super::should_pause(now, None));
        assert!(!super::should_pause(now, Some(now)));
        assert!(!super::should_pause(now, Some(now - Duration::from_secs(4))));
        assert!(super::should_pause(now, Some(now - Duration::from_secs(6))));
    }
}
