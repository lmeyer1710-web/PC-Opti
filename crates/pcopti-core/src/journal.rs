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
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string_pretty(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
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
            if before.as_ref() == Some(&after) {
                continue;
            }
            journal.entries.insert(
                0,
                JournalEntry {
                    id: format!("j{}-{}", now.replace([' ', ':', '-'], ""), journal.entries.len()),
                    time: now.to_string(),
                    tweak_id: tweak_id.clone(),
                    hive: op.hive,
                    path: op.path.to_string(),
                    name: op.name.to_string(),
                    before,
                    after: after.clone(),
                    reverted: false,
                },
            );
            if let Err(e) = save(journal) {
                journal.entries.remove(0);
                return Err(format!("The change log could not be saved, so nothing was changed: {e}"));
            }
            if let Err(e) = reg.set(op.hive, op.path, op.name, &after) {
                // Refused or failed: the value was not changed, so it must not be in the log as changed.
                journal.entries.remove(0);
                return match save(journal) {
                    Ok(()) => Err(e),
                    Err(e2) => Err(format!("{e}; the change log could not be cleaned up afterwards: {e2}")),
                };
            }
            written += 1;
        }
    }
    Ok(written)
}

/// Puts one journal entry's value back: the old value, or deletes it if there was none.
pub fn revert(reg: &mut dyn Registry, journal: &mut Journal, entry_id: &str) -> Result<(), String> {
    let e = journal.entries.iter_mut().find(|e| e.id == entry_id).ok_or("No such change in the log")?;
    if e.reverted {
        return Ok(());
    }
    // The journal file is user-writable, so only ever write to a place a known tweak owns.
    let known = find(&e.tweak_id).is_some_and(|d| d.ops.iter().any(|op| op.hive == e.hive && op.path.eq_ignore_ascii_case(&e.path) && op.name.eq_ignore_ascii_case(&e.name)));
    if !known {
        return Err(format!("{} is not a registry value PC-Opti changes, so it was not touched", e.target()));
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
/// If the log has nothing for the tweak (PC-Opti was reinstalled, or the log was deleted) but the
/// registry still holds the tweaked values, the values are returned to the Windows default instead:
/// removed, or for a "Key=Value;" string only that one pair removed. Those are the values Windows
/// has when nobody has set them, so nothing a user or another program chose is lost for these tweaks.
pub fn revert_tweak(reg: &mut dyn Registry, journal: &mut Journal, tweak_id: &str) -> Result<usize, String> {
    let ids: Vec<String> = journal.entries.iter().filter(|e| e.tweak_id == tweak_id && !e.reverted).map(|e| e.id.clone()).collect();
    for id in &ids {
        revert(reg, journal, id)?;
    }
    if ids.is_empty() {
        if let Some(def) = find(tweak_id) {
            let mut undone = 0;
            for op in &def.ops {
                let cur = reg.get(op.hive, op.path, op.name)?;
                let Some(cur) = cur else { continue };
                if cur != op.desired(Some(&cur)) {
                    continue;
                }
                match (&cur, op.kv, &op.value) {
                    (RegValue::Str(text), true, RegValue::Str(pair)) => {
                        let key = pair.split_once('=').map_or(pair.as_str(), |(k, _)| k);
                        let rest = remove_kv(text, key);
                        if rest.is_empty() { reg.delete(op.hive, op.path, op.name)? } else { reg.set(op.hive, op.path, op.name, &RegValue::Str(rest))? }
                    }
                    _ => reg.delete(op.hive, op.path, op.name)?,
                }
                undone += 1;
            }
            return Ok(undone);
        }
    }
    Ok(ids.len())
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
