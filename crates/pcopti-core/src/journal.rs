use crate::registry::{show, Hive, RegValue, Registry};
use crate::tweaks::find;
use serde::{Deserialize, Serialize};

/// One registry write, with the value that was there before it.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JournalEntry {
    pub id: String,
    pub time: String,
    pub tweak_id: String,
    pub hive: Hive,
    pub path: String,
    pub name: String,
    pub before: Option<RegValue>,
    pub after: RegValue,
    pub reverted: bool,
    /// Saved to disk just before the value is written and cleared once it was. An entry still
    /// pending after a restart means the PC stopped in between; [`Journal::settle`] finds out which way.
    #[serde(default)]
    pub pending: bool,
}

impl JournalEntry {
    pub fn target(&self) -> String {
        format!("{}\\{}\\{}", self.hive, self.path, self.name)
    }
    pub fn before_text(&self) -> String {
        show(&self.before)
    }
}

#[derive(Default, Debug, Serialize, Deserialize)]
pub struct Journal {
    /// Newest first.
    pub entries: Vec<JournalEntry>,
}

impl Journal {
    pub fn load(path: &std::path::Path) -> Journal {
        std::fs::read_to_string(path).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
    }
    /// Like `load`, but only a missing file counts as an empty journal. A file that cannot be
    /// read or parsed is an error, so a caller that is about to save never overwrites history
    /// it failed to read.
    pub fn try_load(path: &std::path::Path) -> Result<Journal, String> {
        match std::fs::read_to_string(path) {
            Ok(s) => serde_json::from_str(&s).map_err(|e| format!("The change log could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Journal::default()),
            Err(e) => Err(format!("The change log could not be read ({e}); it was left as it is")),
        }
    }
    /// Written to a temp file first so a crash cannot leave a half-written journal.
    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        crate::atomic::write(path, serde_json::to_string_pretty(self).map_err(|e| e.to_string())?.as_bytes())
    }
}

/// Applies the named tweaks. Each value is recorded in the journal *before* it is
/// written; values that already hold their target are skipped and not journaled.
/// Stops at the first failure and leaves earlier writes journaled, so they can be reverted.
///
/// This version only changes the journal in memory. The app uses [`apply_saving`], which also puts
/// the journal on disk before every write.
pub fn apply(reg: &mut dyn Registry, journal: &mut Journal, ids: &[String], now: &str) -> Result<usize, String> {
    apply_saving(reg, journal, ids, now, &mut |_| Ok(()))
}

/// Like [`apply`], and calls `save` with the journal before each registry write, so a crash or power
/// loss between the write and the end of the run cannot leave a change with no undo record.
///
/// If `save` fails, the write is not made. If the write is refused, the entry is taken out of the
/// journal again (and `save` is called once more), so the log never lists a change that did not happen.
pub fn apply_saving(reg: &mut dyn Registry, journal: &mut Journal, ids: &[String], now: &str, save: &mut dyn FnMut(&Journal) -> Result<(), String>) -> Result<usize, String> {
    let mut written = 0;
    for tweak_id in ids {
        let def = find(tweak_id).ok_or_else(|| format!("{tweak_id} is not a registry tweak"))?;
        for op in def.ops {
            let before = reg.get(op.hive, op.path, op.name)?;
            let after = op.desired(before.as_ref());
            if write_logged(reg, journal, tweak_id, op.hive, op.path, op.name, before, after, now, save)? {
                written += 1;
            }
        }
    }
    Ok(written)
}

/// Writes one value the crash-safe way: the entry goes into the log (pending) and onto disk first, then the value
/// is written, then the entry stops being pending. Returns false, writing and logging nothing, when the value
/// already holds `after`. This is the one place that order lives; every journaled write goes through it.
#[allow(clippy::too_many_arguments)]
pub fn write_logged(
    reg: &mut dyn Registry,
    journal: &mut Journal,
    tweak_id: &str,
    hive: Hive,
    path: &str,
    name: &str,
    before: Option<RegValue>,
    after: RegValue,
    now: &str,
    save: &mut dyn FnMut(&Journal) -> Result<(), String>,
) -> Result<bool, String> {
    if before.as_ref() == Some(&after) {
        return Ok(false);
    }
    journal.entries.insert(
        0,
        JournalEntry {
            id: format!("j{}-{}", now.replace([' ', ':', '-'], ""), journal.entries.len()),
            time: now.to_string(),
            tweak_id: tweak_id.to_string(),
            hive,
            path: path.to_string(),
            name: name.to_string(),
            before,
            after: after.clone(),
            reverted: false,
            pending: true,
        },
    );
    if let Err(e) = save(journal) {
        journal.entries.remove(0);
        return Err(format!("The change log could not be saved, so nothing was changed: {e}"));
    }
    if let Err(e) = reg.set(hive, path, name, &after) {
        // Refused or failed: the value was not changed, so it must not be in the log as changed.
        journal.entries.remove(0);
        return match save(journal) {
            Ok(()) => Err(e),
            Err(e2) => Err(format!("{e}; the change log could not be cleaned up afterwards: {e2}")),
        };
    }
    // The value is written: the entry stops being pending. If this save fails the entry is only
    // pending on disk, which `settle` sorts out after a restart, and the caller's final save retries.
    journal.entries[0].pending = false;
    let _ = save(journal);
    Ok(true)
}

impl Journal {
    /// Sorts out entries that were still pending when the app last stopped, by looking at the registry:
    /// a value that holds the new value was written, so the entry stands; one that still holds the old
    /// value was never written, so the entry is dropped; anything else is dropped too, since nothing
    /// PC-Opti wrote is left to undo. An entry whose value cannot be read right now is left pending
    /// for a later try, so one unreadable value never blocks every other change. Returns whether
    /// anything changed, so the caller can save. Only call this while no change is running.
    pub fn settle(&mut self, reg: &dyn Registry) -> Result<bool, String> {
        let mut changed = false;
        let mut out = Vec::with_capacity(self.entries.len());
        for e in &self.entries {
            if !e.pending {
                out.push(e.clone());
                continue;
            }
            match reg.get(e.hive, &e.path, &e.name) {
                // Cannot be read: decide nothing, try again next time.
                Err(_) => out.push(e.clone()),
                Ok(current) => {
                    changed = true;
                    if current.as_ref() == Some(&e.after) {
                        let mut done = e.clone();
                        done.pending = false;
                        out.push(done);
                    }
                }
            }
        }
        self.entries = out;
        Ok(changed)
    }
}

/// Puts one journal entry's value back: the old value, or deletes it if there was none.
///
/// It only touches what PC-Opti left there. A value that was changed after PC-Opti set it is left alone
/// with an error, an entry whose value was changed again by a newer entry is just closed, and for a
/// "Key=Value;" setting only PC-Opti's own pair is put back.
pub fn revert(reg: &mut dyn Registry, journal: &mut Journal, entry_id: &str) -> Result<(), String> {
    let pos = journal.entries.iter().position(|e| e.id == entry_id).ok_or("No such change in the log")?;
    if journal.entries[pos].reverted {
        return Ok(());
    }
    // Later changes to the same value are in front of this one (newest first).
    let newer: Vec<bool> = {
        let e = &journal.entries[pos];
        journal.entries[..pos]
            .iter()
            .filter(|n| n.hive == e.hive && n.path.eq_ignore_ascii_case(&e.path) && n.name.eq_ignore_ascii_case(&e.name))
            .map(|n| n.reverted)
            .collect()
    };
    if newer.iter().any(|&reverted| !reverted) {
        return Err(format!("{} was changed again later. Undo the newer change first", journal.entries[pos].target()));
    }
    let e = &mut journal.entries[pos];
    // The journal file is user-writable, so only ever write to a place a known tweak owns, or to
    // a startup flag of the exact shape `startup::owns` accepts, or to Lathe's own Run entry (`autostart::owns`);
    // neither is in the catalogue.
    let startup_flag = crate::startup::owns(e) || crate::autostart::owns(e);
    let op = if startup_flag { None } else { find(&e.tweak_id).and_then(|d| d.ops.into_iter().find(|op| op.hive == e.hive && op.path.eq_ignore_ascii_case(&e.path) && op.name.eq_ignore_ascii_case(&e.name))) };
    if op.is_none() && !startup_flag {
        return Err(format!("{} is not a registry value PC-Opti changes, so it was not touched", e.target()));
    }
    if !newer.is_empty() {
        // A newer change was made on top and has already been undone, so the value is back to what that
        // one found, which includes whatever happened in between. Putting this older value back would
        // overwrite it.
        e.reverted = true;
        return Ok(());
    }
    // "Key=Value;" settings: only our pair is ours; other pairs in the string belong to Windows or other tools.
    if let Some(op) = op.filter(|op| op.kv) {
        let current = reg.get(e.hive, &e.path, &e.name)?;
        let key = match &op.value {
            RegValue::Str(pair) => pair.split_once('=').map_or(pair.as_str(), |(k, _)| k).to_string(),
            _ => return Err(format!("{} cannot be undone", e.target())),
        };
        let cur_text = match &current {
            Some(RegValue::Str(s)) => s.clone(),
            None => {
                e.reverted = true;
                return Ok(());
            }
            Some(other) => return Err(format!("{} was changed after PC-Opti set it (it is now {}), so it was left alone", e.target(), other)),
        };
        let our_value = match &op.value {
            RegValue::Str(p) => p.split_once('=').map(|(_, v)| v.to_string()).unwrap_or_default(),
            _ => String::new(),
        };
        match crate::tweaks::get_kv(&cur_text, &key) {
            // Our pair is gone already.
            None => {}
            Some(v) if v == our_value => {
                let old = match &e.before {
                    Some(RegValue::Str(b)) => crate::tweaks::get_kv(b, &key),
                    _ => None,
                };
                let rest = match old {
                    Some(v) => crate::tweaks::set_kv(&cur_text, &key, &v),
                    None => remove_kv(&cur_text, &key),
                };
                if rest.is_empty() && e.before.is_none() {
                    reg.delete(e.hive, &e.path, &e.name)?;
                } else if let (true, Some(b)) = (rest.is_empty(), e.before.as_ref().filter(|b| !matches!(b, RegValue::Str(_)))) {
                    // The value was not a plain string before (odd, but possible): put back exactly what was there.
                    reg.set(e.hive, &e.path, &e.name, b)?;
                } else {
                    reg.set(e.hive, &e.path, &e.name, &RegValue::Str(rest))?;
                }
            }
            Some(_) => return Err(format!("{} was changed after PC-Opti set it, so it was left alone", e.target())),
        }
        e.reverted = true;
        return Ok(());
    }
    // Only undo what PC-Opti itself left there. If the value is already what it was before (the PC
    // crashed before the write, or someone put it back), there is nothing to undo. If it is something
    // else, the user or another program changed it after us, and putting the old value back would
    // overwrite their choice.
    let current = reg.get(e.hive, &e.path, &e.name)?;
    if current == e.before {
        e.reverted = true;
        return Ok(());
    }
    if current.as_ref() != Some(&e.after) {
        return Err(format!("{} was changed after PC-Opti set it (it is now {}), so it was left alone", e.target(), show(&current)));
    }
    match &e.before {
        Some(v) => reg.set(e.hive, &e.path, &e.name, v)?,
        None => reg.delete(e.hive, &e.path, &e.name)?,
    }
    e.reverted = true;
    Ok(())
}

/// Reverts every un-reverted entry of one tweak, newest first.
///
/// If the log has nothing for the tweak, nothing is changed and 0 is returned: Lathe did not set that value, so
/// there is nothing to undo. (It may have been set before Lathe, by the person or by another program, or the log
/// may have been lost; in neither case is deleting it Lathe's call.) What the person can do instead is shown by
/// [`unlogged`] and done by [`reset_to_default`], which needs their confirmation and leaves its own undo record.
pub fn revert_tweak(reg: &mut dyn Registry, journal: &mut Journal, tweak_id: &str) -> Result<usize, String> {
    let ids: Vec<String> = journal.entries.iter().filter(|e| e.tweak_id == tweak_id && !e.reverted).map(|e| e.id.clone()).collect();
    for id in &ids {
        revert(reg, journal, id)?;
    }
    Ok(ids.len())
}

/// One value that holds a tweak's setting although Lathe has no record of putting it there.
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Unlogged {
    pub target: String,
    /// What it holds now, as the UI shows it.
    pub current: String,
    /// What "reset" would put there. `None` when the Windows default is not known: then nothing is offered.
    pub default: Option<String>,
}

/// The values of a tweak that currently hold its setting while the log has no open entry for the tweak.
/// Empty when Lathe did set it (undo works) or when the tweak is not on.
pub fn unlogged(reg: &dyn Registry, journal: &Journal, tweak_id: &str) -> Result<Vec<Unlogged>, String> {
    if journal.entries.iter().any(|e| e.tweak_id == tweak_id && !e.reverted) {
        return Ok(Vec::new());
    }
    let Some(def) = find(tweak_id) else { return Ok(Vec::new()) };
    let mut out = Vec::new();
    for op in &def.ops {
        let Some(cur) = reg.get(op.hive, op.path, op.name)? else { continue };
        if cur != op.desired(Some(&cur)) {
            continue;
        }
        out.push(Unlogged { target: op.target(), current: show(&Some(cur)), default: crate::tweaks::known_default(tweak_id, op).map(|d| show(&Some(d))) });
    }
    Ok(out)
}

/// Puts the values listed by [`unlogged`] back to the Windows default, but only those whose default is known, and
/// only if they still hold what was listed. Every change goes through the log, so it can be undone too.
///
/// Like [`apply_saving`], the undo record is on disk (as pending) before the registry is written, so a crash between
/// the two cannot leave a changed value with no record. `save` is called with the journal at each of those points.
pub fn reset_to_default(reg: &mut dyn Registry, journal: &mut Journal, tweak_id: &str, now: &str, save: &mut dyn FnMut(&Journal) -> Result<(), String>) -> Result<usize, String> {
    let items = unlogged(reg, journal, tweak_id)?;
    let Some(def) = find(tweak_id) else { return Ok(0) };
    let mut changed = 0;
    for op in &def.ops {
        let Some(default) = crate::tweaks::known_default(tweak_id, op) else { continue };
        if !items.iter().any(|i| i.target == op.target()) {
            continue;
        }
        let before = reg.get(op.hive, op.path, op.name)?;
        if before.as_ref() == Some(&default) {
            continue;
        }
        journal.entries.insert(
            0,
            JournalEntry {
                id: format!("j{}-{}", now.replace([' ', ':', '-'], ""), journal.entries.len()),
                time: now.to_string(),
                tweak_id: tweak_id.to_string(),
                hive: op.hive,
                path: op.path.to_string(),
                name: op.name.to_string(),
                before,
                after: default.clone(),
                reverted: false,
                pending: true,
            },
        );
        if let Err(e) = save(journal) {
            journal.entries.remove(0);
            return Err(format!("The change log could not be saved, so nothing was changed: {e}"));
        }
        if let Err(e) = reg.set(op.hive, op.path, op.name, &default) {
            journal.entries.remove(0);
            let _ = save(journal);
            return Err(e);
        }
        journal.entries[0].pending = false;
        let _ = save(journal);
        changed += 1;
    }
    Ok(changed)
}

fn remove_kv(current: &str, key: &str) -> String {
    current
        .split(';')
        .map(str::trim)
        .filter(|p| !p.is_empty() && !p.split_once('=').map_or(*p, |(k, _)| k).eq_ignore_ascii_case(key))
        .map(|p| format!("{p};"))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::registry::MemoryRegistry;

    #[test]
    fn revert_refuses_a_value_no_tweak_owns() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        j.entries.push(JournalEntry {
            id: "jX".into(),
            time: "t".into(),
            tweak_id: "dvr".into(),
            hive: Hive::Hklm,
            path: r"SOFTWARE\Evil".into(),
            name: "Run".into(),
            before: Some(RegValue::Dword(1)),
            after: RegValue::Dword(0),
            reverted: false,
            pending: false,
        });
        assert!(revert(&mut reg, &mut j, "jX").is_err());
        assert!(reg.values.is_empty());
        assert!(!j.entries[0].reverted);
    }

    #[test]
    fn revert_still_works_for_real_entries() {
        let mut reg = MemoryRegistry::default();
        let mut j = Journal::default();
        apply(&mut reg, &mut j, &["dvr".to_string()], "2026-12-21 20:00:00").unwrap();
        assert_eq!(revert_tweak(&mut reg, &mut j, "dvr").unwrap(), j.entries.len());
        assert!(j.entries.iter().all(|e| e.reverted));
    }
}
