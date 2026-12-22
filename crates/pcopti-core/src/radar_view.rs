//! What the radar screen is given: nearby networks with made-up names, the connected one, and the movement state.
//!
//! The Windows side hands over raw readings (`Raw`). Everything the screen shows is decided here, so it can be
//! tested without a radio. Names of networks and the hardware addresses of their access points never leave this
//! module: the screen gets `network-N` aliases, handed out in the order networks were first seen in this run.
//! The raw readings and aliases stay in memory only, and nothing from the radar goes into scan facts or to Claude.

use crate::radar::{Detector, State};
use serde::Serialize;
use std::collections::{HashMap, VecDeque};

/// At most this many nearby networks are shown.
const MAX_NEARBY: usize = 15;
/// Seconds of movement history kept for the strip under the radar.
const HISTORY: usize = 60;

/// One access point as Windows reports it. `bssid` is only a key for aliasing and for noticing a change of
/// access point; it is never sent to the screen.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RawAp {
    pub bssid: [u8; 6],
    pub dbm: i32,
    /// Centre frequency in kHz, as Windows gives it.
    pub freq_khz: u32,
}

/// What one look at the radio found.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Raw {
    Ok { connected: Option<RawAp>, nearby: Vec<RawAp> },
    /// No Wi-Fi adapter, or Wi-Fi is off.
    NoRadio,
    /// Windows refused to show networks to apps until the location setting allows it.
    NeedsLocation,
    Error(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub enum Band {
    #[serde(rename = "2.4")]
    G24,
    #[serde(rename = "5")]
    G5,
    #[serde(rename = "6")]
    G6,
}

/// 2.4, 5 or 6 GHz from the centre frequency in kHz. Anything else is not Wi-Fi we know.
pub fn band_of(freq_khz: u32) -> Option<Band> {
    match freq_khz {
        2_400_000..=2_500_000 => Some(Band::G24),
        4_900_000..=5_900_000 => Some(Band::G5),
        5_925_000..=7_125_000 => Some(Band::G6),
        _ => None,
    }
}

/// The channel number for a centre frequency in kHz.
pub fn channel_of(freq_khz: u32) -> Option<u32> {
    let mhz = freq_khz / 1000;
    Some(match band_of(freq_khz)? {
        Band::G24 if mhz == 2484 => 14,
        Band::G24 => (mhz.checked_sub(2407)?) / 5,
        Band::G5 => (mhz.checked_sub(5000)?) / 5,
        Band::G6 => (mhz.checked_sub(5950)?) / 5,
    })
}

/// Windows' own rule of thumb for turning dBm into a 0-100 "signal quality".
pub fn signal_pct(dbm: i32) -> u32 {
    (2 * (dbm + 100)).clamp(0, 100) as u32
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Blip {
    pub alias: String,
    pub signal: u32,
    pub band: Band,
    pub channel: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Link {
    pub alias: String,
    pub signal: u32,
    pub dbm: i32,
    pub band: Band,
    pub channel: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Movement {
    Learning,
    Still,
    Moving,
    Unavailable,
}

impl From<State> for Movement {
    fn from(s: State) -> Movement {
        match s {
            State::Learning => Movement::Learning,
            State::Still => Movement::Still,
            State::Moving => Movement::Moving,
            State::Unavailable => Movement::Unavailable,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "kebab-case")]
pub enum Status {
    Ok,
    NoRadio,
    NeedsLocation,
    Error,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub status: Status,
    /// A sentence for the screen when `status` is not ok. Fixed text, nothing from the PC.
    pub status_note: Option<String>,
    pub connected: Option<Link>,
    pub nearby: Vec<Blip>,
    pub movement: Movement,
    /// 0 to 1: how far past the quiet level the signal is wobbling.
    pub movement_level: f64,
    /// Seconds of calibrating left, 0 when done.
    pub learn_left: u32,
    /// Last 60 seconds, oldest first.
    pub movement_history: Vec<Movement>,
    pub sensitivity: u8,
    pub at: String,
}

pub struct Radar {
    detector: Detector,
    aliases: HashMap<[u8; 6], String>,
    history: VecDeque<Movement>,
    sensitivity: u8,
}

impl Default for Radar {
    fn default() -> Self {
        Radar::new()
    }
}

/// An opaque number for "this access point", so the detector notices a change of access point. FNV-1a.
fn link_id(bssid: &[u8; 6]) -> u64 {
    bssid.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, b| (h ^ *b as u64).wrapping_mul(0x0100_0000_01b3))
}

impl Radar {
    pub fn new() -> Radar {
        Radar { detector: Detector::new(), aliases: HashMap::new(), history: VecDeque::new(), sensitivity: 3 }
    }

    pub fn calibrate(&mut self) {
        self.detector.calibrate();
        self.history.clear();
    }

    pub fn set_sensitivity(&mut self, s: u8) {
        self.sensitivity = s.clamp(1, 5);
        self.detector.set_sensitivity(self.sensitivity);
    }

    fn alias(&mut self, bssid: &[u8; 6]) -> String {
        let n = self.aliases.len() + 1;
        self.aliases.entry(*bssid).or_insert_with(|| format!("network-{n}")).clone()
    }

    /// One look per second. `at` is the time as text, passed in so tests do not need a clock.
    pub fn update(&mut self, raw: Raw, at: &str) -> Snapshot {
        let (status, note, connected, nearby, sample) = match raw {
            Raw::Ok { connected, nearby } => {
                let link = connected.as_ref().and_then(|c| Some((c, band_of(c.freq_khz)?, channel_of(c.freq_khz)?)));
                let sample = link.as_ref().map(|(c, _, _)| (link_id(&c.bssid), c.dbm));
                let connected = link.map(|(c, band, channel)| Link { alias: self.alias(&c.bssid), signal: signal_pct(c.dbm), dbm: c.dbm, band, channel });
                let own = connected.as_ref().and_then(|_| self.aliases.iter().find(|(_, a)| Some(*a) == connected.as_ref().map(|c| &c.alias)).map(|(b, _)| *b));
                let mut aps: Vec<&RawAp> = nearby.iter().filter(|a| Some(a.bssid) != own).collect();
                aps.sort_by(|a, b| b.dbm.cmp(&a.dbm).then(a.bssid.cmp(&b.bssid)));
                let mut blips = Vec::new();
                for ap in aps.into_iter().take(MAX_NEARBY) {
                    if let (Some(band), Some(channel)) = (band_of(ap.freq_khz), channel_of(ap.freq_khz)) {
                        blips.push(Blip { alias: self.alias(&ap.bssid), signal: signal_pct(ap.dbm), band, channel });
                    }
                }
                (Status::Ok, None, connected, blips, sample)
            }
            Raw::NoRadio => (Status::NoRadio, Some("No Wi-Fi adapter was found, or Wi-Fi is turned off.".to_string()), None, vec![], None),
            Raw::NeedsLocation => (
                Status::NeedsLocation,
                Some("Windows only lets apps see nearby networks when location access is on. Turn it on in Windows Settings > Privacy & security > Location, including \"Let desktop apps access your location\". Nothing is shown until then.".to_string()),
                None,
                vec![],
                None,
            ),
            Raw::Error(_) => (Status::Error, Some("Windows could not be asked about Wi-Fi just now. The radar will try again.".to_string()), None, vec![], None),
        };
        let r = self.detector.push(sample);
        let movement = Movement::from(r.state);
        self.history.push_back(movement);
        while self.history.len() > HISTORY {
            self.history.pop_front();
        }
        Snapshot {
            status,
            status_note: note,
            connected,
            nearby,
            movement,
            movement_level: r.level,
            learn_left: r.learn_left,
            movement_history: self.history.iter().copied().collect(),
            sensitivity: self.sensitivity,
            at: at.to_string(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ap(n: u8, dbm: i32, khz: u32) -> RawAp {
        RawAp { bssid: [0, 0, 0, 0, 0, n], dbm, freq_khz: khz }
    }
    fn ok(connected: Option<RawAp>, nearby: Vec<RawAp>) -> Raw {
        Raw::Ok { connected, nearby }
    }

    #[test]
    fn bands_and_channels_come_from_the_frequency() {
        assert_eq!((band_of(2_412_000), channel_of(2_412_000)), (Some(Band::G24), Some(1)));
        assert_eq!(channel_of(2_462_000), Some(11));
        assert_eq!(channel_of(2_484_000), Some(14));
        assert_eq!((band_of(5_180_000), channel_of(5_180_000)), (Some(Band::G5), Some(36)));
        assert_eq!((band_of(5_955_000), channel_of(5_955_000)), (Some(Band::G6), Some(1)));
        assert_eq!(band_of(900_000), None);
        assert_eq!(channel_of(0), None);
    }

    #[test]
    fn signal_follows_windows_rule_of_thumb_and_stays_in_range() {
        assert_eq!((signal_pct(-50), signal_pct(-70), signal_pct(-100), signal_pct(-30), signal_pct(-120)), (100, 60, 0, 100, 0));
    }

    #[test]
    fn the_screen_gets_aliases_never_addresses_and_they_stay_stable() {
        let mut r = Radar::new();
        let first = r.update(ok(Some(ap(1, -50, 5_180_000)), vec![ap(1, -50, 5_180_000), ap(2, -60, 2_437_000), ap(3, -80, 2_412_000)]), "t0");
        assert_eq!(first.connected.as_ref().unwrap().alias, "network-1");
        assert_eq!(first.nearby.iter().map(|b| b.alias.as_str()).collect::<Vec<_>>(), ["network-2", "network-3"], "the connected one is not repeated");
        let again = r.update(ok(Some(ap(1, -52, 5_180_000)), vec![ap(3, -79, 2_412_000), ap(2, -61, 2_437_000), ap(4, -90, 2_412_000)]), "t1");
        assert_eq!(again.nearby.iter().map(|b| b.alias.as_str()).collect::<Vec<_>>(), ["network-2", "network-3", "network-4"]);
        let json = serde_json::to_string(&again).unwrap();
        assert!(!json.contains("bssid") && !json.contains("ssid"), "{json}");
    }

    #[test]
    fn at_most_fifteen_nearby_strongest_first() {
        let mut r = Radar::new();
        let many: Vec<RawAp> = (1..=30).map(|n| ap(n, -40 - n as i32, 2_437_000)).collect();
        let s = r.update(ok(None, many), "t");
        assert_eq!(s.nearby.len(), 15);
        assert!(s.nearby.windows(2).all(|w| w[0].signal >= w[1].signal));
    }

    #[test]
    fn a_failed_look_is_unavailable_with_a_reason_and_never_still() {
        for raw in [Raw::NoRadio, Raw::NeedsLocation, Raw::Error("x".into())] {
            let mut r = Radar::new();
            let mut last = None;
            for _ in 0..5 {
                last = Some(r.update(raw.clone(), "t"));
            }
            let s = last.unwrap();
            assert_eq!(s.movement, Movement::Unavailable);
            assert!(s.status_note.is_some() && s.connected.is_none() && s.nearby.is_empty());
        }
        let mut r = Radar::new();
        let s = r.update(Raw::NeedsLocation, "t");
        assert!(s.status_note.unwrap().contains("location"));
        assert_eq!(s.status, Status::NeedsLocation);
    }

    #[test]
    fn history_keeps_the_last_sixty_seconds() {
        let mut r = Radar::new();
        let mut s = r.update(Raw::NoRadio, "t");
        for _ in 0..100 {
            s = r.update(Raw::NoRadio, "t");
        }
        assert_eq!(s.movement_history.len(), 60);
    }

    #[test]
    fn movement_is_found_from_the_connected_signal_only() {
        let mut r = Radar::new();
        for i in 0..40 {
            let s = r.update(ok(Some(ap(1, -50 + if i % 9 == 0 { 1 } else { 0 }, 5_180_000)), vec![]), "t");
            if i >= 35 {
                assert_eq!(s.movement, Movement::Still);
            }
        }
        let mut moving = false;
        for i in 0..12 {
            let swing = [0, -7, 3, -9, 1, -6][i % 6];
            moving |= r.update(ok(Some(ap(1, -50 + swing, 5_180_000)), vec![]), "t").movement == Movement::Moving;
        }
        assert!(moving);
        // Swings in nearby networks alone must not count: only the PC's own link is measured.
        let mut r = Radar::new();
        for i in 0..60 {
            let swing = [0, -7, 3, -9, 1, -6][i % 6];
            let s = r.update(ok(Some(ap(1, -50, 5_180_000)), vec![ap(2, -60 + swing, 2_437_000)]), "t");
            assert_ne!(s.movement, Movement::Moving);
        }
    }

    #[test]
    fn calibrating_clears_history_and_starts_learning() {
        let mut r = Radar::new();
        for _ in 0..40 {
            r.update(ok(Some(ap(1, -50, 5_180_000)), vec![]), "t");
        }
        r.calibrate();
        let s = r.update(ok(Some(ap(1, -50, 5_180_000)), vec![]), "t");
        assert_eq!((s.movement, s.movement_history.len()), (Movement::Learning, 1));
    }
}
