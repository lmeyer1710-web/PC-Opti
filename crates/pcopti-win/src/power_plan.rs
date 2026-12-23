//! Reads the power plans with `powercfg` (read-only; never switches a plan).

use pcopti_core::power_plan::{build, PowerPlanView};

const SUB_PROCESSOR: &str = "54533251-82be-4824-96c1-47b60b740d00";
const PROC_MIN: &str = "893dee8e-2bef-41e0-89c6-b55d0929964c";
const PROC_MAX: &str = "bc5038f7-23e0-4960-96da-33abaf5935ec";

#[cfg(windows)]
fn powercfg(args: &[&str]) -> Result<String, String> {
    use std::os::windows::process::CommandExt;
    let out = std::process::Command::new("powercfg.exe")
        .args(args)
        .creation_flags(0x0800_0000)
        .output()
        .map_err(|e| format!("Could not run powercfg: {e}"))?;
    if !out.status.success() {
        return Err("powercfg did not answer.".into());
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

#[cfg(not(windows))]
fn powercfg(_args: &[&str]) -> Result<String, String> {
    Err(crate::NOT_WINDOWS.into())
}

pub fn read() -> Result<PowerPlanView, String> {
    let list = powercfg(&["/list"])?;
    let active = powercfg(&["/getactivescheme"]).ok().and_then(|o| pcopti_core::power_plan::parse_active_guid(&o));
    // A setting that cannot be read is left out; the plan list still shows.
    let query = |setting: &str| active.as_deref().and_then(|g| powercfg(&["/query", g, SUB_PROCESSOR, setting]).ok());
    let (min, max) = (query(PROC_MIN), query(PROC_MAX));
    Ok(build(&list, active.as_deref(), min.as_deref(), max.as_deref()))
}
