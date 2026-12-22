//! Is there a restore point to go back to before Lathe changes something? Works on the list of
//! restore points it is given; it creates nothing. The screen shows the one button the "none yet"
//! and "old" states offer (create a restore point), which is an existing command.

use crate::scan::parse_time;
use serde::Serialize;

/// A restore point newer than this many days counts as recent enough.
pub const FRESH_DAYS: i64 = 14;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum State {
    /// A restore point from the last two weeks exists.
    Ready,
    /// There are restore points, but the newest is older than two weeks.
    Old,
    /// None was found (System Protection may be off, or none was ever made).
    None,
    /// The list could not be read: nothing is claimed either way.
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RestoreCheck {
    pub state: State,
    /// Local time of the newest restore point, "YYYY-MM-DD HH:MM:SS".
    pub newest: Option<String>,
    pub newest_description: Option<String>,
    /// Whole days since the newest one.
    pub age_days: Option<i64>,
    pub message: String,
    /// Whether the screen should offer "Create a restore point" first.
    pub offer_create: bool,
}

fn secs(local: &str) -> Option<i64> {
    // Local times are only ever compared with local times, so the zone letter is a stand-in.
    let t = local.trim().replacen(' ', "T", 1);
    parse_time(&format!("{t}Z"))
}

/// `points` are (created, description) with local "YYYY-MM-DD HH:MM:SS" times, `now` the same shape.
/// `None` for `points` means the list could not be read.
pub fn check(points: Option<&[(String, String)]>, now: &str) -> RestoreCheck {
    let Some(points) = points else {
        return RestoreCheck { state: State::Unknown, newest: None, newest_description: None, age_days: None, message: "Lathe could not read the restore points, so it cannot say whether one exists.".into(), offer_create: false };
    };
    let newest = points.iter().filter_map(|(t, d)| secs(t).map(|s| (s, t, d))).max_by_key(|(s, _, _)| *s);
    if newest.is_none() && !points.is_empty() {
        // Points exist but no date could be read: say that, never "none found".
        return RestoreCheck { state: State::Unknown, newest: None, newest_description: None, age_days: None, message: "Lathe could not read the dates of your restore points, so it cannot say how recent they are.".into(), offer_create: false };
    }
    let Some((s, t, d)) = newest else {
        return RestoreCheck { state: State::None, newest: None, newest_description: None, age_days: None, message: "No restore point was found. Make one before changing settings so you can go back.".into(), offer_create: true };
    };
    let Some(now_s) = secs(now) else {
        return RestoreCheck { state: State::Unknown, newest: Some(t.clone()), newest_description: Some(d.clone()), age_days: None, message: "Lathe could not tell how old the newest restore point is.".into(), offer_create: false };
    };
    let age = ((now_s - s) / 86_400).max(0);
    if age <= FRESH_DAYS {
        let when = if age == 0 { "today".to_string() } else if age == 1 { "1 day ago".to_string() } else { format!("{age} days ago") };
        RestoreCheck { state: State::Ready, newest: Some(t.clone()), newest_description: Some(d.clone()), age_days: Some(age), message: format!("Your newest restore point is from {when}."), offer_create: false }
    } else {
        RestoreCheck {
            state: State::Old,
            newest: Some(t.clone()),
            newest_description: Some(d.clone()),
            age_days: Some(age),
            message: format!("Your newest restore point is {age} days old. Make a new one before changing settings so you can go back."),
            offer_create: true,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(t: &str) -> (String, String) {
        (t.to_string(), "Test".to_string())
    }
    const NOW: &str = "2026-12-22 12:00:00";

    #[test]
    fn a_recent_point_is_ready_and_offers_nothing() {
        let r = check(Some(&[p("2026-12-20 09:00:00"), p("2026-11-01 09:00:00")]), NOW);
        assert_eq!((r.state, r.age_days, r.offer_create), (State::Ready, Some(2), false));
        assert_eq!(r.newest.as_deref(), Some("2026-12-20 09:00:00"));
        assert!(r.message.contains("2 days ago"));
    }

    #[test]
    fn the_newest_wins_whatever_the_order() {
        let r = check(Some(&[p("2026-10-01 09:00:00"), p("2026-12-22 08:00:00"), p("2026-11-01 09:00:00")]), NOW);
        assert_eq!((r.state, r.age_days), (State::Ready, Some(0)));
        assert!(r.message.contains("today"));
    }

    #[test]
    fn an_old_point_offers_a_new_one_and_says_its_age() {
        let r = check(Some(&[p("2026-11-01 09:00:00")]), NOW);
        assert_eq!((r.state, r.offer_create), (State::Old, true));
        assert_eq!(r.age_days, Some(51));
        assert!(r.message.contains("51 days old"));
    }

    #[test]
    fn fourteen_days_is_still_fresh_and_fifteen_is_not() {
        assert_eq!(check(Some(&[p("2026-12-08 12:00:00")]), NOW).state, State::Ready);
        assert_eq!(check(Some(&[p("2026-12-07 11:00:00")]), NOW).state, State::Old);
    }

    #[test]
    fn no_points_is_the_no_backup_yet_state_with_one_offer() {
        let r = check(Some(&[]), NOW);
        assert_eq!((r.state, r.offer_create, r.newest), (State::None, true, None));
        assert!(r.message.starts_with("No restore point was found"));
    }

    #[test]
    fn a_list_that_could_not_be_read_claims_nothing() {
        let r = check(None, NOW);
        assert_eq!((r.state, r.offer_create), (State::Unknown, false));
        assert!(!r.message.contains("No restore point was found"));
    }

    #[test]
    fn a_point_dated_in_the_future_is_age_zero_not_negative() {
        let r = check(Some(&[p("2026-12-23 12:00:00")]), NOW);
        assert_eq!(r.age_days, Some(0));
    }

    #[test]
    fn unreadable_dates_are_skipped_and_an_unreadable_now_is_unknown() {
        assert_eq!(check(Some(&[p("garbage")]), NOW).state, State::Unknown, "points exist, dates unreadable");
        let mixed = check(Some(&[p("garbage"), p("2026-12-20 09:00:00")]), NOW);
        assert_eq!(mixed.state, State::Ready);
        assert_eq!(check(Some(&[p("2026-12-20 09:00:00")]), "garbage").state, State::Unknown);
    }
}
