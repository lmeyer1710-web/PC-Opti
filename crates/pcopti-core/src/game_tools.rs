//! Programs a person adds to a game's page (a mod manager, a trainer, Cheat Engine for a single-player game) that
//! Lathe starts next to the game on request. Lathe only starts what the person added: it never injects or loads
//! anything into a game, never changes the tool, and never starts one for a game with online anti-cheat.
//! This file is the list and its rules; starting a program is done on the Windows side.

use serde::{Deserialize, Serialize};

const MAX_PER_GAME: usize = 20;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GameTool {
    pub id: String,
    pub game_id: String,
    pub name: String,
    pub path: String,
    pub args: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ToolStore {
    pub tools: Vec<GameTool>,
}

fn plain(s: &str) -> bool {
    !s.chars().any(|c| c.is_control())
}

/// A tool path must be a full path to an .exe on a drive: no relative paths, no network paths, no `..`.
fn valid_path(p: &str) -> bool {
    let b = p.as_bytes();
    p.len() <= 260
        && plain(p)
        && b.len() > 6
        && b[0].is_ascii_alphabetic()
        && p.is_char_boundary(3)
        && &p[1..3] == ":\\"
        // Only the drive colon: a later ':' would name an NTFS alternate data stream (C:\a.exe:evil.exe).
        && !p[2..].contains([':', '<', '>', '"', '|', '?', '*'])
        && p.to_ascii_lowercase().ends_with(".exe")
        && !p.split(['\\', '/']).any(|part| part == ".." || part == ".")
        && !p.contains('/')
}

impl GameTool {
    /// The same rules `add` applies, for a tool read back from the file (which a person may have edited by hand).
    pub fn is_sound(&self) -> bool {
        let n = self.name.chars().count();
        n > 0 && n <= 60 && plain(&self.name) && self.name == self.name.trim()
            && valid_path(&self.path)
            && self.args.chars().count() <= 300 && plain(&self.args)
            && !self.game_id.is_empty()
            && self.id.strip_prefix("tool-").is_some_and(|d| d.parse::<u64>().is_ok())
    }
}

impl ToolStore {
    /// What is left of a stored list after every tool is checked again: unsound tools, repeated ids, repeats of the
    /// same path and arguments for a game, and anything beyond the per-game limit are dropped.
    pub fn sanitized(self) -> ToolStore {
        let mut out = ToolStore::default();
        for t in self.tools {
            let dup = out.tools.iter().any(|o| o.id == t.id || (o.game_id == t.game_id && o.path.eq_ignore_ascii_case(&t.path) && o.args == t.args));
            if t.is_sound() && !dup && out.for_game(&t.game_id).len() < MAX_PER_GAME {
                out.tools.push(t);
            }
        }
        out
    }

    pub fn for_game(&self, game_id: &str) -> Vec<&GameTool> {
        self.tools.iter().filter(|t| t.game_id == game_id).collect()
    }

    pub fn get(&self, id: &str) -> Option<&GameTool> {
        self.tools.iter().find(|t| t.id == id)
    }

    pub fn add(&mut self, game_id: &str, name: &str, path: &str, args: &str) -> Result<GameTool, String> {
        let name = name.trim();
        if name.is_empty() || name.chars().count() > 60 || !plain(name) {
            return Err("Give the tool a short name (up to 60 characters).".into());
        }
        let path = path.trim();
        if !valid_path(path) {
            return Err("Pick the tool's .exe file by its full path on a drive (for example C:\\Tools\\tool.exe).".into());
        }
        let args = args.trim();
        if args.chars().count() > 300 || !plain(args) {
            return Err("The arguments are too long or hold characters Lathe will not pass on.".into());
        }
        if self.for_game(game_id).len() >= MAX_PER_GAME {
            return Err("This game already has the most tools Lathe keeps. Remove one first.".into());
        }
        if self.for_game(game_id).iter().any(|t| t.path.eq_ignore_ascii_case(path) && t.args == args) {
            return Err("That tool is already on this game's list.".into());
        }
        let next = self.tools.iter().filter_map(|t| t.id.strip_prefix("tool-")?.parse::<u64>().ok()).max().unwrap_or(0) + 1;
        let tool = GameTool { id: format!("tool-{next}"), game_id: game_id.to_string(), name: name.to_string(), path: path.to_string(), args: args.to_string() };
        self.tools.push(tool.clone());
        Ok(tool)
    }

    pub fn remove(&mut self, id: &str) -> bool {
        let before = self.tools.len();
        self.tools.retain(|t| t.id != id);
        self.tools.len() != before
    }
}

/// Whether a tool may be started for this game. `online` is the anti-cheat check on the game's folder.
pub fn may_launch(online: bool) -> Result<(), String> {
    if online {
        Err("This game has online anti-cheat, so Lathe does not start tools for it.".into())
    } else {
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn add(s: &mut ToolStore, g: &str, name: &str, path: &str, args: &str) -> Result<GameTool, String> {
        s.add(g, name, path, args)
    }

    #[test]
    fn a_tool_is_added_listed_and_removed() {
        let mut s = ToolStore::default();
        let t = add(&mut s, "g1", "  Cheat Engine ", "C:\\Program Files\\Cheat Engine\\cheatengine-x86_64.exe", " ").unwrap();
        assert_eq!((t.id.as_str(), t.name.as_str(), t.args.as_str()), ("tool-1", "Cheat Engine", ""));
        add(&mut s, "g2", "Vortex", "D:\\Apps\\Vortex.EXE", "--game x").unwrap();
        assert_eq!(s.for_game("g1").len(), 1);
        assert_eq!(s.get("tool-2").unwrap().game_id, "g2");
        assert!(s.remove("tool-1"));
        assert!(!s.remove("tool-1"));
        assert_eq!(add(&mut s, "g1", "Again", "C:\\t.exe", "").unwrap().id, "tool-3", "ids are never reused for a different tool");
    }

    #[test]
    fn only_full_exe_paths_on_a_drive_are_accepted() {
        let mut s = ToolStore::default();
        for bad in ["tool.exe", "\\\\server\\share\\t.exe", "C:\\tools\\t.bat", "C:\\tools\\..\\t.exe", "C:/tools/t.exe", "C:\\t.exe\u{0}", "C:\\tools\\t.exe.txt", "C:\\", "", "C\u{20ac}:\\tools\\t.exe", "C:\\a.exe:evil.exe", "C:\\tools\\a?.exe", "http://x/t.exe", ".\\t.exe", "C:t.exe"] {
            assert!(add(&mut s, "g", "x", bad, "").is_err(), "{bad:?}");
        }
        assert!(s.tools.is_empty());
        assert!(add(&mut s, "g", "x", "C:\\tools\\t.exe", "").is_ok());
    }

    #[test]
    fn names_and_arguments_are_plain_and_short() {
        let mut s = ToolStore::default();
        assert!(add(&mut s, "g", "", "C:\\t.exe", "").is_err());
        assert!(add(&mut s, "g", &"x".repeat(61), "C:\\t.exe", "").is_err());
        assert!(add(&mut s, "g", "a\nb", "C:\\t.exe", "").is_err());
        assert!(add(&mut s, "g", "x", "C:\\t.exe", "line\nbreak").is_err());
        assert!(add(&mut s, "g", "x", "C:\\t.exe", &"a".repeat(301)).is_err());
        assert!(add(&mut s, "g", "x", "C:\\t.exe", &"a".repeat(300)).is_ok());
    }

    #[test]
    fn a_hand_edited_store_keeps_only_sound_tools() {
        let t = |id: &str, path: &str, args: &str| GameTool { id: id.into(), game_id: "g".into(), name: "x".into(), path: path.into(), args: args.into() };
        let store = ToolStore { tools: vec![
            t("tool-1", "C:\\ok\\a.exe", ""),
            t("tool-2", "\\\\server\\share\\a.exe", ""),
            t("tool-3", "C:\\ok\\run.bat", ""),
            t("tool-4", "C:\\ok\\b.exe", "a\nb"),
            t("tool-5", "C:\\ok\\..\\c.exe", ""),
            t("tool-1", "C:\\ok\\d.exe", ""),
            t("evil", "C:\\ok\\e.exe", ""),
            t("tool-6", "c:\\OK\\A.exe", ""),
        ] };
        let kept = store.sanitized();
        assert_eq!(kept.tools.iter().map(|t| t.id.as_str()).collect::<Vec<_>>(), vec!["tool-1"]);
        assert!(!t("tool-9", "\\\\s\\h\\a.exe", "").is_sound());
    }

    #[test]
    fn duplicates_and_too_many_are_refused() {
        let mut s = ToolStore::default();
        add(&mut s, "g", "x", "C:\\t.exe", "").unwrap();
        assert!(add(&mut s, "g", "y", "c:\\T.EXE", "").is_err(), "same path, any case");
        assert!(add(&mut s, "g", "y", "C:\\t.exe", "-a").is_ok(), "other arguments are another entry");
        assert!(add(&mut s, "h", "y", "C:\\t.exe", "").is_ok(), "another game");
        for i in 0..18 {
            add(&mut s, "g", "n", &format!("C:\\tools\\t{i}.exe"), "").unwrap();
        }
        assert!(add(&mut s, "g", "n", "C:\\tools\\more.exe", "").unwrap_err().contains("most tools"));
    }

    #[test]
    fn an_online_game_never_launches_tools() {
        assert!(may_launch(false).is_ok());
        assert!(may_launch(true).unwrap_err().contains("anti-cheat"));
    }

    #[test]
    fn the_json_for_the_screen_is_camel_case_and_round_trips() {
        let mut s = ToolStore::default();
        add(&mut s, "g1", "T", "C:\\t.exe", "-x").unwrap();
        let j = serde_json::to_value(&s.tools[0]).unwrap();
        for k in ["id", "gameId", "name", "path", "args"] {
            assert!(j.get(k).is_some(), "{k}");
        }
        let back: ToolStore = serde_json::from_str(&serde_json::to_string(&s).unwrap()).unwrap();
        assert_eq!(back, s);
    }
}
