/// Runs a Windows PowerShell 5.1 script with no window and returns its stdout.
/// Gives up after 90 seconds so a stuck query shows an error instead of spinning forever.
#[cfg(windows)]
pub fn run(script: &str) -> Result<String, String> {
    use std::io::Read;
    use std::os::windows::process::CommandExt;
    use std::process::{Command, Stdio};
    use std::time::{Duration, Instant};
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    // PowerShell prints errors as text in the host's code page; force UTF-8 so JSON survives.
    let script = format!("[Console]::OutputEncoding=[Text.Encoding]::UTF8; $ProgressPreference='SilentlyContinue'; {script}");
    let mut child = Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", &script])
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
    let status = loop {
        match child.try_wait().map_err(|e| e.to_string())? {
            Some(st) => break st,
            None if start.elapsed() > Duration::from_secs(90) => {
                let _ = child.kill();
                return Err("Windows took more than 90 seconds to answer a system query. Try again; if it keeps happening, restart the PC.".into());
            }
            None => std::thread::sleep(Duration::from_millis(50)),
        }
    };
    let out = String::from_utf8_lossy(&out_t.join().unwrap_or_default()).trim().to_string();
    let err = String::from_utf8_lossy(&err_t.join().unwrap_or_default()).trim().to_string();
    if status.success() { Ok(out) } else { Err(if err.is_empty() { out } else { err }) }
}

#[cfg(not(windows))]
pub fn run(_script: &str) -> Result<String, String> {
    Err(crate::NOT_WINDOWS.into())
}

/// Single-quotes a value for PowerShell ('' escapes a quote). Used for any text the user can type.
/// PowerShell also treats the curly single quotes U+2018 to U+201B as quote marks, so those are
/// doubled too; a folder named with one cannot end the string early.
pub fn quote(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('\'');
    for c in s.chars() {
        out.push(c);
        if matches!(c, '\'' | '\u{2018}' | '\u{2019}' | '\u{201A}' | '\u{201B}') {
            out.push(c);
        }
    }
    out.push('\'');
    out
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

#[cfg(test)]
mod tests {
    use super::quote;

    #[test]
    fn quote_doubles_every_kind_of_single_quote() {
        assert_eq!(quote("it's"), "'it''s'");
        assert_eq!(quote("X\u{2019}; calc; \u{2018}"), "'X\u{2019}\u{2019}; calc; \u{2018}\u{2018}'");
        assert_eq!(quote("\u{201A}\u{201B}"), "'\u{201A}\u{201A}\u{201B}\u{201B}'");
    }
}
