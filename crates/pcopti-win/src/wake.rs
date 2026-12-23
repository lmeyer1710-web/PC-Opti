//! Reads who woke the PC last, with two fixed `powercfg` commands: `/lastwake` and `/waketimers`. Read-only, no arguments from
//! anyone else, nothing is stored. Windows may refuse unless Lathe was started as administrator; Lathe does not ask for more
//! rights by itself, and says so.

use pcopti_core::wake::{build_view, WakeView};

#[cfg(windows)]
fn powercfg(arg: &str) -> Result<String, String> {
    use std::os::windows::process::CommandExt;
    let out = std::process::Command::new("powercfg.exe")
        .arg(arg)
        .creation_flags(0x0800_0000)
        .output()
        .map_err(|e| format!("Could not run powercfg: {e}"))?;
    // powercfg prints its refusal on either stream, so both are kept for the check.
    let mut text = String::from_utf8_lossy(&out.stdout).into_owned();
    let err = String::from_utf8_lossy(&out.stderr);
    if !out.status.success() {
        let both = format!("{text}{err}");
        return Err(if both.trim().is_empty() { "powercfg did not answer.".into() } else { both });
    }
    text.push_str(&err);
    Ok(text)
}

#[cfg(not(windows))]
fn powercfg(_arg: &str) -> Result<String, String> {
    Err(crate::NOT_WINDOWS.into())
}

/// The card's contents. `clean` removes names and paths that belong to this person before anything is shown.
pub fn read(clean: &dyn Fn(&str) -> String) -> WakeView {
    let (last, timers) = (powercfg("/lastwake"), powercfg("/waketimers"));
    build_view(last.as_deref().map_err(|e| e.as_str()), timers.as_deref().map_err(|e| e.as_str()), clean)
}
