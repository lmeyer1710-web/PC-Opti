//! One shared answer to "can Lathe do or read this on this PC?", with one set of words.
//!
//! A check or tweak is in one of four states. They are never mixed up: "not measured" means Lathe could
//! not read it, "not available" means this Windows or hardware cannot have it, "needs admin" means it
//! would work if Lathe were run as administrator. None of them is an error, and none is shown as a
//! good or bad result.

use serde::Serialize;

use crate::tweaks;

/// What Lathe knows about the Windows it runs on. Any part that could not be read is `None`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct WindowsInfo {
    /// The build number, e.g. 19045 or 26100 (the part before the dot of "26100.2605").
    pub build: Option<u32>,
    /// Windows' edition id: "Core" (Home), "Professional", "Enterprise", "Education" and so on.
    pub edition: Option<String>,
    pub elevated: bool,
}

impl WindowsInfo {
    /// Builds from the scanner's `sys.windows.build` text ("26100.2605") and the edition name.
    pub fn from_facts(build_text: Option<&str>, edition: Option<&str>, elevated: bool) -> Self {
        WindowsInfo {
            build: build_text.and_then(|b| b.split('.').next()).and_then(|b| b.trim().parse().ok()),
            edition: edition.map(|e| e.trim().to_string()).filter(|e| !e.is_empty()),
            elevated,
        }
    }
    /// Reads the build and edition from the registry. Anything that cannot be read stays `None`, which the
    /// checks answer with "not measured" and never with a guess.
    pub fn read(reg: &dyn crate::registry::Registry, elevated: bool) -> Self {
        use crate::registry::{Hive, RegValue};
        const CV: &str = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
        let text = |name: &str| match reg.get(Hive::Hklm, CV, name) {
            Ok(Some(RegValue::Str(s))) => Some(s),
            _ => None,
        };
        WindowsInfo::from_facts(text("CurrentBuildNumber").as_deref(), text("EditionID").as_deref(), elevated)
    }
    fn is_home(&self) -> Option<bool> {
        // Windows' own edition id for Home is "Core" ("CoreN", "CoreSingleLanguage"); some sources say "Home".
        self.edition.as_ref().map(|e| {
            let e = e.to_lowercase();
            e.starts_with("core") || e.contains("home")
        })
    }
}

/// The four states. The wording comes only from `text()`.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "state", content = "because", rename_all = "camelCase")]
pub enum Availability {
    Available,
    /// Lathe could not read what it needs. The text says what was missing.
    NotMeasured(String),
    /// This Windows, edition or hardware cannot have it. The text says which.
    NotAvailable(String),
    NeedsAdmin,
}

impl Availability {
    /// The line the screen and the log show. Plain words, no error codes.
    pub fn text(&self) -> String {
        match self {
            Availability::Available => "Available on this PC.".into(),
            Availability::NotMeasured(why) => format!("Not measured: {why}"),
            Availability::NotAvailable(why) => format!("Not available on this PC, because {why}."),
            Availability::NeedsAdmin => "Needs administrator rights. Run Lathe as administrator to check this.".into(),
        }
    }
    pub fn is_available(&self) -> bool {
        matches!(self, Availability::Available)
    }
}

/// What a check or tweak needs. Only facts that are documented are listed.
#[derive(Clone, Copy, Debug, Default)]
pub struct Needs {
    /// The first Windows build that has it, and the name people know that build by.
    pub min_build: Option<(u32, &'static str)>,
    /// Not on Windows Home.
    pub not_home: bool,
    pub admin: bool,
}

/// The needs of every tweak id and check id Lathe knows. `None` means nothing special beyond the tweak's
/// own registry writes (see `tweak_needs`).
pub fn needs(id: &str) -> Option<Needs> {
    Some(match id {
        // Hardware-accelerated GPU scheduling arrived with Windows 10 version 2004 (build 19041).
        "hags" => Needs { min_build: Some((19041, "Windows 10 version 2004")), ..Needs::default() },
        // Advanced Shader Delivery arrived with Windows 11 24H2 (build 26100).
        "advanced-shader-delivery" => Needs { min_build: Some((26100, "Windows 11 24H2")), ..Needs::default() },
        _ => return None,
    })
}

/// A tweak writes to HKLM when any of its operations does, and then needs administrator rights.
fn tweak_needs_admin(id: &str) -> bool {
    tweaks::find(id).is_some_and(|d| d.ops.iter().any(|o| matches!(o.hive, crate::registry::Hive::Hklm)))
}

/// Is `id` available on this Windows? Order: not available (wrong Windows) first, then not measured
/// (cannot tell), then needs admin. Wrong Windows wins, because running as administrator cannot fix it.
pub fn check(id: &str, win: &WindowsInfo) -> Availability {
    let n = needs(id).unwrap_or_default();
    if let Some((min, name)) = n.min_build {
        match win.build {
            Some(b) if b < min => return Availability::NotAvailable(format!("it needs {name} or newer")),
            None => return Availability::NotMeasured("the Windows version could not be read".into()),
            _ => {}
        }
    }
    if n.not_home {
        match win.is_home() {
            Some(true) => return Availability::NotAvailable("it is not part of Windows Home".into()),
            None => return Availability::NotMeasured("the Windows edition could not be read".into()),
            Some(false) => {}
        }
    }
    if (n.admin || tweak_needs_admin(id)) && !win.elevated {
        return Availability::NeedsAdmin;
    }
    Availability::Available
}

#[cfg(test)]
mod tests {
    use super::*;

    // Fixtures: the three PCs the guards are tested against.
    fn win10() -> WindowsInfo { WindowsInfo::from_facts(Some("19045.5247"), Some("Professional"), true) }
    fn win11_home() -> WindowsInfo { WindowsInfo::from_facts(Some("26100.2605"), Some("Core"), true) }
    // German UI: the edition and display names are German, the build number is not. Lathe never reads
    // display text to decide, only the number and the edition id.
    fn win11_de() -> WindowsInfo { WindowsInfo::from_facts(Some("22631.4460"), Some("Professional"), false) }

    #[test]
    fn the_registry_reading_gives_build_and_edition_and_a_missing_one_stays_unknown() {
        use crate::registry::{Hive, MemoryRegistry, RegValue, Registry};
        let cv = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
        let mut reg = MemoryRegistry::default();
        reg.set(Hive::Hklm, cv, "CurrentBuildNumber", &RegValue::Str("26100".into())).unwrap();
        reg.set(Hive::Hklm, cv, "EditionID", &RegValue::Str("Core".into())).unwrap();
        let w = WindowsInfo::read(&reg, false);
        assert_eq!((w.build, w.edition.as_deref(), w.is_home()), (Some(26100), Some("Core"), Some(true)));
        let empty = WindowsInfo::read(&MemoryRegistry::default(), true);
        assert_eq!((empty.build, empty.edition.clone()), (None, None));
        assert!(matches!(check("hags", &empty), Availability::NotMeasured(_)));
    }

    #[test]
    fn build_number_is_read_before_the_dot() {
        assert_eq!(win10().build, Some(19045));
        assert_eq!(WindowsInfo::from_facts(Some("garbage"), None, false).build, None);
    }

    #[test]
    fn shader_delivery_needs_24h2() {
        assert_eq!(check("advanced-shader-delivery", &win11_home()), Availability::Available);
        assert_eq!(
            check("advanced-shader-delivery", &win10()).text(),
            "Not available on this PC, because it needs Windows 11 24H2 or newer."
        );
        assert!(!check("advanced-shader-delivery", &win11_de()).is_available());
    }

    #[test]
    fn hags_is_available_on_windows_10_2004_or_newer_but_needs_admin() {
        assert!(check("hags", &win10()).is_available());
        assert_eq!(check("hags", &win11_de()), Availability::NeedsAdmin);
        let old = WindowsInfo::from_facts(Some("18363"), Some("Core"), true);
        assert!(matches!(check("hags", &old), Availability::NotAvailable(_)));
    }

    #[test]
    fn unreadable_windows_is_not_measured_never_not_available() {
        let unknown = WindowsInfo { elevated: true, ..WindowsInfo::default() };
        assert!(matches!(check("hags", &unknown), Availability::NotMeasured(_)));
        assert!(check("advanced-shader-delivery", &unknown).text().starts_with("Not measured:"));
    }

    #[test]
    fn wrong_windows_wins_over_needs_admin() {
        let old = WindowsInfo::from_facts(Some("18363"), None, false);
        assert!(matches!(check("hags", &old), Availability::NotAvailable(_)));
    }

    #[test]
    fn per_user_tweaks_never_need_admin() {
        for id in ["dvr", "game-mode", "visual-perf", "transparency", "windowed-opt"] {
            assert!(check(id, &win11_de()).is_available(), "{id}");
        }
    }

    #[test]
    fn machine_wide_tweaks_need_admin_when_not_elevated() {
        for id in ["power-throttling", "mmcss", "timer-res", "net-throttle", "mpo-off"] {
            assert_eq!(check(id, &win11_de()), Availability::NeedsAdmin, "{id}");
        }
    }

    #[test]
    fn home_edition_guard_works_when_an_entry_asks_for_it() {
        let n = Needs { not_home: true, ..Needs::default() };
        assert!(n.not_home);
        assert_eq!(win11_home().is_home(), Some(true));
        assert_eq!(win10().is_home(), Some(false));
        assert_eq!(WindowsInfo::default().is_home(), None);
    }

    #[test]
    fn every_state_has_its_own_wording_and_serializes_by_name() {
        let all = [
            Availability::Available,
            Availability::NotMeasured("x".into()),
            Availability::NotAvailable("y".into()),
            Availability::NeedsAdmin,
        ];
        let texts: Vec<String> = all.iter().map(Availability::text).collect();
        for (i, a) in texts.iter().enumerate() {
            for b in &texts[i + 1..] {
                assert_ne!(a, b);
            }
            assert!(!a.to_lowercase().contains("error"));
        }
        let j = serde_json::to_string(&Availability::NeedsAdmin).unwrap();
        assert!(j.contains("needsAdmin"));
    }
}
