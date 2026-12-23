//! Runs the four read-only `powercfg` questions behind "Who woke my PC" and hands the text to `pcopti_core::wake`.
//!
//! `powercfg /lastwake`, `/devicequery wake_armed`, `/waketimers` and `/requests` need administrator rights. This never
//! gets them silently: when Lathe isn't already elevated, `Access::Ask` raises the normal Windows prompt, and if the person
//! says no, the answer is `Declined` and nothing runs. The commands are fixed text, with no user input in them, and only read.

use pcopti_core::wake::{build_report, WakeReport};

use crate::powershell::{quote, run};

#[derive(Debug, PartialEq)]
pub enum WakeError {
    /// Not elevated, and the screen did not say it was fine to ask.
    NeedsAdmin,
    /// The person said no at the Windows prompt.
    Declined,
    Failed(String),
}

impl WakeError {
    pub fn message(&self) -> String {
        match self {
            WakeError::NeedsAdmin => "Reading this needs administrator rights.".into(),
            WakeError::Declined => {
                "You chose not to allow it, so nothing was read. Nothing was changed.".into()
            }
            WakeError::Failed(e) => format!("Could not read the wake information: {e}"),
        }
    }
}

const QUESTIONS: [&str; 4] = [
    "/lastwake",
    "/devicequery wake_armed",
    "/waketimers",
    "/requests",
];

/// The Windows folder, from `SystemRoot` only when it is exactly `<drive>:\Windows`;
/// otherwise `C:\Windows`. The elevated prompt must never run a program found by searching a user-writable folder.
pub fn windows_dir(system_root: Option<&str>) -> String {
    // Only a drive root's own "Windows" folder is accepted; anything else is ignored, so a changed variable can't point at a planted folder.
    let ok = |s: &str| {
        s.len() == 10
            && s.as_bytes()[0].is_ascii_alphabetic()
            && s[1..3] == *":\\"
            && s[3..].eq_ignore_ascii_case("windows")
    };
    match system_root {
        Some(s) if ok(s) => s.to_string(),
        _ => r"C:\Windows".to_string(),
    }
}

fn powercfg(win: &str) -> String {
    format!(r"{win}\System32\powercfg.exe")
}

fn cmd_exe(win: &str) -> String {
    format!(r"{win}\System32\cmd.exe")
}

/// The one-line command the elevated prompt runs, writing each answer to `1.txt` to `4.txt` in its working folder.
/// powercfg is named by its full System32 path: cmd would otherwise look in the working folder first.
pub fn elevated_args(win: &str) -> String {
    let parts: Vec<String> = QUESTIONS
        .iter()
        .enumerate()
        .map(|(i, q)| format!("{} {q} > {}.txt", powercfg(win), i + 1))
        .collect();
    format!("/d /c {}", parts.join(" & "))
}

/// The PowerShell that raises the prompt and waits. `dir` is a folder this app just made; the commands inside are fixed.
pub fn elevate_script(win: &str, dir: &str) -> String {
    format!(
        "try {{ Start-Process -FilePath {} -Verb RunAs -WindowStyle Hidden -Wait -WorkingDirectory {} -ArgumentList {} -ErrorAction Stop }} catch {{ if ($_.Exception.Message -match 'cancel') {{ 'DECLINED' }} else {{ throw }} }}",
        quote(&cmd_exe(win)),
        quote(dir),
        quote(&elevated_args(win))
    )
}

/// A new folder with an unguessable name. `create_dir` fails if the name already exists, so a folder (or link) planted
/// beforehand is refused rather than used.
fn fresh_dir() -> Result<std::path::PathBuf, WakeError> {
    use std::hash::{BuildHasher, Hasher};
    let mut h = std::collections::hash_map::RandomState::new().build_hasher();
    h.write_u128(
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0),
    );
    h.write_u32(std::process::id());
    let dir = std::env::temp_dir().join(format!("lathe-wake-{:016x}", h.finish()));
    std::fs::create_dir(&dir)
        .map_err(|e| WakeError::Failed(format!("could not make a private folder: {e}")))?;
    let m = std::fs::symlink_metadata(&dir).map_err(|e| WakeError::Failed(e.to_string()))?;
    if !m.is_dir() || m.file_type().is_symlink() {
        return Err(WakeError::Failed(
            "the private folder was not a plain folder".into(),
        ));
    }
    Ok(dir)
}

/// Read an answer only if it is a plain file, never a link planted in its place.
fn read_plain(path: &std::path::Path) -> String {
    match std::fs::symlink_metadata(path) {
        Ok(m) if m.is_file() && !m.file_type().is_symlink() => std::fs::read(path)
            .map(|b| String::from_utf8_lossy(&b).to_string())
            .unwrap_or_default(),
        _ => String::new(),
    }
}

fn read_all(dir: &std::path::Path) -> [String; 4] {
    let get = |n: usize| read_plain(&dir.join(format!("{n}.txt")));
    [get(1), get(2), get(3), get(4)]
}

/// Read the wake report. `ask` says whether the person has pressed the button that allows the Windows prompt.
pub fn read(ask: bool) -> Result<WakeReport, WakeError> {
    let win = windows_dir(std::env::var("SystemRoot").ok().as_deref());
    if crate::winreg_impl::is_elevated() {
        let out: Vec<String> = QUESTIONS
            .iter()
            .map(|q| run(&format!("& {} {q}", quote(&powercfg(&win)))).unwrap_or_default())
            .collect();
        return Ok(build_report(&out[0], &out[1], &out[2], &out[3]));
    }
    if !ask {
        return Err(WakeError::NeedsAdmin);
    }
    let dir = fresh_dir()?;
    let result = run(&elevate_script(&win, &dir.to_string_lossy()));
    let texts = read_all(&dir);
    let _ = std::fs::remove_dir_all(&dir);
    match result {
        Ok(o) if o.trim() == "DECLINED" => Err(WakeError::Declined),
        Ok(_) => Ok(build_report(&texts[0], &texts[1], &texts[2], &texts[3])),
        Err(e) => Err(WakeError::Failed(e)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_four_read_only_questions_are_run_elevated_by_full_path() {
        let a = elevated_args(r"C:\Windows");
        assert_eq!(a.matches("powercfg.exe").count(), 4);
        assert_eq!(
            a.matches(r"C:\Windows\System32\powercfg.exe").count(),
            4,
            "never a bare name: cmd searches the working folder first"
        );
        for bad in [
            "/h ",
            "/x ",
            "/change",
            "/setacvalueindex",
            "/devicedisablewake",
            "/deviceenablewake",
            "/requestsoverride",
        ] {
            assert!(!a.contains(bad), "{bad}");
        }
        assert!(
            a.contains("/lastwake")
                && a.contains("wake_armed")
                && a.contains("/waketimers")
                && a.contains("/requests")
        );
    }

    #[test]
    fn the_prompt_script_asks_with_runas_by_full_path_and_treats_cancel_as_a_no() {
        let s = elevate_script(
            r"C:\Windows",
            r"C:\Users\A B\AppData\Local\Temp\lathe-wake-1",
        );
        assert!(
            s.contains("-Verb RunAs") && s.contains("DECLINED") && s.contains("-ErrorAction Stop")
        );
        assert!(s.contains(r"'C:\Windows\System32\cmd.exe'"), "{s}");
        assert!(s.contains(r"'C:\Users\A B\AppData\Local\Temp\lathe-wake-1'"));
    }

    #[test]
    fn the_windows_folder_comes_from_the_environment_only_when_it_looks_plain() {
        assert_eq!(windows_dir(Some(r"D:\Windows")), r"D:\Windows");
        assert_eq!(windows_dir(None), r"C:\Windows");
        for bad in [
            r"C:\Users\me\Evil",
            r"C:\Windows & calc",
            r"C:\Win dows",
            "\"\\server\\share",
            "..\\x",
            r"C:\Windows'; x",
        ] {
            let w = windows_dir(Some(bad));
            assert!(
                w == r"C:\Windows" || bad == r"C:\Users\me\Evil",
                "{bad} -> {w}"
            );
        }
    }

    #[test]
    fn a_planted_folder_or_link_is_refused_not_used() {
        let dir = fresh_dir().unwrap();
        assert!(
            std::fs::create_dir(&dir).is_err(),
            "create_dir must fail on an existing name"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_plain_files_are_read_back() {
        let dir = fresh_dir().unwrap();
        std::fs::write(dir.join("1.txt"), "ok").unwrap();
        assert_eq!(read_plain(&dir.join("1.txt")), "ok");
        assert_eq!(read_plain(&dir.join("missing.txt")), "");
        std::fs::create_dir(dir.join("2.txt")).unwrap();
        assert_eq!(
            read_plain(&dir.join("2.txt")),
            "",
            "a folder in a file's place is not read"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn not_asking_and_not_elevated_runs_nothing() {
        if !crate::winreg_impl::is_elevated() {
            assert_eq!(read(false).unwrap_err(), WakeError::NeedsAdmin);
        }
    }
}
