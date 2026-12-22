//! A short fixed list of one-click actions. Each says in one line what it does, what undoes it
//! (where anything does), and always needs a confirmation. They change no setting and make no
//! speed claim. The UI sends only an id; what runs is fixed in `pcopti-win`, never built from text.

use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QuickFix {
    pub id: &'static str,
    pub title: &'static str,
    /// One plain line on exactly what happens.
    pub does: &'static str,
    /// What undoes it, or says nothing is needed. Never empty.
    pub undo: &'static str,
    /// The sentence on the confirm button's dialog.
    pub confirm: &'static str,
    /// Needs administrator rights to work; the screen can say so before the click.
    pub needs_admin: bool,
}

pub const FIXES: &[QuickFix] = &[
    QuickFix {
        id: "restart-explorer",
        title: "Restart Windows Explorer",
        does: "Closes and reopens the taskbar, desktop and open folder windows.",
        undo: "Nothing to undo. Folder windows that were open close and can be opened again.",
        confirm: "Your taskbar and any open folder windows will close and reopen. File copies running in an Explorer window will stop. Unsaved work in other programs is not affected.",
        needs_admin: false,
    },
    QuickFix {
        id: "flush-dns",
        title: "Clear the DNS cache",
        does: "Empties Windows' list of recently looked-up website addresses.",
        undo: "Nothing to undo. Windows fills the list again as you browse.",
        confirm: "Windows will forget the website addresses it remembered. The first visits afterwards look them up again.",
        needs_admin: true,
    },
    QuickFix {
        id: "disk-cleanup",
        title: "Open Disk Cleanup",
        does: "Opens Windows' own Disk Cleanup tool. Nothing is deleted until you choose it there.",
        undo: "Nothing to undo; closing the window changes nothing.",
        confirm: "Windows' Disk Cleanup will open. Lathe deletes nothing.",
        needs_admin: false,
    },
    QuickFix {
        id: "open-storage",
        title: "Open Storage settings",
        does: "Opens the Windows Storage page so you can see what uses each drive.",
        undo: "Nothing to undo; Lathe changes nothing on that page.",
        confirm: "The Windows Storage page will open. Lathe changes nothing there.",
        needs_admin: false,
    },
];

pub fn find(id: &str) -> Option<&'static QuickFix> {
    FIXES.iter().find(|f| f.id == id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_fix_says_what_it_does_what_undoes_it_and_asks_first() {
        for f in FIXES {
            assert!(!f.title.is_empty() && !f.does.is_empty() && !f.undo.is_empty() && !f.confirm.is_empty(), "{}", f.id);
        }
        for (i, a) in FIXES.iter().enumerate() {
            assert!(FIXES[i + 1..].iter().all(|b| b.id != a.id));
        }
    }

    #[test]
    fn no_boost_wording_and_no_claims() {
        for f in FIXES {
            let t = format!("{} {} {} {}", f.title, f.does, f.undo, f.confirm).to_lowercase();
            for w in ["boost", "speed up", "faster", "fps", "optimi", "free up memory", "clean your pc", "improve"] {
                assert!(!t.contains(w), "{}: {w}", f.id);
            }
        }
    }

    #[test]
    fn the_explorer_warning_names_what_people_lose() {
        assert!(find("restart-explorer").unwrap().confirm.contains("File copies running in an Explorer window will stop"));
    }

    #[test]
    fn unknown_ids_run_nothing() {
        assert!(find("restart-explorer").is_some());
        for bad in ["", "powershell", "restart-explorer; calc", "Restart-Explorer", "../x"] {
            assert!(find(bad).is_none(), "{bad:?}");
        }
    }
}
