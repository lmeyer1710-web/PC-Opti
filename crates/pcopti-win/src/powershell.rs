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

/// Where the bundled fan script and its data live. ProgramData, because the startup task runs as SYSTEM.
pub fn fans_dir() -> std::path::PathBuf {
    std::path::PathBuf::from(std::env::var_os("ProgramData").unwrap_or_else(|| "C:\\ProgramData".into())).join("PC-Opti").join("fans")
}

/// Windows PowerShell arguments for running a script file.
#[cfg(windows)]
fn file_command(script: &std::path::Path, args: &[&str]) -> std::process::Command {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let mut c = std::process::Command::new("powershell.exe");
    c.args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"]).arg(script).args(args).creation_flags(CREATE_NO_WINDOW);
    c
}

/// Runs the bundled fan script to completion and returns its output.
#[cfg(windows)]
pub fn run_fans(args: &[&str]) -> Result<String, String> {
    let script = crate::fans::write_script()?;
    let out = file_command(&script, args).output().map_err(|e| format!("Could not start PowerShell: {e}"))?;
    if out.status.success() {
        Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        Err(if err.is_empty() { String::from_utf8_lossy(&out.stdout).trim().to_string() } else { err })
    }
}

/// Starts the fan script and returns at once; it keeps running after this call.
#[cfg(windows)]
pub fn spawn_fans(args: &[&str]) -> Result<(), String> {
    let script = crate::fans::write_script()?;
    file_command(&script, args).spawn().map(|_| ()).map_err(|e| format!("Could not start PowerShell: {e}"))
}

#[cfg(not(windows))]
pub fn run_fans(_args: &[&str]) -> Result<String, String> {
    Err(crate::NOT_WINDOWS.into())
}

#[cfg(not(windows))]
pub fn spawn_fans(_args: &[&str]) -> Result<(), String> {
    Err(crate::NOT_WINDOWS.into())
}
