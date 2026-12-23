//! Fast Startup (Windows' "hybrid shutdown"), read-only. When it is on, Shut down saves a hibernation
//! file instead of ending Windows completely, so Restart is the way to get a full restart (after a
//! driver change, for example). This module only words what two registry values say; it never
//! changes a setting and makes no claim about speed.

use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum State {
    /// Fast Startup is on and hibernation is on, so Shut down is not a full restart.
    On,
    /// Fast Startup is off, or it is set on but hibernation is off so it cannot apply.
    Off,
    /// A value could not be read: nothing is claimed.
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FastStartup {
    pub state: State,
    pub message: String,
    /// What turning it off would involve, shown only when it is on. Lathe changes nothing.
    pub note: Option<String>,
}

/// `hiberboot` is `HiberbootEnabled` (Session Manager\Power), `hibernate` is `HibernateEnabled`
/// (Control\Power). `None` means the value was missing or unreadable.
pub fn build(hiberboot: Option<u32>, hibernate: Option<u32>) -> FastStartup {
    match (hiberboot, hibernate) {
        (Some(0), _) => FastStartup { state: State::Off, message: "Fast Startup is off, so Shut down ends Windows completely.".into(), note: None },
        (Some(_), Some(0)) => FastStartup { state: State::Off, message: "Fast Startup is set on, but hibernation is off, so it does not apply and Shut down ends Windows completely.".into(), note: None },
        (Some(_), Some(_)) => FastStartup {
            state: State::On,
            message: "Fast Startup is on, so Shut down is not a full restart. Use Restart after driver changes.".into(),
            note: Some("Turning it off is your choice in Windows' power settings. Turning hibernation off needs administrator rights and also removes hybrid sleep. Lathe does not change it.".into()),
        },
        _ => FastStartup { state: State::Unknown, message: "Lathe could not read the Fast Startup setting, so it cannot say whether Shut down is a full restart.".into(), note: None },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn on_when_both_are_on_and_it_says_to_use_restart() {
        let r = build(Some(1), Some(1));
        assert_eq!(r.state, State::On);
        assert!(r.message.contains("Use Restart after driver changes"));
        let note = r.note.unwrap();
        assert!(note.contains("administrator") && note.contains("hybrid sleep") && note.contains("does not change"));
    }

    #[test]
    fn off_when_the_setting_is_off_or_hibernation_is_off() {
        assert_eq!(build(Some(0), Some(1)).state, State::Off);
        assert_eq!(build(Some(0), None).state, State::Off, "off is off whatever hibernation says");
        let h = build(Some(1), Some(0));
        assert_eq!(h.state, State::Off);
        assert!(h.message.contains("hibernation is off") && h.note.is_none());
    }

    #[test]
    fn a_value_that_could_not_be_read_claims_nothing() {
        for (a, b) in [(None, None), (None, Some(1)), (Some(1), None)] {
            let r = build(a, b);
            assert_eq!(r.state, State::Unknown, "{a:?} {b:?}");
            assert!(r.note.is_none());
        }
    }

    #[test]
    fn no_speed_claim_and_no_automatic_change_in_any_wording() {
        for (a, b) in [(Some(1), Some(1)), (Some(0), Some(1)), (Some(1), Some(0)), (None, None)] {
            let r = build(a, b);
            let text = format!("{} {}", r.message, r.note.unwrap_or_default()).to_lowercase();
            for banned in ["faster", "speed", "boot time", "slower", "fps", "turned off for you", "disabled for you"] {
                assert!(!text.contains(banned), "{banned}");
            }
        }
    }
}
