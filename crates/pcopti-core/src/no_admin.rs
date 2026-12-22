//! No-admin matrix for the registry tweaks and repairs: with administrator rights refused, every item either works
//! (it only touches the current user's settings) or says "needs administrator rights" plainly, changes nothing and
//! leaves no open undo record. Reading its state never needs admin.

use crate::journal::{apply, revert_tweak, Journal};
use crate::registry::{is_needs_admin, Hive, MemoryRegistry, RegValue, Registry, NEEDS_ADMIN};
use crate::tweaks::{preview, repair_defs, status, tweak_defs, TweakDef};

/// Windows without administrator rights: the machine hive cannot be written, the user's own can.
#[derive(Default)]
struct NoAdmin(MemoryRegistry);

impl Registry for NoAdmin {
    fn get(&self, h: Hive, p: &str, n: &str) -> Result<Option<RegValue>, String> {
        self.0.get(h, p, n)
    }
    fn set(&mut self, h: Hive, p: &str, n: &str, v: &RegValue) -> Result<(), String> {
        if h == Hive::Hklm {
            return Err(NEEDS_ADMIN.to_string());
        }
        self.0.set(h, p, n, v)
    }
    fn delete(&mut self, h: Hive, p: &str, n: &str) -> Result<(), String> {
        if h == Hive::Hklm {
            return Err(NEEDS_ADMIN.to_string());
        }
        self.0.delete(h, p, n)
    }
    fn key_exists(&self, h: Hive, p: &str) -> Result<bool, String> {
        self.0.key_exists(h, p)
    }
}

fn all() -> Vec<TweakDef> {
    tweak_defs().into_iter().chain(repair_defs()).collect()
}

#[test]
fn reading_the_state_of_every_item_needs_no_admin() {
    let reg = NoAdmin::default();
    for d in all() {
        status(&reg, &d).unwrap_or_else(|e| panic!("{}: {e}", d.id));
        preview(&reg, &d).unwrap_or_else(|e| panic!("{}: {e}", d.id));
    }
}

#[test]
fn each_item_either_works_without_admin_or_says_it_needs_admin_and_changes_nothing() {
    let (mut works, mut needs) = (0, 0);
    for d in all() {
        let uses_machine_hive = d.ops.iter().any(|o| o.hive == Hive::Hklm);
        let mut reg = NoAdmin::default();
        let mut j = Journal::default();
        let r = apply(&mut reg, &mut j, &[d.id.to_string()], "2026-12-22 12:00:00");
        if uses_machine_hive {
            needs += 1;
            let e = r.expect_err(d.id);
            assert!(is_needs_admin(&e), "{}: {e}", d.id);
            assert!(!e.contains('\\'), "{}: the message names a registry path: {e}", d.id);
            // A tweak with both kinds of op may have written its user-hive values before the refusal; those stay undoable.
            assert!(j.entries.iter().all(|e| e.hive == Hive::Hkcu && !e.pending), "{}: an entry for a refused write is open", d.id);
            assert_eq!(reg.0.values.iter().filter(|((h, _, _), _)| *h == Hive::Hklm).count(), 0, "{}", d.id);
            assert_eq!(revert_tweak(&mut reg, &mut j, d.id).unwrap(), j.entries.len(), "{}: undo of what was written", d.id);
        } else {
            works += 1;
            r.unwrap_or_else(|e| panic!("{} should work without admin: {e}", d.id));
            assert!(!j.entries.is_empty(), "{}", d.id);
            revert_tweak(&mut reg, &mut j, d.id).unwrap();
            assert!(reg.0.values.is_empty(), "{}: undo left something behind", d.id);
        }
    }
    assert!(works >= 5 && needs >= 5, "the matrix covers both kinds ({works} work, {needs} need admin)");
}
