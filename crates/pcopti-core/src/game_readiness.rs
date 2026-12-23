//! One compact list for a game's page, put together from checks Lathe already has for that game.
//! Each row is ok, needs attention or not measured, and points at the screen with the detail.
//! There is no score and no speed claim: a row only repeats what its own check found.

use crate::upscalers::SwapState;
use serde::Serialize;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Check {
    GpuPreference,
    ShaderCache,
    Upscaler,
    Saves,
    LastCrash,
    Conflicts,
    GameDrive,
}

/// The rows, in the order the page shows them.
pub const ORDER: [Check; 7] = [Check::GpuPreference, Check::ShaderCache, Check::Upscaler, Check::Saves, Check::LastCrash, Check::Conflicts, Check::GameDrive];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum State {
    Ok,
    NeedsAttention,
    NotMeasured,
}

impl Check {
    pub fn title(self) -> &'static str {
        match self {
            Check::GpuPreference => "Graphics card choice",
            Check::ShaderCache => "Shader cache",
            Check::Upscaler => "Upscaler files",
            Check::Saves => "Saves backed up",
            Check::LastCrash => "Last crash",
            Check::Conflicts => "Programs that can clash",
            Check::GameDrive => "Drive the game is on",
        }
    }
    /// Where the detail lives; the screen maps this id to its page.
    pub fn detail(self) -> &'static str {
        match self {
            Check::GpuPreference => "gpu-preference",
            Check::ShaderCache => "shader-cache",
            Check::Upscaler => "game-upgrades",
            Check::Saves => "save-backup",
            Check::LastCrash => "crashes",
            Check::Conflicts => "conflicts",
            Check::GameDrive => "disk-size",
        }
    }
}

/// What one existing check says about this game.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reading {
    pub check: Check,
    pub state: State,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Row {
    pub check: Check,
    pub title: &'static str,
    pub state: State,
    pub text: String,
    pub detail: &'static str,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Readiness {
    pub rows: Vec<Row>,
    pub needs_attention: usize,
    pub not_measured: usize,
}

/// Always seven rows in a fixed order. A check with no reading is "not measured", never "ok".
/// If a check is given twice, the first reading wins.
pub fn compose(readings: Vec<Reading>) -> Readiness {
    let rows: Vec<Row> = ORDER
        .iter()
        .map(|c| {
            let (state, text) = match readings.iter().find(|r| r.check == *c) {
                Some(r) => (r.state, r.text.clone()),
                None => (State::NotMeasured, "Not measured for this game yet.".to_string()),
            };
            Row { check: *c, title: c.title(), state, text, detail: c.detail() }
        })
        .collect();
    let count = |s: State| rows.iter().filter(|r| r.state == s).count();
    Readiness { needs_attention: count(State::NeedsAttention), not_measured: count(State::NotMeasured), rows }
}

/// The upscaler row from the swap state of the game's newest backup, or None when Lathe never swapped a file here.
pub fn upscaler_reading(swap: Option<SwapState>) -> Reading {
    let (state, text) = match swap {
        None => (State::Ok, "Lathe has not swapped any file in this game."),
        Some(SwapState::InPlace) => (State::Ok, "The swapped file is in place."),
        Some(SwapState::BackToOriginal) => (State::NeedsAttention, "The original file is back (Steam's verify or a repair). The swap can be applied again."),
        Some(SwapState::ReplacedByGame) => (State::NeedsAttention, "The game replaced the file with its own. The swap can be applied again if a newer file is available."),
        Some(SwapState::Unreadable) => (State::NotMeasured, "Lathe could not read the file to check it."),
    };
    Reading { check: Check::Upscaler, state, text: text.into() }
}

/// What kind of drive a game's folder is on, as Windows reports it. Only what Windows says; a drive it will not
/// describe is `None` at the call site, never a guess.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DriveKind {
    Hdd,
    SataSsd,
    Nvme,
    /// Some other solid-state drive (USB, SD, an array): fast to seek, nothing more is claimed.
    OtherSsd,
}

impl DriveKind {
    /// The short id the screen reads.
    pub fn id(self) -> &'static str {
        match self {
            DriveKind::Hdd => "hdd",
            DriveKind::SataSsd => "sata-ssd",
            DriveKind::Nvme => "nvme",
            DriveKind::OtherSsd => "ssd",
        }
    }
}

/// The drive row. Only a hard drive is flagged, because that is the one move with a documented large change in
/// load times (TechSpot's tests: several times slower than an SSD). A SATA to NVMe move usually changes little, so
/// it is said once, as information. Lathe never moves a game and never says what it does for frame rates.
pub fn drive_reading(kind: Option<DriveKind>) -> Reading {
    let (state, text) = match kind {
        None => (State::NotMeasured, "Windows did not say what kind of drive this game's folder is on."),
        Some(DriveKind::Hdd) => (
            State::NeedsAttention,
            "This game is on a hard drive. In published tests games load several times slower from a hard drive than from an SSD. If an SSD has room, moving the game there is your choice; Lathe does not move files.",
        ),
        Some(DriveKind::SataSsd) => (State::Ok, "This game is on a SATA SSD. A move to an NVMe drive usually changes little, so there is nothing to do."),
        Some(DriveKind::Nvme) => (State::Ok, "This game is on an NVMe SSD. There is nothing to do."),
        Some(DriveKind::OtherSsd) => (State::Ok, "This game is on a solid-state drive."),
    };
    Reading { check: Check::GameDrive, state, text: text.into() }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn r(c: Check, s: State) -> Reading {
        Reading { check: c, state: s, text: "x".into() }
    }

    #[test]
    fn seven_rows_in_a_fixed_order_and_a_missing_check_is_not_measured() {
        let out = compose(vec![r(Check::Saves, State::Ok), r(Check::GpuPreference, State::NeedsAttention)]);
        let order: Vec<_> = out.rows.iter().map(|x| x.check).collect();
        assert_eq!(order, ORDER);
        assert_eq!(out.needs_attention, 1);
        assert_eq!(out.not_measured, 5);
        let shader = out.rows.iter().find(|x| x.check == Check::ShaderCache).unwrap();
        assert_eq!(shader.state, State::NotMeasured);
        assert!(compose(vec![]).rows.iter().all(|x| x.state == State::NotMeasured), "nothing read is never ok");
    }

    #[test]
    fn the_first_reading_for_a_check_wins_and_no_score_is_made() {
        let out = compose(vec![r(Check::Saves, State::Ok), r(Check::Saves, State::NeedsAttention)]);
        assert_eq!(out.rows.iter().find(|x| x.check == Check::Saves).unwrap().state, State::Ok);
        let json = serde_json::to_string(&out).unwrap();
        assert!(!json.contains("\"score\"") && !json.contains("\"grade\""));
    }

    #[test]
    fn every_row_points_at_a_detail_page_and_the_swap_texts_make_no_speed_claim() {
        for c in ORDER {
            assert!(!c.detail().is_empty() && !c.title().is_empty());
        }
        let all: String = [None, Some(SwapState::InPlace), Some(SwapState::BackToOriginal), Some(SwapState::ReplacedByGame), Some(SwapState::Unreadable)]
            .into_iter()
            .map(|s| upscaler_reading(s).text)
            .collect::<Vec<_>>()
            .join(" ")
            .to_lowercase();
        for w in ["fps", "faster", "boost", "better"] {
            assert!(!all.contains(w), "{w}");
        }
        assert_eq!(upscaler_reading(Some(SwapState::BackToOriginal)).state, State::NeedsAttention);
        assert_eq!(upscaler_reading(Some(SwapState::Unreadable)).state, State::NotMeasured);
    }

    #[test]
    fn only_a_hard_drive_is_flagged_and_no_text_promises_speed_or_tells_to_buy() {
        assert_eq!(drive_reading(Some(DriveKind::Hdd)).state, State::NeedsAttention);
        for k in [DriveKind::SataSsd, DriveKind::Nvme, DriveKind::OtherSsd] {
            assert_eq!(drive_reading(Some(k)).state, State::Ok);
        }
        assert_eq!(drive_reading(None).state, State::NotMeasured);
        let all: String = [None, Some(DriveKind::Hdd), Some(DriveKind::SataSsd), Some(DriveKind::Nvme), Some(DriveKind::OtherSsd)]
            .into_iter()
            .map(|k| drive_reading(k).text)
            .collect::<Vec<_>>()
            .join(" ")
            .to_lowercase();
        for w in ["fps", "frame", "faster", "boost", "buy", "gen 5", "pcie 5"] {
            assert!(!all.contains(w), "{w}");
        }
        assert!(drive_reading(Some(DriveKind::Hdd)).text.contains("does not move files"));
    }
}
