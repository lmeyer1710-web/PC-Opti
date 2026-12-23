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

const COMMANDS: [&str; 4] = [
    "powercfg /lastwake",
    "powercfg /devicequery wake_armed",
    "powercfg /waketimers",
    "powercfg /requests",
];

/// The one-line command the elevated prompt runs, writing each answer to `1.txt` to `4.txt` in its working folder.
pub fn elevated_args() -> String {
    let parts: Vec<String> = COMMANDS
        .iter()
        .enumerate()
        .map(|(i, c)| format!("{c} > {}.txt", i + 1))
        .collect();
    format!("/d /c {}", parts.join(" & "))
}

/// The PowerShell that raises the prompt and waits. `dir` is a folder this app made; the commands inside are fixed.
pub fn elevate_script(dir: &str) -> String {
    format!(
        "try {{ Start-Process -FilePath cmd.exe -Verb RunAs -WindowStyle Hidden -Wait -WorkingDirectory {} -ArgumentList {} -ErrorAction Stop }} catch {{ if ($_.Exception.Message -match 'cancel') {{ 'DECLINED' }} else {{ throw }} }}",
        quote(dir),
        quote(&elevated_args())
    )
}

fn read_all(dir: &std::path::Path) -> [String; 4] {
    let get = |n: usize| {
        std::fs::read(dir.join(format!("{n}.txt")))
            .map(|b| String::from_utf8_lossy(&b).to_string())
            .unwrap_or_default()
    };
    [get(1), get(2), get(3), get(4)]
}

/// Read the wake report. `ask` says whether the person has pressed the button that allows the Windows prompt.
pub fn read(ask: bool) -> Result<WakeReport, WakeError> {
    if crate::winreg_impl::is_elevated() {
        let out: Vec<String> = COMMANDS
            .iter()
            .map(|c| run(c).unwrap_or_default())
            .collect();
        return Ok(build_report(&out[0], &out[1], &out[2], &out[3]));
    }
    if !ask {
        return Err(WakeError::NeedsAdmin);
    }
    let dir = std::env::temp_dir().join(format!("lathe-wake-{}", std::process::id()));
    std::fs::create_dir_all(&dir).map_err(|e| WakeError::Failed(e.to_string()))?;
    let result = run(&elevate_script(&dir.to_string_lossy()));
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
    fn only_the_four_read_only_questions_are_run_elevated() {
        let a = elevated_args();
        assert_eq!(a.matches("powercfg").count(), 4);
        for bad in [
            "/h",
            "/x",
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
    fn the_prompt_script_asks_with_runas_and_treats_cancel_as_a_no() {
        let s = elevate_script(r"C:\Users\A B\AppData\Local\Temp\lathe-wake-1");
        assert!(
            s.contains("-Verb RunAs") && s.contains("DECLINED") && s.contains("-ErrorAction Stop")
        );
        assert!(s.contains("'C:\\Users\\A B\\AppData\\Local\\Temp\\lathe-wake-1'"));
    }

    #[test]
    fn not_asking_and_not_elevated_runs_nothing() {
        // Off Windows `is_elevated` is false, so this exercises the "never silently" path.
        if !crate::winreg_impl::is_elevated() {
            assert_eq!(read(false).unwrap_err(), WakeError::NeedsAdmin);
        }
    }
}
