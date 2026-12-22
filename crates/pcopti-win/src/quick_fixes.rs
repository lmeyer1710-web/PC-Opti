//! Runs one action from `pcopti_core::quick_fixes::FIXES`. Each script is fixed text here; the id
//! from the screen only selects one. Nothing from the screen is put into a command.

use pcopti_core::quick_fixes;

fn script(id: &str) -> Option<&'static str> {
    Some(match id {
        // Only this sign-in session's Explorer is stopped, never another signed-in user's. Windows restarts the shell
        // by itself after it is stopped; start it only if it did not.
        "restart-explorer" => "$sid = (Get-Process -Id $PID).SessionId; $mine = { Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $sid } }; & $mine | Stop-Process -Force; Start-Sleep -Seconds 3; if (-not (& $mine)) { Start-Process explorer.exe }; 'done'",
        "flush-dns" => "Clear-DnsClientCache; 'done'",
        "disk-cleanup" => "Start-Process cleanmgr.exe; 'done'",
        "open-storage" => "Start-Process 'ms-settings:storagesense'; 'done'",
        _ => return None,
    })
}

/// Runs the action and returns a plain sentence for the screen. The caller has already shown the confirmation.
pub fn run(id: &str) -> Result<String, String> {
    let fix = quick_fixes::find(id).ok_or("That is not an action Lathe knows.")?;
    let s = script(fix.id).ok_or("That action has nothing to run.")?;
    crate::powershell::run(s).map_err(|e| {
        if fix.needs_admin {
            format!("{} did not work: {e} It needs Lathe to run as administrator.", fix.title)
        } else {
            format!("{} did not work: {e}", fix.title)
        }
    })?;
    Ok(format!("{}: done.", fix.title))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_listed_fix_has_a_script_and_nothing_else_does() {
        for f in quick_fixes::FIXES {
            assert!(script(f.id).is_some(), "{}", f.id);
        }
        assert!(script("calc").is_none());
    }

    #[test]
    fn explorer_is_restarted_only_in_this_sign_in_session() {
        let s = script("restart-explorer").unwrap();
        assert!(s.contains("SessionId -eq $sid"), "limited to this session");
        assert!(!s.contains("Stop-Process -Force; Start-Sleep") || s.contains("& $mine | Stop-Process"), "never an unfiltered stop");
    }

    #[test]
    fn scripts_change_no_setting_and_delete_nothing() {
        for f in quick_fixes::FIXES {
            let s = script(f.id).unwrap().to_lowercase();
            for w in ["remove-item", "del ", "set-itemproperty", "reg ", "new-itemproperty", "format", "invoke-webrequest", "http"] {
                assert!(!s.contains(w), "{}: {w}", f.id);
            }
        }
    }
}
