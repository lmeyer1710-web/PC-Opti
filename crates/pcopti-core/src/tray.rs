//! The optional tray icon: its on/off setting, its fixed menu and the icon's colour. Off by default.
//! When it is off nothing is created and nothing runs. The icon colour follows the alerts, and
//! the menu only opens screens or starts things the person can already start.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub struct TraySetting {
    #[serde(default)]
    pub enabled: bool,
}

impl TraySetting {
    /// A missing or damaged file means off. The tray never appears by accident.
    pub fn load(path: &std::path::Path) -> Self {
        std::fs::read_to_string(path).ok().and_then(|t| serde_json::from_str(&t).ok()).unwrap_or_default()
    }

    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
    }
}

/// The menu, in order: (id, label). The ids are what the app acts on.
pub const MENU: [(&str, &str); 4] = [("open", "Open Lathe"), ("quick-scan", "Run quick scan"), ("games", "Open Games"), ("quit", "Quit Lathe")];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Good,
    Notice,
    Warn,
}

/// Green with no alerts, amber with only notices, red with any warning.
pub fn status(warn: usize, notice: usize) -> Status {
    if warn > 0 {
        Status::Warn
    } else if notice > 0 {
        Status::Notice
    } else {
        Status::Good
    }
}

pub fn tooltip(s: Status) -> &'static str {
    match s {
        Status::Good => "Lathe: nothing needs a look",
        Status::Notice => "Lathe: something is worth a look",
        Status::Warn => "Lathe: something needs a look",
    }
}

pub const ICON_SIZE: u32 = 32;

/// A filled circle in the status colour on a transparent square, as RGBA bytes.
pub fn icon_rgba(s: Status) -> Vec<u8> {
    let (r, g, b) = match s {
        Status::Good => (0x3F, 0xB9, 0x50),
        Status::Notice => (0xE3, 0xB3, 0x41),
        Status::Warn => (0xF8, 0x51, 0x49),
    };
    let n = ICON_SIZE as i32;
    let mut out = Vec::with_capacity((n * n * 4) as usize);
    for y in 0..n {
        for x in 0..n {
            // Distance from the centre of the square, in half-pixels.
            let (dx, dy) = (2 * x + 1 - n, 2 * y + 1 - n);
            let inside = dx * dx + dy * dy <= (n - 4) * (n - 4);
            out.extend_from_slice(&if inside { [r, g, b, 255] } else { [0, 0, 0, 0] });
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_off_unless_the_person_turned_it_on() {
        assert!(!TraySetting::default().enabled);
        let dir = std::env::temp_dir().join(format!("lathe-tray-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join("tray.json");
        assert!(!TraySetting::load(&p).enabled, "missing file is off");
        std::fs::write(&p, "{ broken").unwrap();
        assert!(!TraySetting::load(&p).enabled, "damaged file is off");
        std::fs::write(&p, r#"{"enabled":"yes"}"#).unwrap();
        assert!(!TraySetting::load(&p).enabled, "a wrong value is off");
        TraySetting { enabled: true }.save(&p).unwrap();
        assert!(TraySetting::load(&p).enabled);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn the_colour_follows_the_worst_alert() {
        assert_eq!(status(0, 0), Status::Good);
        assert_eq!(status(0, 3), Status::Notice);
        assert_eq!(status(1, 3), Status::Warn);
        assert_ne!(icon_rgba(Status::Good), icon_rgba(Status::Warn));
        assert_ne!(tooltip(Status::Good), tooltip(Status::Warn));
    }

    #[test]
    fn the_icon_is_a_round_dot_on_a_clear_background() {
        let px = icon_rgba(Status::Good);
        assert_eq!(px.len(), (ICON_SIZE * ICON_SIZE * 4) as usize);
        let at = |x: u32, y: u32| &px[((y * ICON_SIZE + x) * 4) as usize..][..4];
        assert_eq!(at(16, 16)[3], 255, "centre is solid");
        assert_eq!(at(0, 0)[3], 0, "corner is clear");
    }

    #[test]
    fn the_menu_only_opens_or_starts_things_and_has_no_speed_wording() {
        let ids: Vec<_> = MENU.iter().map(|(i, _)| *i).collect();
        assert_eq!(ids, ["open", "quick-scan", "games", "quit"]);
        for (_, l) in MENU {
            assert!(!l.to_lowercase().contains("boost") && !l.to_lowercase().contains("optimi"));
        }
    }
}
