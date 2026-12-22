//! Boot time over the last boots, from Windows' own boot performance events (event 100 of
//! Microsoft-Windows-Diagnostics-Performance). Read-only: this module only works on the numbers it
//! is given. It states what the numbers did (longer lately, steady, too few) and never names a
//! cause, a fix, or a speed to expect.

use serde::{Deserialize, Serialize};
use serde_json::Value;

/// Boots needed before any trend is shown.
pub const MIN_BOOTS: usize = 8;
/// The newest boots compared against the ones before them.
const RECENT: usize = 5;
/// A trend needs the recent middle value to be at least this much longer than the earlier one...
const RATIO: f64 = 1.5;
/// ...and longer by at least this many milliseconds.
const MIN_GAP_MS: u64 = 10_000;
/// How many boots the chart gets.
const CHART: usize = 30;

/// One boot, as Windows logged it. Milliseconds.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Boot {
    /// When the event was logged, unix seconds.
    pub t: u64,
    /// Total boot time (BootTime = MainPathBootTime + BootPostBootTime).
    pub boot_ms: u64,
    /// Logo to desktop or sign-in screen, if logged.
    pub main_path_ms: Option<u64>,
    /// Sign-in or desktop until the PC is usable, if logged.
    pub post_boot_ms: Option<u64>,
    /// Windows' own "this boot was slower than usual" flag (BootIsDegradation), if logged.
    pub flagged_by_windows: Option<bool>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Trend {
    /// Fewer than `MIN_BOOTS` boots logged: nothing is said.
    TooFew,
    Steady,
    /// The recent boots are clearly longer than the ones before.
    Longer,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BootView {
    pub boots: usize,
    pub trend: Trend,
    /// Middle value of the newest boots and of the ones before them, in ms (None when too few).
    pub recent_ms: Option<u64>,
    pub earlier_ms: Option<u64>,
    /// How many of the newest ten boots Windows itself flagged as slower than usual.
    pub flagged_by_windows: usize,
    /// Newest last.
    pub chart: Vec<Boot>,
    /// One plain sentence for the screen, or None when there is nothing to say.
    pub sentence: Option<String>,
    /// Where to look next. Pointing, not blaming.
    pub see: Option<String>,
}

fn median(v: &mut [u64]) -> u64 {
    v.sort_unstable();
    let n = v.len();
    if n % 2 == 1 { v[n / 2] } else { (v[n / 2 - 1] + v[n / 2]) / 2 }
}

fn secs(ms: u64) -> String {
    format!("{} seconds", (ms as f64 / 1000.0).round() as u64)
}

/// `boots` in any order.
pub fn build(mut boots: Vec<Boot>) -> BootView {
    boots.sort_by_key(|b| b.t);
    boots.dedup_by_key(|b| b.t);
    let n = boots.len();
    let flagged = boots.iter().rev().take(10).filter(|b| b.flagged_by_windows == Some(true)).count();
    let chart: Vec<Boot> = boots.iter().rev().take(CHART).rev().cloned().collect();
    if n < MIN_BOOTS {
        return BootView { boots: n, trend: Trend::TooFew, recent_ms: None, earlier_ms: None, flagged_by_windows: flagged, chart, sentence: None, see: None };
    }
    let mut recent: Vec<u64> = boots[n - RECENT..].iter().map(|b| b.boot_ms).collect();
    // Up to the ten boots before those.
    let from = (n - RECENT).saturating_sub(10);
    let mut earlier: Vec<u64> = boots[from..n - RECENT].iter().map(|b| b.boot_ms).collect();
    let (r, e) = (median(&mut recent), median(&mut earlier));
    let longer = r as f64 >= e as f64 * RATIO && r.saturating_sub(e) >= MIN_GAP_MS;
    let (trend, sentence, see) = if longer {
        (
            Trend::Longer,
            Some(format!("Starting Windows has been taking longer lately: about {} over the last {RECENT} starts, against about {} before that.", secs(r), secs(e))),
            Some("Startup items lists what starts with Windows. Lathe does not know which of them, if any, is the reason.".to_string()),
        )
    } else {
        (Trend::Steady, None, None)
    };
    BootView { boots: n, trend, recent_ms: Some(r), earlier_ms: Some(e), flagged_by_windows: flagged, chart, sentence, see }
}

fn num(v: &Value) -> Option<u64> {
    match v {
        Value::Number(n) => n.as_u64(),
        Value::String(s) => s.trim().parse().ok(),
        _ => None,
    }
}

/// Reads the reader's JSON: an object or an array of `{t, boot, main, post, deg}`. A row without a
/// time or a boot time is skipped, never guessed.
pub fn parse(json: &str) -> Result<Vec<Boot>, String> {
    let v: Value = serde_json::from_str(json.trim()).map_err(|e| format!("The boot events could not be read ({e})."))?;
    let rows: Vec<&Value> = match &v {
        Value::Array(a) => a.iter().collect(),
        Value::Object(_) => vec![&v],
        Value::Null => vec![],
        _ => return Err("The boot events were not in the expected form.".into()),
    };
    Ok(rows
        .into_iter()
        .filter_map(|r| {
            let boot_ms = r.get("boot").and_then(num).filter(|ms| *ms > 0)?;
            Some(Boot {
                t: r.get("t").and_then(num)?,
                boot_ms,
                main_path_ms: r.get("main").and_then(num),
                post_boot_ms: r.get("post").and_then(num),
                flagged_by_windows: r.get("deg").and_then(|d| match d {
                    Value::Bool(b) => Some(*b),
                    Value::String(s) => match s.to_ascii_lowercase().as_str() {
                        "true" | "1" => Some(true),
                        "false" | "0" => Some(false),
                        _ => None,
                    },
                    Value::Number(n) => n.as_u64().map(|x| x != 0),
                    _ => None,
                }),
            })
        })
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn boots(secs_list: &[u64]) -> Vec<Boot> {
        secs_list.iter().enumerate().map(|(i, s)| Boot { t: 1_000_000 + i as u64 * 86_400, boot_ms: s * 1000, main_path_ms: None, post_boot_ms: None, flagged_by_windows: Some(false) }).collect()
    }

    #[test]
    fn rising_boot_times_are_reported_in_plain_words() {
        let v = build(boots(&[22, 24, 23, 25, 22, 23, 24, 23, 45, 52, 48, 55, 50]));
        assert_eq!(v.trend, Trend::Longer);
        assert_eq!((v.recent_ms, v.earlier_ms), (Some(50_000), Some(23_000)));
        let s = v.sentence.unwrap();
        assert!(s.contains("about 50 seconds") && s.contains("about 23 seconds"), "{s}");
        assert!(v.see.unwrap().contains("Startup items"));
    }

    #[test]
    fn steady_boots_say_nothing() {
        let v = build(boots(&[30, 28, 33, 29, 31, 30, 34, 29, 31, 32]));
        assert_eq!(v.trend, Trend::Steady);
        assert!(v.sentence.is_none() && v.see.is_none());
    }

    #[test]
    fn too_few_boots_show_no_trend() {
        let v = build(boots(&[20, 21, 22, 60, 70, 80, 90]));
        assert_eq!(v.trend, Trend::TooFew);
        assert!(v.sentence.is_none() && v.recent_ms.is_none());
        assert_eq!(v.chart.len(), 7);
    }

    #[test]
    fn a_small_rise_is_not_a_trend_even_when_the_ratio_is_big() {
        // 4 s to 8 s is double, but only 4 seconds longer.
        let v = build(boots(&[4, 4, 4, 4, 4, 4, 4, 4, 8, 8, 8, 8, 8]));
        assert_eq!(v.trend, Trend::Steady);
    }

    #[test]
    fn a_fast_boot_after_slow_ones_is_not_flagged() {
        let v = build(boots(&[60, 62, 61, 63, 60, 61, 62, 61, 25, 24, 26, 25, 24]));
        assert_eq!(v.trend, Trend::Steady);
    }

    #[test]
    fn windows_own_flag_is_counted_over_the_newest_ten() {
        let mut b = boots(&[30; 14]);
        for i in [2, 11, 12] {
            b[i].flagged_by_windows = Some(true);
        }
        let v = build(b);
        assert_eq!(v.flagged_by_windows, 2, "the one among the oldest four is outside the newest ten");
    }

    #[test]
    fn the_wording_names_no_cause_and_promises_nothing() {
        let v = build(boots(&[22, 24, 23, 25, 22, 23, 24, 23, 45, 52, 48, 55, 50]));
        let text = format!("{} {}", v.sentence.unwrap(), v.see.unwrap()).to_lowercase();
        for banned in ["because", "caused", "fix", "faster", "slow", "fps", "disable", "remove"] {
            assert!(!text.contains(banned), "{banned}");
        }
    }

    #[test]
    fn the_chart_keeps_the_newest_thirty_and_input_order_does_not_matter() {
        let mut b = boots(&vec![30; 40]);
        b.reverse();
        let v = build(b);
        assert_eq!(v.chart.len(), 30);
        assert!(v.chart.windows(2).all(|w| w[0].t < w[1].t));
        assert_eq!(v.boots, 40);
    }

    #[test]
    fn the_reader_output_parses_as_an_array_or_a_single_object_and_skips_bad_rows() {
        let many = r#"[{"t":100,"boot":"34857","main":"12657","post":"22200","deg":"False"},{"t":200,"boot":null},{"t":300,"boot":40000,"deg":true},{"boot":5}]"#;
        let b = parse(many).unwrap();
        assert_eq!(b.len(), 2);
        assert_eq!((b[0].boot_ms, b[0].main_path_ms, b[0].post_boot_ms, b[0].flagged_by_windows), (34857, Some(12657), Some(22200), Some(false)));
        assert_eq!(b[1].flagged_by_windows, Some(true));
        let one = r#"{"t":100,"boot":"30000","deg":"0"}"#;
        assert_eq!(parse(one).unwrap().len(), 1);
        assert!(parse("[]").unwrap().is_empty());
        assert!(parse("not json").is_err());
    }
}
