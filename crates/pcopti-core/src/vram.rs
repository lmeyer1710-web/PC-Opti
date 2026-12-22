//! How full the graphics card's own memory is, for the whole PC right now.
//!
//! This is the system-level number (all programs together), never one program's counter. It is shown as
//! information: when it is close to full, lowering texture quality may reduce stutter. It makes no claim
//! about frame rates and never suggests buying hardware. Evidence: PC Gamer's 8 GB against 16 GB tests,
//! where the difference depends on the game and its settings, and some games show none.

use serde::Serialize;

/// At or above this share used, the readout says "close to full".
pub const CLOSE_PERCENT: u32 = 90;
/// An adapter with less than this much dedicated memory is a built-in graphics chip, not a card.
const MIN_CARD_BYTES: u64 = 1 << 30;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VramView {
    /// "ok", "close" or "notMeasured".
    pub state: &'static str,
    pub used_mb: Option<u64>,
    pub total_mb: Option<u64>,
    pub percent: Option<u32>,
    pub note: String,
}

fn not_measured(why: &str) -> VramView {
    VramView { state: "notMeasured", used_mb: None, total_mb: None, percent: None, note: format!("Not measured: {why}") }
}

/// Reads the collector's text: lines "U <bytes>" (memory in use, one per adapter that reports it) and
/// "T <bytes>" (memory installed on an adapter). Anything else is ignored.
pub fn parse(text: &str) -> VramView {
    let mut used: Vec<u64> = Vec::new();
    let mut total: Vec<u64> = Vec::new();
    for l in text.lines() {
        let l = l.trim();
        let (tag, num) = match l.split_once(' ') {
            Some(p) => p,
            None => continue,
        };
        let Ok(n) = num.trim().parse::<u64>() else { continue };
        match tag {
            "U" => used.push(n),
            "T" => total.push(n),
            _ => {}
        }
    }
    let cards: Vec<u64> = total.into_iter().filter(|t| *t >= MIN_CARD_BYTES).collect();
    match (cards.as_slice(), used.is_empty()) {
        ([], _) => not_measured("Windows did not report how much memory the graphics card has"),
        ([_, _, ..], _) => not_measured("this PC has more than one graphics card, and Lathe cannot tell which one a game uses"),
        (_, true) => not_measured("Windows did not report how much graphics memory is in use"),
        ([card], false) => {
            // The card is the adapter with the most memory in use: built-in chips use little dedicated memory.
            let u = *used.iter().max().unwrap_or(&0);
            view(u, *card)
        }
    }
}

/// The view for known numbers. A use above the total is a bad reading and is not shown.
pub fn view(used_bytes: u64, total_bytes: u64) -> VramView {
    if total_bytes == 0 || used_bytes > total_bytes {
        return not_measured("the reading from Windows does not add up");
    }
    let mb = |b: u64| b / (1024 * 1024);
    let percent = (used_bytes * 100 / total_bytes) as u32;
    let close = percent >= CLOSE_PERCENT;
    let line = format!("Video memory: {} MB of {} MB in use.", mb(used_bytes), mb(total_bytes));
    VramView {
        state: if close { "close" } else { "ok" },
        used_mb: Some(mb(used_bytes)),
        total_mb: Some(mb(total_bytes)),
        percent: Some(percent),
        note: if close { format!("{line} Close to full: lowering texture quality may reduce stutter.") } else { line },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const GB: u64 = 1 << 30;

    #[test]
    fn plenty_free_is_ok_and_makes_no_promise() {
        let v = parse(&format!("U {}\nT {}\n", 2 * GB, 8 * GB));
        assert_eq!((v.state, v.percent), ("ok", Some(25)));
        assert_eq!(v.note, "Video memory: 2048 MB of 8192 MB in use.");
    }

    #[test]
    fn at_ninety_percent_it_says_close_to_full_with_the_texture_hint_only() {
        let v = parse(&format!("U {}\nT {}\n", 9 * GB, 10 * GB));
        assert_eq!(v.state, "close");
        assert!(v.note.ends_with("Close to full: lowering texture quality may reduce stutter."));
        let n = v.note.to_lowercase();
        for banned in ["fps", "frame", "buy", "upgrade", "more vram", "faster"] {
            assert!(!n.contains(banned), "{banned}");
        }
        assert_eq!(view(89 * GB / 10, 10 * GB).state, "ok");
    }

    #[test]
    fn the_card_is_told_from_the_built_in_chip() {
        let t = format!("U {}\nU {}\nT {}\nT {}\n", 6 * GB, GB / 8, 8 * GB, GB / 4);
        let v = parse(&t);
        assert_eq!((v.used_mb, v.total_mb), (Some(6144), Some(8192)));
    }

    #[test]
    fn two_cards_or_missing_numbers_are_not_measured_never_ok() {
        let two = parse(&format!("U {GB}\nT {}\nT {}\n", 8 * GB, 12 * GB));
        assert_eq!(two.state, "notMeasured");
        assert!(two.note.starts_with("Not measured:"));
        assert_eq!(parse("").state, "notMeasured");
        assert_eq!(parse(&format!("T {}\n", 8 * GB)).state, "notMeasured");
        assert_eq!(parse(&format!("U {GB}\n")).state, "notMeasured");
        assert_eq!(parse("U x\nT y\nnonsense").state, "notMeasured");
    }

    #[test]
    fn a_use_above_the_total_is_a_bad_reading() {
        assert_eq!(view(9 * GB, 8 * GB).state, "notMeasured");
        assert_eq!(view(1, 0).state, "notMeasured");
    }
}
