//! Fan control: sensors, the fan test and automatic fan curves.
//! The work is done by a bundled PowerShell script (assets/fans.ps1) that reads sensors through
//! LibreHardwareMonitor. This module writes it to disk, runs it and turns its answers into JSON.

use crate::powershell::{fans_dir, run_fans, spawn_fans};
use serde_json::Value;
use std::path::PathBuf;

const SCRIPT: &str = include_str!("../assets/fans.ps1");

/// SHA-256 (lowercase hex) of the script exactly as `write_script` writes it. The installer of the SYSTEM startup
/// task compares the copy it makes with this, so a script swapped in the data folder is never run as SYSTEM.
pub fn script_sha256() -> String {
    use sha2::{Digest, Sha256};
    Sha256::digest(script_bytes()).iter().map(|b| format!("{b:02x}")).collect()
}

fn script_bytes() -> Vec<u8> {
    // PowerShell 5.1 reads a script as ANSI unless it starts with a UTF-8 byte order mark.
    let mut bytes = vec![0xEF, 0xBB, 0xBF];
    bytes.extend_from_slice(SCRIPT.as_bytes());
    bytes
}

/// Where the script runs from when this process is an administrator: a folder under Program Files, which only
/// administrators can write, so a script they run elevated cannot have been swapped by an ordinary user. A process
/// that is not an administrator cannot create it; it falls back to the data folder, where nothing runs with more
/// rights than the user already has.
#[cfg(windows)]
fn protected_script_dir() -> Option<PathBuf> {
    std::env::var_os("ProgramFiles").map(|p| PathBuf::from(p).join("PC-Opti").join("fan-run"))
}

/// Writes the script and returns its path (overwriting any older copy).
pub fn write_script() -> Result<PathBuf, String> {
    let bytes = script_bytes();
    #[cfg(windows)]
    if let Some(dir) = protected_script_dir() {
        let path = dir.join("fans.ps1");
        if std::fs::create_dir_all(&dir).is_ok() && std::fs::write(&path, &bytes).is_ok() {
            return Ok(path);
        }
    }
    let dir = fans_dir();
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not create {}: {e}", dir.display()))?;
    let path = dir.join("fans.ps1");
    std::fs::write(&path, bytes).map_err(|e| format!("Could not write the fan script: {e}"))?;
    Ok(path)
}

fn data_arg() -> String {
    fans_dir().to_string_lossy().to_string()
}

/// "CpuTemp" -> "cpuTemp", all the way down, so the UI gets camelCase like every other command.
pub fn camel(v: Value) -> Value {
    match v {
        Value::Object(m) => Value::Object(
            m.into_iter()
                .map(|(k, v)| {
                    let mut c = k.chars();
                    let key = match c.next() {
                        Some(f) => f.to_lowercase().collect::<String>() + c.as_str(),
                        None => k,
                    };
                    (key, camel(v))
                })
                .collect(),
        ),
        Value::Array(a) => Value::Array(a.into_iter().map(camel).collect()),
        other => other,
    }
}

pub fn status() -> Result<Value, String> {
    let out = run_fans(&["-Action", "Status", "-DataDir", &data_arg()])?;
    serde_json::from_str::<Value>(&out).map(camel).map_err(|e| format!("Could not read fan status: {e}"))
}

/// Installs the sensor library and the PawnIO driver when missing.
pub fn setup() -> Result<String, String> {
    run_fans(&["-Action", "Setup", "-DataDir", &data_arg()])
}

/// `load` is "cpu", "gpu" (CPU on half the cores while PC-Opti's 3D window loads the card) or "game".
pub fn load_arg(load: &str) -> Result<&'static str, String> {
    match load {
        "cpu" => Ok("Cpu"),
        "gpu" => Ok("Gpu"),
        "game" => Ok("Game"),
        other => Err(format!("Unknown test load \"{other}\"")),
    }
}

pub fn start_test(load: &str, cpu_target: u32, gpu_target: u32) -> Result<(), String> {
    let load = load_arg(load)?;
    spawn_fans(&["-Action", "Test", "-DataDir", &data_arg(), "-Load", load, "-CpuTarget", &cpu_target.to_string(), "-GpuTarget", &gpu_target.to_string(), "-ExpectedSha256", &script_sha256()])
}

pub fn stop_test() -> Result<(), String> {
    run_fans(&["-Action", "Stop", "-DataDir", &data_arg()]).map(|_| ())
}

/// Starts automatic fan control now and at every boot.
pub fn apply() -> Result<(), String> {
    run_fans(&["-Action", "Apply", "-DataDir", &data_arg(), "-ExpectedSha256", &script_sha256()]).map(|_| ())
}

/// Removes automatic fan control and hands the fans back to the BIOS.
pub fn remove() -> Result<(), String> {
    run_fans(&["-Action", "Remove", "-DataDir", &data_arg()]).map(|_| ())
}

#[cfg(test)]
mod tests {
    #[test]
    fn test_loads_map_to_script_names_and_reject_the_rest() {
        assert_eq!(super::load_arg("gpu").unwrap(), "Gpu");
        assert_eq!(super::load_arg("cpu").unwrap(), "Cpu");
        assert_eq!(super::load_arg("game").unwrap(), "Game");
        assert!(super::load_arg("rm -rf").is_err());
    }

    use super::*;

    #[test]
    fn keys_become_camel_case() {
        let v = camel(serde_json::json!({"CpuTemp": 1, "Fans": [{"Fan": "a", "LoadDuty": 40}]}));
        assert_eq!(v["cpuTemp"], 1);
        assert_eq!(v["fans"][0]["loadDuty"], 40);
    }

    #[test]
    fn script_has_every_action_and_the_safety_limits() {
        for a in ["'Status'", "'Setup'", "'Test'", "'Stop'", "'Apply'", "'Remove'", "'Service'"] {
            assert!(SCRIPT.contains(a), "missing action {a}");
        }
        assert!(SCRIPT.contains("Safety stop"));
        assert!(SCRIPT.contains("Reset-PCOptiFans"));
    }

    #[test]
    fn the_hash_is_of_the_bytes_that_are_written_including_the_byte_order_mark() {
        let h = script_sha256();
        assert_eq!(h.len(), 64);
        assert!(h.chars().all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase()));
        assert_eq!(&script_bytes()[..3], &[0xEF, 0xBB, 0xBF]);
        assert_eq!(h, script_sha256(), "the same every time");
        let mut other = script_bytes();
        other.push(b' ');
        use sha2::{Digest, Sha256};
        let changed: String = Sha256::digest(&other).iter().map(|b| format!("{b:02x}")).collect();
        assert_ne!(h, changed, "one extra byte changes it");
    }

    #[test]
    fn the_system_task_runs_a_checked_copy_from_a_locked_folder_not_the_data_folder() {
        let install = SCRIPT.split("function Install-PCOptiFanService").nth(1).unwrap().split("function Stop-PCOptiFanService").next().unwrap();
        assert!(install.contains("Protect-PCOptiServiceDir"), "locks the folder first");
        assert!(install.contains("Test-PCOptiServiceDirLocked"), "checks the lock held");
        assert!(install.contains("Get-PCOptiFileHash $script") && install.contains("ExpectedSha256"), "checks the copy's hash");
        assert!(install.contains("-File `\"$script`\"") && install.contains("-DataDir `\"$dir`\""), "the task runs the copy with the locked folder as its data");
        assert!(!install.contains("-File `\"$EntryScript`\""), "never the script in the user's folder");
        assert!(SCRIPT.contains("Join-Path $env:ProgramFiles 'PC-Opti\\fan-service'"));
        assert!(SCRIPT.contains("*S-1-5-32-545:(OI)(CI)RX"), "ordinary users may read and run only");
        assert!(!SCRIPT.contains("(OI)(CI)M") && !SCRIPT.contains("S-1-5-32-545:(OI)(CI)F"));
    }

    #[test]
    fn removing_the_service_also_removes_its_folder() {
        let remove = SCRIPT.split("function Uninstall-PCOptiFanService").nth(1).unwrap().split("# ----").next().unwrap();
        assert!(remove.contains("Unregister-ScheduledTask") && remove.contains("Get-PCOptiServiceDir"));
    }

    #[test]
    fn the_uninstaller_removes_the_task_and_folders_the_script_creates() {
        let hook = include_str!("../../../src-tauri/windows/hooks.nsh");
        let conf = include_str!("../../../src-tauri/tauri.conf.json");
        assert!(conf.contains("\"installerHooks\": \"windows/hooks.nsh\""), "the NSIS installer must use the hook");
        assert!(hook.contains("NSIS_HOOK_PREUNINSTALL"));
        // The names in the hook must be the ones the script installs.
        assert!(SCRIPT.contains("$script:FanTaskName = 'PCOpti Fan Control'") && hook.contains("PCOpti Fan Control"));
        assert!(SCRIPT.contains("'PC-Opti\\fan-service'") && hook.contains("PC-Opti\\fan-service"));
        assert!(hook.contains("/delete /tn") && hook.contains("Remove-Item"));
        assert!(hook.contains("${If} $UpdateMode <> 1"), "an update must not remove the fan task or ask for permission");
        let code: String = hook.lines().filter(|l| !l.trim_start().starts_with(';')).collect::<Vec<_>>().join("\n");
        assert!(!code.contains("$APPDATA"), "the journal and settings in %APPDATA% (roaming) are never touched; the rename step only touches the old install folder under $LOCALAPPDATA");
        assert!(code.contains("PC-Opti\\fans\\\"") || code.contains("PC-Opti\\fans"), "ProgramData is cleaned only under PC-Opti\\fans");
        assert!(!code.contains("ProgramData \\\"PC-Opti\\\") -Recurse"), "the whole ProgramData\\PC-Opti folder is never deleted recursively");
        assert!(hook.contains("runas"), "removing a SYSTEM task needs administrator rights");
        assert!(!hook.contains("PawnIO_setup") && !hook.to_lowercase().contains("uninstall pawnio"), "the shared driver is left alone");
    }

    #[test]
    fn the_rename_step_removes_the_old_install_as_an_update() {
        // The pre-install step runs the old PC-Opti uninstaller. Without /UPDATE that uninstaller would run the fan cleanup:
        // a permission prompt, and the fan task deleted by a plain upgrade.
        let hook = include_str!("../../../src-tauri/windows/hooks.nsh");
        let pre = hook.split("!macro NSIS_HOOK_PREINSTALL").nth(1).expect("pre-install macro").split("!macroend").next().unwrap();
        let calls: Vec<&str> = pre.lines().filter(|l| l.contains("ExecWait") && l.contains("uninstall.exe")).collect();
        assert_eq!(calls.len(), 1, "exactly one uninstaller call in the pre-install step");
        assert!(calls[0].contains("/S /UPDATE"), "the old uninstaller must be run with /S /UPDATE: {}", calls[0]);
    }

    #[test]
    fn the_sensor_library_is_pinned_and_downloaded_into_the_locked_folder() {
        let n = SCRIPT.matches("@('").count();
        assert!(n >= 14);
        let pinned = SCRIPT.split("$script:LhmPackages = @(").nth(1).unwrap().split("\n)\n").next().unwrap();
        for line in pinned.lines().filter(|l| l.contains("@('")) {
            let hash = line.rsplit('\'').nth(1).unwrap();
            assert!(hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)), "{line}");
        }
        assert!(SCRIPT.contains("does not match its pinned checksum"));
        let install = SCRIPT.split("function Install-PCOptiFanService").nth(1).unwrap().split("function Stop-PCOptiFanService").next().unwrap();
        assert!(install.contains("Install-PCOptiHardwareLib -Dest"), "downloaded straight into the locked folder");
        assert!(!install.contains("Copy-Item -Path (Join-Path $lib"), "nothing is copied from the user's folder");
    }
}
