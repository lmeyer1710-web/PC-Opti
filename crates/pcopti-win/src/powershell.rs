/// Runs a Windows PowerShell 5.1 script with no window and returns its stdout.
#[cfg(windows)]
pub fn run(script: &str) -> Result<String, String> {
    use std::os::windows::process::CommandExt;
    use std::process::Command;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    // PowerShell prints errors as text in the host's code page; force UTF-8 so JSON survives.
    let script = format!("[Console]::OutputEncoding=[Text.Encoding]::UTF8; $ProgressPreference='SilentlyContinue'; {script}");
    let out = Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", &script])
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .map_err(|e| format!("Could not start PowerShell: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() { String::from_utf8_lossy(&out.stdout).trim().to_string() } else { err })
    }
}

#[cfg(not(windows))]
pub fn run(_script: &str) -> Result<String, String> {
    Err(crate::NOT_WINDOWS.into())
}

/// Single-quotes a value for PowerShell ('' escapes a quote). Used for any text the user can type.
pub fn quote(s: &str) -> String {
    format!("'{}'", s.replace('\'', "''"))
}
