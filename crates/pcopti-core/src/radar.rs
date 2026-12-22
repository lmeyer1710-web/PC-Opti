//! The WiFi radar's brain: decides from a once-a-second signal reading whether something is moving near the PC.
//!
//! This is all it can do, and the screen says so: Windows gives one whole-dBm number per second for the connected
//! network. A person moving through the path between the PC and the router, or next to the antenna, makes that
//! number wobble more than it does in a quiet room. Sitting still looks like an empty room. It cannot tell who,
//! how many, or where.
//!
//! Nothing here reads the PC or the network. It is fed numbers, keeps the last 10 seconds, and never invents a
//! reading: when the radio gives nothing, the state is `Unavailable`, never "still".

use serde::Serialize;
use std::collections::VecDeque;

/// Seconds of signal the wobble is measured over.
const WINDOW: usize = 10;
/// Seconds spent measuring the quiet level after a start, a calibration or a change of network.
const LEARN: usize = 30;
/// Whole-dBm readings never wobble less than this, however calm the room, so the baseline never goes below it.
const BASELINE_FLOOR: f64 = 0.5;
/// Readings in a row that must be missing before the radar says it has no signal.
const MISSING_LIMIT: u32 = 3;
/// Calm seconds in a row before "moving" turns back to "still", so the pulse does not flicker.
const CALM_NEEDED: u32 = 6;
/// How many times the quiet wobble counts as movement, for sensitivity 1 (least) to 5 (most).
const FACTOR: [f64; 5] = [4.0, 3.0, 2.2, 1.7, 1.4];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum State {
    /// Measuring the quiet level. `Reading::learn_left` says how long.
    Learning,
    Still,
    Moving,
    /// No usable signal. Never shown as "still".
    Unavailable,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Reading {
    pub state: State,
    /// 0.0 (as calm as the quiet level) to 1.0 (well past the movement line). 0 while learning or unavailable.
    pub level: f64,
    /// Seconds of learning left, 0 when done.
    pub learn_left: u32,
}

pub struct Detector {
    window: VecDeque<i32>,
    /// Opaque id of the network link the readings come from; a change means the room's reference no longer holds.
    link: Option<u64>,
    seen: usize,
    learned: Vec<f64>,
    baseline: Option<f64>,
    sensitivity: u8,
    moving: bool,
    calm: u32,
    missing: u32,
}

impl Default for Detector {
    fn default() -> Self {
        Detector::new()
    }
}

fn spread(w: &VecDeque<i32>) -> f64 {
    let n = w.len() as f64;
    let mean = w.iter().map(|&x| x as f64).sum::<f64>() / n;
    (w.iter().map(|&x| (x as f64 - mean).powi(2)).sum::<f64>() / (n - 1.0)).sqrt()
}

impl Detector {
    pub fn new() -> Detector {
        Detector { window: VecDeque::new(), link: None, seen: 0, learned: vec![], baseline: None, sensitivity: 3, moving: false, calm: 0, missing: 0 }
    }

    /// 1 (least sensitive) to 5 (most). Anything else is clamped.
    pub fn set_sensitivity(&mut self, s: u8) {
        self.sensitivity = s.clamp(1, 5);
    }

    /// Forget the quiet level and measure it again. The person should leave the room or sit still while it runs.
    pub fn calibrate(&mut self) {
        self.window.clear();
        self.seen = 0;
        self.learned.clear();
        self.baseline = None;
        self.moving = false;
        self.calm = 0;
    }

    /// One reading per second: `Some((link, dbm))` for the connected network, `None` when it could not be read.
    pub fn push(&mut self, sample: Option<(u64, i32)>) -> Reading {
        let Some((link, dbm)) = sample else {
            self.missing += 1;
            if self.missing >= MISSING_LIMIT {
                self.calibrate();
                self.link = None;
                return Reading { state: State::Unavailable, level: 0.0, learn_left: 0 };
            }
            // One or two missing readings: keep the last state, add nothing.
            return self.current();
        };
        self.missing = 0;
        if self.link != Some(link) {
            // Another network or access point: the old quiet level means nothing here.
            self.calibrate();
            self.link = Some(link);
        }
        self.window.push_back(dbm);
        if self.window.len() > WINDOW {
            self.window.pop_front();
        }
        self.seen += 1;
        if self.baseline.is_none() {
            if self.window.len() == WINDOW {
                self.learned.push(spread(&self.window));
            }
            if self.seen >= LEARN {
                let mean = self.learned.iter().sum::<f64>() / self.learned.len().max(1) as f64;
                self.baseline = Some(mean.max(BASELINE_FLOOR));
            }
            return self.current();
        }
        let (enter, leave) = self.lines();
        let sd = spread(&self.window);
        if sd > enter {
            self.moving = true;
            self.calm = 0;
        } else if self.moving && sd < leave {
            self.calm += 1;
            if self.calm >= CALM_NEEDED {
                self.moving = false;
            }
        } else if self.moving {
            self.calm = 0;
        }
        self.current()
    }

    /// The wobble above which it counts as movement, and the one below which it counts as calm again.
    fn lines(&self) -> (f64, f64) {
        let base = self.baseline.unwrap_or(BASELINE_FLOOR);
        let k = FACTOR[self.sensitivity as usize - 1];
        (base * k + 0.4, base * k * 0.7 + 0.3)
    }

    fn current(&self) -> Reading {
        if self.link.is_none() {
            return Reading { state: State::Unavailable, level: 0.0, learn_left: 0 };
        }
        if self.baseline.is_none() {
            return Reading { state: State::Learning, level: 0.0, learn_left: LEARN.saturating_sub(self.seen) as u32 };
        }
        let (enter, _) = self.lines();
        let sd = if self.window.len() == WINDOW { spread(&self.window) } else { 0.0 };
        let level = (sd / enter / 1.5).clamp(0.0, 1.0);
        Reading { state: if self.moving { State::Moving } else { State::Still }, level, learn_left: 0 }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A steady signal with tiny alternating noise, as in a quiet room.
    fn quiet(i: usize) -> i32 {
        -50 + if i % 7 == 0 { 1 } else { 0 }
    }
    /// Swings of several dB, as when someone walks through the path.
    fn busy(i: usize) -> i32 {
        -50 + [0, -6, 3, -9, 1, -5, 4, -8][i % 8]
    }

    fn learned() -> Detector {
        let mut d = Detector::new();
        for i in 0..LEARN {
            d.push(Some((1, quiet(i))));
        }
        d
    }

    #[test]
    fn it_learns_first_and_says_how_long_is_left() {
        let mut d = Detector::new();
        let r = d.push(Some((1, -50)));
        assert_eq!((r.state, r.learn_left), (State::Learning, (LEARN - 1) as u32));
        for i in 1..LEARN {
            d.push(Some((1, quiet(i))));
        }
        assert_eq!(d.push(Some((1, -50))).state, State::Still);
    }

    #[test]
    fn a_quiet_room_stays_still_and_swings_make_it_moving() {
        let mut d = learned();
        for i in 0..60 {
            assert_eq!(d.push(Some((1, quiet(i)))).state, State::Still);
        }
        let mut moving = false;
        for i in 0..12 {
            moving |= d.push(Some((1, busy(i)))).state == State::Moving;
        }
        assert!(moving, "swings of several dB must count as movement");
    }

    #[test]
    fn moving_ends_only_after_a_run_of_calm_seconds() {
        let mut d = learned();
        for i in 0..12 {
            d.push(Some((1, busy(i))));
        }
        assert_eq!(d.push(Some((1, -50))).state, State::Moving, "one calm second must not end it");
        let mut left = 0;
        for i in 0..40 {
            if d.push(Some((1, quiet(i)))).state == State::Still {
                left = i;
                break;
            }
        }
        assert!(left > 0 && left <= 25, "it must settle within a window plus the calm run, took {left}");
    }

    #[test]
    fn missing_readings_are_never_shown_as_still() {
        let mut d = learned();
        assert_eq!(d.push(None).state, State::Still, "one missed second keeps the last state");
        d.push(None);
        let r = d.push(None);
        assert_eq!((r.state, r.level), (State::Unavailable, 0.0));
        // And it has to learn again afterwards.
        assert_eq!(d.push(Some((1, -50))).state, State::Learning);
    }

    #[test]
    fn a_new_network_or_access_point_starts_learning_again() {
        let mut d = learned();
        assert_eq!(d.push(Some((2, -70))).state, State::Learning);
    }

    #[test]
    fn calibrate_forgets_the_old_level() {
        let mut d = learned();
        d.calibrate();
        assert_eq!(d.push(Some((1, -50))).state, State::Learning);
    }

    #[test]
    fn higher_sensitivity_catches_smaller_wobble_than_lower() {
        let wobble = |i: usize| -50 + [0, -2, 1, -2, 0, -1, 1, -2][i % 8];
        let count = |s: u8| {
            let mut d = learned();
            d.set_sensitivity(s);
            (0..40).filter(|&i| d.push(Some((1, wobble(i)))).state == State::Moving).count()
        };
        assert!(count(5) > count(1), "{} vs {}", count(5), count(1));
        assert_eq!(count(1), 0, "least sensitive ignores a 2 dB wobble");
    }

    #[test]
    fn the_level_is_between_zero_and_one() {
        let mut d = learned();
        for i in 0..30 {
            let r = d.push(Some((1, busy(i))));
            assert!((0.0..=1.0).contains(&r.level));
        }
    }
}
