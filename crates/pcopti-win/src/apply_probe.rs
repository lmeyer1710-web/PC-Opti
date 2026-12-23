//! What the PC is doing right now, for the automatic-fix checks (`pcopti_core::scan::apply`).
//! Every probe that cannot answer gives `None`, and the planner treats that as "not a good moment".

use pcopti_core::scan::apply::Environment;
use std::collections::HashSet;

/// Processes that mean Windows is installing or servicing something right now.
const INSTALLERS: [&str; 2] = ["tiworker.exe", "msiexec.exe"];

/// Whether any of `names` (lower case) is in the running list.
fn any_running(running: &HashSet<String>, names: impl IntoIterator<Item = impl AsRef<str>>) -> bool {
    names.into_iter().any(|n| running.contains(&n.as_ref().to_lowercase()))
}

/// Reads the registry-based conditions and adds the two process-based ones. `watcher_game_running` is the game
/// watcher's own view (it knows games the person added by hand); a game running there blocks too.
pub fn environment(watcher_game_running: bool) -> Environment {
    let mut env = Environment::from_registry(&crate::winreg_impl::WinRegistry);
    let running = crate::procs::running_exes();
    env.updates_installing = running.as_ref().ok().map(|r| any_running(r, INSTALLERS));
    env.game_running = match (&running, crate::games::scan()) {
        _ if watcher_game_running => Some(true),
        (Ok(r), Ok(games)) => Some(any_running(r, games.iter().filter(|g| !g.exe.is_empty()).map(|g| g.exe.clone()))),
        // Could not list programs or games: not known, so not a good moment.
        _ => None,
    };
    env
}

/// Whether Windows is waiting for a restart, and why. Three registry reads; nothing is changed.
pub fn pending_restart() -> pcopti_core::scan::apply::PendingRestart {
    pcopti_core::scan::apply::pending_restart(&crate::winreg_impl::WinRegistry)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn set(names: &[&str]) -> HashSet<String> {
        names.iter().map(|s| s.to_string()).collect()
    }

    #[test]
    fn names_are_compared_ignoring_case() {
        assert!(any_running(&set(&["tiworker.exe", "explorer.exe"]), INSTALLERS));
        assert!(any_running(&set(&["cyberpunk2077.exe"]), ["Cyberpunk2077.exe"]));
        assert!(!any_running(&set(&["explorer.exe"]), INSTALLERS));
        assert!(!any_running(&set(&[]), Vec::<String>::new()));
    }

    #[test]
    fn a_game_the_watcher_sees_blocks_whatever_else_can_be_read() {
        assert_eq!(environment(true).game_running, Some(true));
    }

    #[cfg(not(windows))]
    #[test]
    fn what_cannot_be_read_stays_unknown() {
        // Off Windows every probe fails; unknown must not turn into "no game, no update".
        assert_eq!(environment(false).game_running, None);
        assert_eq!(environment(false).updates_installing, None);
    }
}
