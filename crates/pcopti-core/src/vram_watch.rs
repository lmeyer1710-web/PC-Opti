//! Graphics memory over time, for the whole PC: did the amount in use keep climbing?
//!
//! It keeps a short history of the system-level number (the same one `vram` reads), never one program's counter,
//! which is known to mislead. It cannot say which program holds the memory, and it cannot say that memory climbing
//! is a fault: a game loading levels, a browser tab or a video editor fills graphics memory on purpose, and looks
//! the same. There is no data here on how common real leaks are, so the wording is "rose", never "leak".
//! Samples hold only a time and two numbers.

use serde::{Deserialize, Serialize};

/// Samples kept (about a week at one every five minutes); the oldest are dropped.
pub const MAX_SAMPLES: usize = 2016;
/// Fewest samples before anything is said.
pub const MIN_SAMPLES: usize = 12;
/// Shortest time the samples must cover, in seconds.
pub const MIN_SPAN_SECS: i64 = 2 * 3600;
/// Only the last day is looked at.
pub const WINDOW_SECS: i64 = 24 * 3600;
/// A rise needs at least this many MB and at least this share of the card's memory.
pub const MIN_RISE_MB: u64 = 256;
pub const MIN_RISE_PERCENT: u64 = 5;
/// At most this share of steps may go down for the line to count as a steady climb.
pub const MAX_DOWN_PERCENT: usize = 20;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Sample {
    /// Unix seconds.
    pub at: i64,
    pub used_mb: u64,
    pub total_mb: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WatchView {
    /// "notEnough", "steady" or "rising".
    pub state: &'static str,
    pub samples: usize,
    pub hours: Option<u32>,
    pub from_mb: Option<u64>,
    pub to_mb: Option<u64>,
    pub note: String,
}

/// Adds one sample, keeping the list in time order and at most `MAX_SAMPLES` long. A sample that is not newer than
/// the last one, or reports no card memory, is ignored.
pub fn add(list: &mut Vec<Sample>, s: Sample) {
    if s.total_mb == 0 || list.last().is_some_and(|l| s.at <= l.at) {
        return;
    }
    list.push(s);
    if list.len() > MAX_SAMPLES {
        let drop = list.len() - MAX_SAMPLES;
        list.drain(..drop);
    }
}

fn median3(v: &[Sample]) -> u64 {
    let mut m: Vec<u64> = v.iter().map(|s| s.used_mb).collect();
    m.sort_unstable();
    m[m.len() / 2]
}

/// Says whether graphics memory in use has climbed steadily over the last day.
pub fn summary(list: &[Sample], now: i64) -> WatchView {
    let recent: Vec<Sample> = list.iter().copied().filter(|s| s.at <= now && now - s.at <= WINDOW_SECS).collect();
    let (Some(first), Some(last)) = (recent.first(), recent.last()) else {
        return not_enough(recent.len(), "No readings from the last day yet.");
    };
    let span = last.at - first.at;
    if recent.len() < MIN_SAMPLES || span < MIN_SPAN_SECS {
        return not_enough(recent.len(), "Not enough readings yet: it needs at least two hours of them to say anything.");
    }
    let start = median3(&recent[..3]);
    let end = median3(&recent[recent.len() - 3..]);
    let total = recent.last().map_or(0, |s| s.total_mb);
    let down = recent.windows(2).filter(|w| w[1].used_mb < w[0].used_mb).count();
    let steps = recent.len() - 1;
    let rise = end.saturating_sub(start);
    let big = rise >= MIN_RISE_MB && rise * 100 >= total * MIN_RISE_PERCENT;
    let steady_climb = down * 100 <= steps * MAX_DOWN_PERCENT;
    let hours = (span / 3600) as u32;
    if big && steady_climb {
        WatchView {
            state: "rising",
            samples: recent.len(),
            hours: Some(hours),
            from_mb: Some(start),
            to_mb: Some(end),
            note: format!(
                "Graphics memory in use rose from about {start} MB to about {end} MB over {hours} hours. This is for the whole PC: Lathe cannot tell which program holds it, and a game, a browser or a video editor filling it on purpose looks the same. Closing programs and watching whether it falls shows which one."
            ),
        }
    } else {
        WatchView {
            state: "steady",
            samples: recent.len(),
            hours: Some(hours),
            from_mb: Some(start),
            to_mb: Some(end),
            note: format!("Graphics memory in use did not climb steadily over the last {hours} hours (about {start} MB at the start, about {end} MB now)."),
        }
    }
}

fn not_enough(n: usize, why: &str) -> WatchView {
    WatchView { state: "notEnough", samples: n, hours: None, from_mb: None, to_mb: None, note: why.to_string() }
}

/// Reads a saved list; a missing or damaged file is an empty list, never an error.
pub fn parse(text: &str) -> Vec<Sample> {
    serde_json::from_str(text).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: i64 = 1_800_000_000;

    fn ramp(n: i64, from: u64, per_step: i64, total: u64) -> Vec<Sample> {
        (0..n).map(|i| Sample { at: NOW - (n - 1 - i) * 600, used_mb: (from as i64 + per_step * i) as u64, total_mb: total }).collect()
    }

    #[test]
    fn too_few_or_too_short_says_nothing() {
        assert_eq!(summary(&[], NOW).state, "notEnough");
        assert_eq!(summary(&ramp(5, 1000, 100, 8192), NOW).state, "notEnough");
        // twelve readings a minute apart cover only eleven minutes
        let short: Vec<Sample> = (0..12).map(|i| Sample { at: NOW - (11 - i) * 60, used_mb: 1000 + 100 * i as u64, total_mb: 8192 }).collect();
        assert_eq!(summary(&short, NOW).state, "notEnough");
    }

    #[test]
    fn a_steady_climb_is_rising_and_says_it_cannot_name_the_program() {
        let v = summary(&ramp(24, 2000, 60, 8192), NOW);
        assert_eq!(v.state, "rising");
        assert!(v.note.contains("cannot tell which program"), "{}", v.note);
        assert!(!v.note.to_lowercase().contains("leak"), "{}", v.note);
        assert!(v.to_mb > v.from_mb);
    }

    #[test]
    fn a_small_rise_a_flat_line_and_a_sawtooth_are_steady() {
        assert_eq!(summary(&ramp(24, 2000, 5, 8192), NOW).state, "steady", "small rise");
        assert_eq!(summary(&ramp(24, 2000, 0, 8192), NOW).state, "steady", "flat");
        let saw: Vec<Sample> = (0..24).map(|i| Sample { at: NOW - (23 - i) * 600, used_mb: if i % 2 == 0 { 1000 } else { 3000 }, total_mb: 8192 }).collect();
        assert_eq!(summary(&saw, NOW).state, "steady", "up and down");
    }

    #[test]
    fn a_rise_that_is_small_for_a_big_card_is_not_reported() {
        // 300 MB on a 16 GB card is under 5 percent.
        assert_eq!(summary(&ramp(24, 2000, 14, 16384), NOW).state, "steady");
    }

    #[test]
    fn readings_older_than_a_day_are_not_used() {
        let old: Vec<Sample> = ramp(24, 2000, 60, 8192).into_iter().map(|s| Sample { at: s.at - 3 * 86_400, ..s }).collect();
        assert_eq!(summary(&old, NOW).state, "notEnough");
    }

    #[test]
    fn add_keeps_order_caps_length_and_ignores_bad_samples() {
        let mut l = Vec::new();
        add(&mut l, Sample { at: 100, used_mb: 1, total_mb: 8 });
        add(&mut l, Sample { at: 100, used_mb: 2, total_mb: 8 });
        add(&mut l, Sample { at: 50, used_mb: 3, total_mb: 8 });
        add(&mut l, Sample { at: 200, used_mb: 4, total_mb: 0 });
        assert_eq!(l.len(), 1);
        for i in 0..(MAX_SAMPLES as i64 + 10) {
            add(&mut l, Sample { at: 1000 + i, used_mb: 1, total_mb: 8 });
        }
        assert_eq!(l.len(), MAX_SAMPLES);
        assert!(l.windows(2).all(|w| w[0].at < w[1].at));
    }

    #[test]
    fn a_damaged_file_is_an_empty_list() {
        assert!(parse("not json").is_empty());
        assert!(parse("").is_empty());
        assert_eq!(parse(r#"[{"at":1,"usedMb":2,"totalMb":3}]"#).len(), 1);
    }
}
