//! Fan control: sensors, the fan test and automatic fan curves.
//! The work is done by a bundled PowerShell script (assets/fans.ps1) that reads sensors through
//! LibreHardwareMonitor. This module writes it to disk, runs it and turns its answers into JSON.

use crate::powershell::{fans_dir, run_fans, spawn_fans};
use serde_json::Value;
use std::path::PathBuf;

const SCRIPT: &str = include_str!("../assets/fans.ps1");

/// Writes the script next to its data (overwriting any older copy) and returns its path.
pub fn write_script() -> Result<PathBuf, String> {
    let dir = fans_dir();
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not create {}: {e}", dir.display()))?;
    let path = dir.join("fans.ps1");
    // PowerShell 5.1 reads a script as ANSI unless it starts with a UTF-8 byte order mark.
    let mut bytes = vec![0xEF, 0xBB, 0xBF];
    bytes.extend_from_slice(SCRIPT.as_bytes());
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
    spawn_fans(&["-Action", "Test", "-DataDir", &data_arg(), "-Load", load, "-CpuTarget", &cpu_target.to_string(), "-GpuTarget", &gpu_target.to_string()])
}

pub fn stop_test() -> Result<(), String> {
    run_fans(&["-Action", "Stop", "-DataDir", &data_arg()]).map(|_| ())
}

/// Starts automatic fan control now and at every boot.
pub fn apply() -> Result<(), String> {
    run_fans(&["-Action", "Apply", "-DataDir", &data_arg()]).map(|_| ())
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
}
