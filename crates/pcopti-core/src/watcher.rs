//! The game watcher's brain: which profile tweaks to apply when a game starts and which to
//! undo when it quits. Everything here is pure (no processes, no clock, no registry of its
//! own), so the whole decision logic is unit tested. The app feeds it the running programs
//! every few seconds and carries out the actions it returns.
//!
//! Two parts:
//! - [`Machine`]: running programs in, [`Action`]s out. It debounces exits (a launcher or a
//!   game restarting itself does not flip the tweaks off and on) and keeps tweaks that two
//!   games both want until the last of them quits.
//! - [`Owned`] with [`apply_session`] / [`release_session`]: remembers exactly which journal
//!   entries the watcher wrote, so quitting a game undoes those and nothing the user set.

use crate::journal::{self, Journal};
use crate::registry::Registry;
use crate::tweaks::{find, status, TweakStatus};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};

/// Registry tweaks a profile may switch on while a game runs. HAGS is left out because it
/// only takes effect after a restart, so toggling it per game would do nothing.
pub const SESSION_TWEAKS: &[&str] = &["dvr", "mmcss", "power-throttling", "net-throttle", "timer-res", "visual-perf", "transparency"];

pub fn is_session_tweak(id: &str) -> bool {
    SESSION_TWEAKS.contains(&id)
}

/// Checks the profile list the screen sends before it is saved: a bounded list, plain exe file names (no folder
/// part, so nothing can name a path), and only tweaks a profile may use. The first problem is returned.
pub fn validate_profiles(games: &[WatchedGame]) -> Result<(), String> {
    if games.len() > 500 {
        return Err("Too many game profiles.".into());
    }
    let mut seen = HashSet::new();
    for g in games {
        if g.id.is_empty() || g.id.len() > 128 || g.id.chars().any(|c| c.is_control()) || !seen.insert(g.id.as_str()) {
            return Err("A game profile has a missing, repeated or unusable id.".into());
        }
        if g.name.len() > 200 || g.name.chars().any(|c| c.is_control()) {
            return Err(format!("The name of profile {} is not usable.", g.id));
        }
        // Same rule as a launch target: relative to the game's folder, no traversal, no drive or stream.
        if !g.exe.is_empty() && !crate::games::is_safe_exe_rel(&g.exe) {
            return Err(format!("The program of profile {} must be a plain .exe path inside the game's folder.", g.id));
        }
        if g.tweaks.len() > SESSION_TWEAKS.len() || g.tweaks.iter().any(|t| !is_session_tweak(t)) {
            return Err(format!("Profile {} lists a setting a game profile cannot use.", g.id));
        }
    }
    Ok(())
}

/// A game with an active profile, as the watcher needs it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WatchedGame {
    pub id: String,
    pub name: String,
    /// File name of the game's .exe, e.g. "Cyberpunk2077.exe". Compared ignoring case.
    pub exe: String,
    /// Registry tweak ids to apply while the game runs.
    pub tweaks: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    /// A game started: switch these tweaks on (ones already on are skipped by the caller).
    Apply { id: String, name: String, tweaks: Vec<String> },
    /// A game ended or its profile was turned off: undo `release`, which excludes tweaks
    /// another running game still wants.
    Revert { id: String, name: String, release: Vec<String> },
}

struct Live {
    name: String,
    tweaks: Vec<String>,
    /// When the game was first missing from the process list, while waiting out the debounce.
    gone_since: Option<u64>,
}

pub struct Machine {
    debounce_ms: u64,
    live: HashMap<String, Live>,
}

impl Machine {
    pub fn new(debounce_ms: u64) -> Machine {
        Machine { debounce_ms, live: HashMap::new() }
    }

    /// Ids of games the watcher currently treats as running (including ones in the
    /// exit debounce), sorted.
    pub fn running_ids(&self) -> Vec<String> {
        let mut v: Vec<String> = self.live.keys().cloned().collect();
        v.sort();
        v
    }

    /// Tweaks that games the watcher treats as running still want.
    pub fn wanted_tweaks(&self) -> HashSet<String> {
        self.live.values().flat_map(|l| l.tweaks.iter().cloned()).collect()
    }

    /// One poll. `running` holds lower-case exe file names; `now_ms` is any steadily
    /// increasing clock. With `enabled` false every live game is wound down at once.
    pub fn tick(&mut self, now_ms: u64, enabled: bool, games: &[WatchedGame], running: &HashSet<String>) -> Vec<Action> {
        let wanted: HashMap<&str, &WatchedGame> =
            if enabled { games.iter().filter(|g| !g.exe.trim().is_empty()).map(|g| (g.id.as_str(), g)).collect() } else { HashMap::new() };

        // Who ends this tick, and who starts.
        let mut ending: Vec<String> = Vec::new();
        for (id, live) in self.live.iter_mut() {
            match wanted.get(id.as_str()) {
                // Profile turned off, game forgotten, watcher disabled, or tweaks edited.
                None => ending.push(id.clone()),
                Some(g) if g.tweaks != live.tweaks => ending.push(id.clone()),
                Some(g) => {
                    if running.contains(&g.exe.trim().to_lowercase()) {
                        live.gone_since = None;
                    } else {
                        let since = *live.gone_since.get_or_insert(now_ms);
                        if now_ms.saturating_sub(since) >= self.debounce_ms {
                            ending.push(id.clone());
                        }
                    }
                }
            }
        }
        ending.sort();
        let ended: Vec<(String, Live)> = ending.into_iter().filter_map(|id| self.live.remove(&id).map(|l| (id, l))).collect();

        let mut starting: Vec<&WatchedGame> = wanted
            .values()
            .copied()
            .filter(|g| !self.live.contains_key(&g.id) && running.contains(&g.exe.trim().to_lowercase()))
            // A game whose tweaks were just edited waits one tick, so the old set is undone first.
            .filter(|g| !ended.iter().any(|(id, _)| *id == g.id))
            .collect();
        starting.sort_by(|a, b| a.id.cmp(&b.id));
        for g in &starting {
            self.live.insert(g.id.clone(), Live { name: g.name.clone(), tweaks: g.tweaks.clone(), gone_since: None });
        }

        let still_wanted: HashSet<&str> = self.live.values().flat_map(|l| l.tweaks.iter().map(|t| t.as_str())).collect();
        let mut actions = Vec::new();
        for (id, live) in ended {
            let release: Vec<String> = live.tweaks.iter().filter(|t| !still_wanted.contains(t.as_str())).cloned().collect();
            actions.push(Action::Revert { id, name: live.name, release });
        }
        for g in starting {
            if !g.tweaks.is_empty() {
                actions.push(Action::Apply { id: g.id.clone(), name: g.name.clone(), tweaks: g.tweaks.clone() });
            }
        }
        actions
    }
}

/// Journal entries the watcher wrote, per tweak. Saved to disk by the app so a crash or
/// a closed app can still be cleaned up on the next start.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Owned {
    /// Tweak id to journal entry ids, newest first.
    pub entries: BTreeMap<String, Vec<String>>,
}

impl Owned {
    pub fn load(path: &std::path::Path) -> Owned {
        Owned::try_load(path).unwrap_or_default()
    }
    /// A missing file is an empty list; an unreadable or corrupt one is an error, so the
    /// caller never saves over ids it failed to read.
    pub fn try_load(path: &std::path::Path) -> Result<Owned, String> {
        crate::schema::try_load(path, "watcher's list")
    }
    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        crate::data_backup::guard(path)?;
        crate::schema::save(path, self, "watcher's list", true)
    }
    pub fn is_empty(&self) -> bool {
        self.entries.values().all(|v| v.is_empty())
    }
    pub fn tweak_ids(&self) -> Vec<String> {
        self.entries.iter().filter(|(_, v)| !v.is_empty()).map(|(k, _)| k.clone()).collect()
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct ApplyReport {
    /// Tweaks the watcher switched on (and now owns).
    pub applied: Vec<String>,
    /// Tweaks that were already on, so they are left alone and never reverted by the watcher.
    pub already_on: Vec<String>,
    /// Tweaks that could not be applied, with the reason.
    pub failed: Vec<(String, String)>,
}

/// Switches the tweaks on, recording which journal entries it wrote. A failure on one tweak
/// does not stop the others; whatever was written before a failure is still owned.
pub fn apply_session(reg: &mut dyn Registry, journal: &mut Journal, owned: &mut Owned, tweaks: &[String], now: &str) -> ApplyReport {
    apply_session_saving(reg, journal, owned, tweaks, now, &mut |_, _| Ok(()))
}

/// Like [`apply_session`], and calls `save` with the journal and the owned list before each registry
/// write. The journal is saved with the new entry already in it and the owned list already naming it,
/// so a crash during a game never leaves a change that neither the log nor the watcher knows about.
pub fn apply_session_saving(
    reg: &mut dyn Registry,
    journal: &mut Journal,
    owned: &mut Owned,
    tweaks: &[String],
    now: &str,
    save: &mut dyn FnMut(&Journal, &Owned) -> Result<(), String>,
) -> ApplyReport {
    let mut report = ApplyReport::default();
    for id in tweaks {
        if !is_session_tweak(id) {
            report.failed.push((id.clone(), "not a per-game tweak".to_string()));
            continue;
        }
        let Some(def) = find(id) else {
            report.failed.push((id.clone(), "unknown tweak".to_string()));
            continue;
        };
        match status(reg, &def) {
            Ok(TweakStatus::Applied) => {
                report.already_on.push(id.clone());
                continue;
            }
            Ok(TweakStatus::NotApplied) => {}
            Err(e) => {
                report.failed.push((id.clone(), e));
                continue;
            }
        }
        let before: HashSet<String> = journal.entries.iter().map(|e| e.id.clone()).collect();
        let owned_before = owned.entries.get(id).cloned().unwrap_or_default();
        // Before each write the journal gets the new entry and the owned list names it. The owned list
        // is saved first: an id with no entry behind it is ignored later, but an entry nobody owns
        // would be left switched on.
        let result = journal::apply_saving(reg, journal, std::slice::from_ref(id), now, &mut |j: &Journal| {
            let new: Vec<String> = j.entries.iter().filter(|e| !before.contains(&e.id)).map(|e| e.id.clone()).collect();
            if new.is_empty() {
                if owned_before.is_empty() { owned.entries.remove(id); } else { owned.entries.insert(id.clone(), owned_before.clone()); }
            } else {
                // Newest first, like the journal itself.
                let mut merged = new;
                merged.extend(owned_before.iter().cloned());
                owned.entries.insert(id.clone(), merged);
            }
            save(j, owned)
        });
        match result {
            Ok(_) => report.applied.push(id.clone()),
            Err(e) => report.failed.push((id.clone(), e)),
        }
    }
    report
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct ReleaseReport {
    pub reverted: Vec<String>,
    /// Tweaks that could not be put back; they stay owned so a later try can finish the job.
    pub failed: Vec<(String, String)>,
}

/// Puts back exactly the entries the watcher wrote for these tweaks.
pub fn release_session(reg: &mut dyn Registry, journal: &mut Journal, owned: &mut Owned, tweaks: &[String]) -> ReleaseReport {
    let mut report = ReleaseReport::default();
    for id in tweaks {
        let Some(ids) = owned.entries.get(id).cloned() else { continue };
        let mut left = Vec::new();
        let mut error = None;
        for entry in ids {
            // A change someone already removed from the log (or reverted by hand) needs nothing.
            if !journal.entries.iter().any(|e| e.id == entry) {
                continue;
            }
            if let Err(e) = journal::revert(reg, journal, &entry) {
                error.get_or_insert(e);
                left.push(entry);
            }
        }
        if left.is_empty() {
            owned.entries.remove(id);
            report.reverted.push(id.clone());
        } else {
            owned.entries.insert(id.clone(), left);
            report.failed.push((id.clone(), error.unwrap_or_default()));
        }
    }
    report
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::{Hive, MemoryRegistry, RegValue};

    const NOW: &str = "2026-12-21 20:00:00";
    const DVR_PATH: &str = r"System\GameConfigStore";

    fn game(id: &str, exe: &str, tweaks: &[&str]) -> WatchedGame {
        WatchedGame { id: id.into(), name: id.to_uppercase(), exe: exe.into(), tweaks: tweaks.iter().map(|t| t.to_string()).collect() }
    }
    fn run(exes: &[&str]) -> HashSet<String> {
        exes.iter().map(|e| e.to_lowercase()).collect()
    }
    fn strs(v: &[&str]) -> Vec<String> {
        v.iter().map(|s| s.to_string()).collect()
    }

    // ---- Machine

    #[test]
    fn nothing_happens_while_no_game_runs() {
        let mut m = Machine::new(5000);
        let games = [game("a", "A.exe", &["dvr"])];
        assert!(m.tick(0, true, &games, &run(&["explorer.exe"])).is_empty());
        assert!(m.running_ids().is_empty());
    }

    #[test]
    fn game_start_applies_once() {
        let mut m = Machine::new(5000);
        let games = [game("a", "A.exe", &["dvr", "mmcss"])];
        let acts = m.tick(0, true, &games, &run(&["a.exe"]));
        assert_eq!(acts, vec![Action::Apply { id: "a".into(), name: "A".into(), tweaks: strs(&["dvr", "mmcss"]) }]);
        assert!(m.tick(2500, true, &games, &run(&["a.exe"])).is_empty());
        assert_eq!(m.running_ids(), strs(&["a"]));
    }

    #[test]
    fn exe_match_ignores_case_and_padding() {
        let mut m = Machine::new(5000);
        let games = [game("a", " Cyberpunk2077.EXE ", &["dvr"])];
        assert_eq!(m.tick(0, true, &games, &run(&["cyberpunk2077.exe"])).len(), 1);
    }

    #[test]
    fn exit_waits_out_the_debounce_then_reverts() {
        let mut m = Machine::new(5000);
        let games = [game("a", "a.exe", &["dvr"])];
        m.tick(0, true, &games, &run(&["a.exe"]));
        assert!(m.tick(1000, true, &games, &run(&[])).is_empty());
        assert!(m.tick(5999, true, &games, &run(&[])).is_empty());
        assert_eq!(m.running_ids(), strs(&["a"]));
        let acts = m.tick(6000, true, &games, &run(&[]));
        assert_eq!(acts, vec![Action::Revert { id: "a".into(), name: "A".into(), release: strs(&["dvr"]) }]);
        assert!(m.running_ids().is_empty());
        // Gone for good: nothing further.
        assert!(m.tick(9000, true, &games, &run(&[])).is_empty());
    }

    #[test]
    fn a_blip_shorter_than_the_debounce_changes_nothing() {
        let mut m = Machine::new(5000);
        let games = [game("a", "a.exe", &["dvr"])];
        m.tick(0, true, &games, &run(&["a.exe"]));
        assert!(m.tick(1000, true, &games, &run(&[])).is_empty());
        assert!(m.tick(3000, true, &games, &run(&["a.exe"])).is_empty());
        // The debounce clock restarted: another absence needs the full time again.
        assert!(m.tick(4000, true, &games, &run(&[])).is_empty());
        assert!(m.tick(8999, true, &games, &run(&[])).is_empty());
        assert_eq!(m.tick(9000, true, &games, &run(&[])).len(), 1);
    }

    #[test]
    fn restarting_the_game_after_exit_applies_again() {
        let mut m = Machine::new(0);
        let games = [game("a", "a.exe", &["dvr"])];
        assert_eq!(m.tick(0, true, &games, &run(&["a.exe"])).len(), 1);
        assert_eq!(m.tick(1, true, &games, &run(&[])).len(), 1);
        assert_eq!(m.tick(2, true, &games, &run(&["a.exe"])).len(), 1);
    }

    #[test]
    fn games_without_an_exe_are_ignored() {
        let mut m = Machine::new(0);
        let games = [game("a", "", &["dvr"]), game("b", "  ", &["dvr"])];
        assert!(m.tick(0, true, &games, &run(&["", "a.exe"])).is_empty());
    }

    #[test]
    fn a_profile_with_no_tweaks_counts_as_running_but_applies_nothing() {
        let mut m = Machine::new(0);
        let games = [game("a", "a.exe", &[])];
        assert!(m.tick(0, true, &games, &run(&["a.exe"])).is_empty());
        assert_eq!(m.running_ids(), strs(&["a"]));
        let acts = m.tick(1, true, &games, &run(&[]));
        assert_eq!(acts, vec![Action::Revert { id: "a".into(), name: "A".into(), release: vec![] }]);
    }

    #[test]
    fn two_games_share_tweaks_until_the_last_one_quits() {
        let mut m = Machine::new(0);
        let games = [game("a", "a.exe", &["dvr", "mmcss"]), game("b", "b.exe", &["dvr"])];
        assert_eq!(m.tick(0, true, &games, &run(&["a.exe"])).len(), 1);
        assert_eq!(m.tick(1, true, &games, &run(&["a.exe", "b.exe"])).len(), 1);
        // A quits: dvr is still wanted by B, so only mmcss is released.
        let acts = m.tick(2, true, &games, &run(&["b.exe"]));
        assert_eq!(acts, vec![Action::Revert { id: "a".into(), name: "A".into(), release: strs(&["mmcss"]) }]);
        let acts = m.tick(3, true, &games, &run(&[]));
        assert_eq!(acts, vec![Action::Revert { id: "b".into(), name: "B".into(), release: strs(&["dvr"]) }]);
    }

    #[test]
    fn games_starting_in_the_same_tick_are_applied_in_id_order() {
        let mut m = Machine::new(0);
        let games = [game("b", "b.exe", &["dvr"]), game("a", "a.exe", &["mmcss"])];
        let acts = m.tick(0, true, &games, &run(&["a.exe", "b.exe"]));
        let ids: Vec<&str> = acts.iter().map(|a| if let Action::Apply { id, .. } = a { id.as_str() } else { "?" }).collect();
        assert_eq!(ids, vec!["a", "b"]);
    }

    #[test]
    fn turning_the_watcher_off_reverts_everything_at_once() {
        let mut m = Machine::new(5000);
        let games = [game("a", "a.exe", &["dvr"]), game("b", "b.exe", &["mmcss"])];
        m.tick(0, true, &games, &run(&["a.exe", "b.exe"]));
        let acts = m.tick(1, false, &games, &run(&["a.exe", "b.exe"]));
        assert_eq!(acts.len(), 2);
        assert!(acts.iter().all(|a| matches!(a, Action::Revert { .. })));
        assert!(m.running_ids().is_empty());
        // Still off: the running game is not picked up again.
        assert!(m.tick(2, false, &games, &run(&["a.exe"])).is_empty());
    }

    #[test]
    fn turning_a_profile_off_reverts_without_debounce() {
        let mut m = Machine::new(5000);
        m.tick(0, true, &[game("a", "a.exe", &["dvr"])], &run(&["a.exe"]));
        let acts = m.tick(1, true, &[], &run(&["a.exe"]));
        assert_eq!(acts, vec![Action::Revert { id: "a".into(), name: "A".into(), release: strs(&["dvr"]) }]);
    }

    #[test]
    fn editing_a_running_games_tweaks_reverts_then_reapplies() {
        let mut m = Machine::new(5000);
        m.tick(0, true, &[game("a", "a.exe", &["dvr"])], &run(&["a.exe"]));
        let edited = [game("a", "a.exe", &["mmcss"])];
        let acts = m.tick(1, true, &edited, &run(&["a.exe"]));
        assert_eq!(acts, vec![Action::Revert { id: "a".into(), name: "A".into(), release: strs(&["dvr"]) }]);
        let acts = m.tick(2, true, &edited, &run(&["a.exe"]));
        assert_eq!(acts, vec![Action::Apply { id: "a".into(), name: "A".into(), tweaks: strs(&["mmcss"]) }]);
    }

    #[test]
    fn a_clock_that_stalls_does_not_underflow() {
        let mut m = Machine::new(1000);
        let games = [game("a", "a.exe", &["dvr"])];
        m.tick(100, true, &games, &run(&["a.exe"]));
        m.tick(500, true, &games, &run(&[]));
        assert!(m.tick(400, true, &games, &run(&[])).is_empty());
    }

    // ---- apply_session / release_session

    fn dvr_values(reg: &MemoryRegistry) -> (Option<RegValue>, Option<RegValue>) {
        (
            reg.get(Hive::Hkcu, DVR_PATH, "GameDVR_Enabled").unwrap(),
            reg.get(Hive::Hkcu, r"Software\Microsoft\Windows\CurrentVersion\GameDVR", "AppCaptureEnabled").unwrap(),
        )
    }

    #[test]
    fn session_apply_then_release_restores_the_old_values() {
        let mut reg = MemoryRegistry::default();
        reg.set(Hive::Hkcu, DVR_PATH, "GameDVR_Enabled", &RegValue::Dword(1)).unwrap();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        let r = apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        assert_eq!(r.applied, strs(&["dvr"]));
        assert_eq!(dvr_values(&reg).0, Some(RegValue::Dword(0)));
        assert_eq!(owned.entries["dvr"].len(), 2);

        let r = release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert_eq!(r.reverted, strs(&["dvr"]));
        // Back to the old value, and the value that did not exist is gone again.
        assert_eq!(dvr_values(&reg), (Some(RegValue::Dword(1)), None));
        assert!(owned.is_empty());
        assert!(j.entries.iter().all(|e| e.reverted));
    }

    /// A process that dies while a game's profile is applied: the registry keeps the changed values, the files
    /// on disk are whatever was last saved, and the next start reads them back and puts the PC as it was.
    fn killed_at(save_calls_before_death: usize) -> (MemoryRegistry, std::path::PathBuf) {
        let dir = std::env::temp_dir().join(format!("pcopti-kill-{}-{save_calls_before_death}", std::process::id()));
        std::fs::remove_dir_all(&dir).ok();
        std::fs::create_dir_all(&dir).unwrap();
        let (jpath, opath) = (dir.join("journal.json"), dir.join("owned.json"));
        let mut reg = MemoryRegistry::default();
        reg.set(Hive::Hkcu, DVR_PATH, "GameDVR_Enabled", &RegValue::Dword(1)).unwrap();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        let mut calls = 0usize;
        let died = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            apply_session_saving(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW, &mut |j, o| {
                if calls >= save_calls_before_death {
                    panic!("the process was killed here");
                }
                calls += 1;
                o.save(&opath).and(j.save(&jpath))
            })
        }));
        // Reaching the end means the process lived through the apply; it is killed right after.
        let _ = died;
        (reg, dir)
    }

    #[test]
    fn a_process_killed_mid_profile_is_put_back_at_next_start() {
        // Death after every save the apply makes, and before each one: every point leaves the PC recoverable.
        for deaths in 0..4 {
            let (mut reg, dir) = killed_at(deaths);
            let (jpath, opath) = (dir.join("journal.json"), dir.join("owned.json"));
            // "Next start": nothing is in memory, only the files and the registry.
            let mut journal = Journal::try_load(&jpath).unwrap();
            let mut owned = Owned::try_load(&opath).unwrap();
            journal.settle(&reg).unwrap();
            let tweaks = owned.tweak_ids();
            release_session(&mut reg, &mut journal, &mut owned, &tweaks);
            let (first, second) = dvr_values(&reg);
            if deaths == 0 {
                // Killed before anything was recorded or written: the registry was never touched.
                assert_eq!(first, Some(RegValue::Dword(1)), "deaths={deaths}");
            } else {
                assert_eq!(first, Some(RegValue::Dword(1)), "the user's own value comes back (deaths={deaths})");
                assert_eq!(second, None, "a value Lathe added is removed again (deaths={deaths})");
                assert!(owned.is_empty(), "nothing stays owned (deaths={deaths})");
            }
            std::fs::remove_dir_all(&dir).ok();
        }
    }

    #[test]
    fn tweaks_the_user_already_enabled_are_never_reverted() {
        let mut reg = MemoryRegistry::default();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        // The user turned this on themselves earlier (a normal journaled apply).
        journal::apply(&mut reg, &mut j, &strs(&["dvr"]), NOW).unwrap();
        let r = apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        assert_eq!(r.already_on, strs(&["dvr"]));
        assert!(r.applied.is_empty());
        assert!(owned.is_empty());

        let r = release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert!(r.reverted.is_empty());
        assert_eq!(dvr_values(&reg).0, Some(RegValue::Dword(0)));
        assert!(j.entries.iter().all(|e| !e.reverted));
    }

    #[test]
    fn a_half_applied_tweak_only_owns_the_values_it_wrote() {
        let mut reg = MemoryRegistry::default();
        // One of dvr's two values is already at its target (user's own setting).
        reg.set(Hive::Hkcu, DVR_PATH, "GameDVR_Enabled", &RegValue::Dword(0)).unwrap();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        assert_eq!(owned.entries["dvr"].len(), 1);
        release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert_eq!(dvr_values(&reg), (Some(RegValue::Dword(0)), None));
    }

    #[test]
    fn a_second_game_wanting_the_same_tweak_keeps_the_first_games_ownership() {
        let mut reg = MemoryRegistry::default();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        let second = apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        assert_eq!(second.already_on, strs(&["dvr"]));
        // Still owned, so the last game to quit can release it.
        let r = release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert_eq!(r.reverted, strs(&["dvr"]));
        assert_eq!(dvr_values(&reg), (None, None));
    }

    #[test]
    fn unknown_and_non_session_tweaks_fail_without_blocking_the_rest() {
        let mut reg = MemoryRegistry::default();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        let r = apply_session(&mut reg, &mut j, &mut owned, &strs(&["hags", "nope", "dvr"]), NOW);
        assert_eq!(r.applied, strs(&["dvr"]));
        assert_eq!(r.failed.len(), 2);
        assert_eq!(reg.get(Hive::Hklm, r"SYSTEM\CurrentControlSet\Control\GraphicsDrivers", "HwSchMode").unwrap(), None);
    }

    /// Registry that refuses every write to one path, like a missing admin right.
    struct Denying(MemoryRegistry);
    impl Registry for Denying {
        fn get(&self, h: Hive, p: &str, n: &str) -> crate::registry::Result<Option<RegValue>> {
            self.0.get(h, p, n)
        }
        fn set(&mut self, h: Hive, p: &str, n: &str, v: &RegValue) -> crate::registry::Result<()> {
            if h == Hive::Hklm { Err("Access denied".into()) } else { self.0.set(h, p, n, v) }
        }
        fn delete(&mut self, h: Hive, p: &str, n: &str) -> crate::registry::Result<()> {
            self.0.delete(h, p, n)
        }
    }

    #[test]
    fn a_failing_tweak_is_reported_and_the_others_still_apply() {
        let mut reg = Denying(MemoryRegistry::default());
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        let r = apply_session(&mut reg, &mut j, &mut owned, &strs(&["net-throttle", "dvr"]), NOW);
        assert_eq!(r.applied, strs(&["dvr"]));
        assert_eq!(r.failed, vec![("net-throttle".to_string(), "Access denied".to_string())]);
    }

    #[test]
    fn release_keeps_what_it_could_not_revert() {
        struct NoDelete(MemoryRegistry);
        impl Registry for NoDelete {
            fn get(&self, h: Hive, p: &str, n: &str) -> crate::registry::Result<Option<RegValue>> {
                self.0.get(h, p, n)
            }
            fn set(&mut self, h: Hive, p: &str, n: &str, v: &RegValue) -> crate::registry::Result<()> {
                self.0.set(h, p, n, v)
            }
            fn delete(&mut self, _: Hive, _: &str, _: &str) -> crate::registry::Result<()> {
                Err("locked".into())
            }
        }
        let mut reg = NoDelete(MemoryRegistry::default());
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        let r = release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert_eq!(r.failed.len(), 1);
        assert!(r.reverted.is_empty());
        assert!(!owned.is_empty());
    }

    #[test]
    fn release_skips_entries_that_left_the_journal() {
        let mut reg = MemoryRegistry::default();
        let (mut j, mut owned) = (Journal::default(), Owned::default());
        apply_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]), NOW);
        j.entries.clear();
        let r = release_session(&mut reg, &mut j, &mut owned, &strs(&["dvr"]));
        assert_eq!(r.reverted, strs(&["dvr"]));
        assert!(owned.is_empty());
    }

    #[test]
    fn owned_round_trips_through_a_file() {
        let dir = std::env::temp_dir().join(format!("pcopti-owned-{}", std::process::id()));
        let path = dir.join("owned.json");
        let mut o = Owned::default();
        o.entries.insert("dvr".into(), strs(&["j1-0", "j1-1"]));
        o.save(&path).unwrap();
        assert_eq!(Owned::load(&path), o);
        assert_eq!(Owned::load(&dir.join("missing.json")), Owned::default());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn try_load_tells_missing_from_corrupt() {
        let dir = std::env::temp_dir().join(format!("pcopti-owned-try-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(Owned::try_load(&dir.join("missing.json")).unwrap(), Owned::default());
        let bad = dir.join("bad.json");
        std::fs::write(&bad, "{ not json").unwrap();
        assert!(Owned::try_load(&bad).is_err());
        assert!(Journal::try_load(&bad).is_err());
        assert_eq!(Journal::try_load(&dir.join("missing.json")).unwrap().entries.len(), 0);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn machine_reports_the_tweaks_live_games_want() {
        let mut m = Machine::new(1000);
        let games = vec![game("a", "a.exe", &["dvr"]), game("b", "b.exe", &["mmcss"])];
        m.tick(0, true, &games, &run(&["a.exe"]));
        assert_eq!(m.wanted_tweaks(), ["dvr".to_string()].into_iter().collect());
    }
}
