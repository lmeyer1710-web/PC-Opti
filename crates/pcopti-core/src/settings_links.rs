//! A fixed list of Windows Settings pages the app can open for the user. Open-only: the app
//! never changes a setting on these pages. The addresses are the ones Microsoft documents at
//! learn.microsoft.com/windows/apps/develop/launch/launch-settings. The UI sends only an id; the
//! address comes from this list, never from the UI.

use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SettingsPage {
    pub id: &'static str,
    pub title: &'static str,
    /// One plain sentence on what to look at there. No promise of speed.
    pub hint: &'static str,
    #[serde(skip)]
    pub uri: &'static str,
}

pub const PAGES: &[SettingsPage] = &[
    SettingsPage { id: "game-mode", title: "Game Mode", hint: "Windows' own switch for game mode. Lathe does not change it.", uri: "ms-settings:gaming-gamemode" },
    SettingsPage { id: "graphics", title: "Graphics (per app)", hint: "Choose which graphics card each game uses. Useful on laptops with two.", uri: "ms-settings:display-advancedgraphics" },
    SettingsPage { id: "display", title: "Display and HDR", hint: "Resolution, refresh rate and the HDR switch for each screen.", uri: "ms-settings:display" },
    SettingsPage { id: "power", title: "Power and sleep", hint: "Screen and sleep timers, and the power mode.", uri: "ms-settings:powersleep" },
    SettingsPage { id: "windows-update", title: "Windows Update", hint: "See pending updates and when the PC will restart.", uri: "ms-settings:windowsupdate" },
    SettingsPage { id: "storage", title: "Storage", hint: "See what is using each drive.", uri: "ms-settings:storagesense" },
];

/// The page for an id from the UI, if it is on the list.
pub fn page(id: &str) -> Option<&'static SettingsPage> {
    PAGES.iter().find(|p| p.id == id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_page_is_a_plain_settings_address() {
        for p in PAGES {
            let rest = p.uri.strip_prefix("ms-settings:").unwrap_or_else(|| panic!("{} is not ms-settings", p.id));
            assert!(!rest.is_empty() && rest.chars().all(|c| c.is_ascii_lowercase() || c == '-'), "{}", p.uri);
            assert!(!p.title.is_empty() && !p.hint.is_empty());
        }
    }

    #[test]
    fn ids_are_unique_and_unknown_ids_open_nothing() {
        for (i, a) in PAGES.iter().enumerate() {
            assert!(PAGES[i + 1..].iter().all(|b| b.id != a.id), "{}", a.id);
            assert_eq!(page(a.id), Some(a));
        }
        for bad in ["", "ms-settings:display", "Game Mode", "../x", "cmd /c calc"] {
            assert!(page(bad).is_none(), "{bad:?}");
        }
    }

    #[test]
    fn no_page_promises_speed() {
        for p in PAGES {
            let t = format!("{} {}", p.title, p.hint).to_lowercase();
            for w in ["fps", "faster", "boost", "speed up"] {
                assert!(!t.contains(w), "{}: {w}", p.id);
            }
        }
    }
}
