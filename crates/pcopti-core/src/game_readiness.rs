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
}

/// The rows, in the order the page shows them.
pub const ORDER: [Check; 6] = [Check::GpuPreference, Check::ShaderCache, Check::Upscaler, Check::Saves, Check::LastCrash, Check::Conflicts];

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

/// Always six rows in a fixed order. A check with no reading is "not measured", never "ok".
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

#[cfg(test)]
mod tests {
    use super::*;

    fn r(c: Check, s: State) -> Reading {
        Reading { check: c, state: s, text: "x".into() }
    }

    #[test]
    fn six_rows_in_a_fixed_order_and_a_missing_check_is_not_measured() {
        let out = compose(vec![r(Check::Saves, State::Ok), r(Check::GpuPreference, State::NeedsAttention)]);
        let order: Vec<_> = out.rows.iter().map(|x| x.check).collect();
        assert_eq!(order, ORDER);
        assert_eq!(out.needs_attention, 1);
        assert_eq!(out.not_measured, 4);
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
}
