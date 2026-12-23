//! Network quality log: is it the router or the internet?
//!
//! A probe every few seconds to two places only: the PC's own gateway (the router) and one
//! fixed outside address. Each probe is a number of milliseconds, a loss, or "skipped"
//! (no gateway, probing paused). A sample holds nothing else: no network name, no address,
//! no adapter, nothing that says whose connection it was. That keeps the log safe to
//! include in a support report and means nothing here can leak a name.
//!
//! This module is the logic only: summaries, outages and the wording. Sending the probes
//! is `pcopti-win`'s job (a later PR), so everything here is tested without a network.

use serde::{Deserialize, Serialize};

/// What one probe found.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(tag = "r", content = "ms", rename_all = "kebab-case")]
pub enum Probe {
    /// Answered after this many milliseconds.
    Reply(u16),
    /// No answer in time.
    Lost,
    /// Not tried: no gateway, or probing paused. Counts as neither a reply nor a loss.
    Skipped,
}

/// Two probes taken at the same moment. `t` is Unix seconds.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq)]
pub struct Sample {
    pub t: u64,
    pub router: Probe,
    pub internet: Probe,
}

/// The newest samples, bounded so the file stays small (20 000 samples is about 1 MB of JSON;
/// every 10 s that is two days).
pub const MAX_SAMPLES: usize = 20_000;

#[derive(Serialize, Deserialize, Default, Debug)]
pub struct Log {
    /// Oldest first.
    pub samples: Vec<Sample>,
}

impl Log {
    /// Adds a sample in time order and drops the oldest when full. Nothing is thrown away because
    /// the clock moved: a sample stamped in the future (a wrong date at boot) stays where it sorts
    /// and `summarize_to` ignores anything later than now, so readings taken after the clock was
    /// corrected are kept.
    pub fn push(&mut self, s: Sample) {
        let at = self.samples.partition_point(|x| x.t <= s.t);
        self.samples.insert(at, s);
        if self.samples.len() > MAX_SAMPLES {
            let extra = self.samples.len() - MAX_SAMPLES;
            self.samples.drain(..extra);
        }
    }
    /// Only a missing file is an empty log; a damaged one is an error, so saving never overwrites it.
    pub fn try_load(path: &std::path::Path) -> Result<Log, String> {
        match std::fs::read_to_string(path) {
            Ok(s) => serde_json::from_str(&s).map_err(|e| format!("The network log could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Log::default()),
            Err(e) => Err(format!("The network log could not be read ({e}); it was left as it is")),
        }
    }
    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
    }
}

/// Which of the two targets.
#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum Target {
    Router,
    Internet,
}

fn probe(s: &Sample, t: Target) -> Probe {
    match t {
        Target::Router => s.router,
        Target::Internet => s.internet,
    }
}

/// How one target did over a stretch of samples.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Stats {
    /// Probes actually sent (skipped ones are not counted).
    pub sent: u32,
    pub lost: u32,
    /// Percent of sent probes that got no answer, one decimal. 0 when nothing was sent.
    pub loss_percent: f64,
    pub median_ms: Option<u32>,
    pub p95_ms: Option<u32>,
    pub worst_ms: Option<u32>,
    /// Average change in delay from one answer to the next (milliseconds, one decimal).
    pub jitter_ms: Option<f64>,
}

fn round1(x: f64) -> f64 {
    (x * 10.0).round() / 10.0
}

/// Statistics for one target over `samples`.
pub fn stats(samples: &[Sample], target: Target) -> Stats {
    let mut sent = 0u32;
    let mut lost = 0u32;
    let mut ms: Vec<u32> = Vec::new();
    let mut in_order: Vec<u32> = Vec::new();
    for s in samples {
        match probe(s, target) {
            Probe::Reply(m) => {
                sent += 1;
                ms.push(m as u32);
                in_order.push(m as u32);
            }
            Probe::Lost => {
                sent += 1;
                lost += 1;
            }
            Probe::Skipped => {}
        }
    }
    ms.sort_unstable();
    let pick = |q: f64| -> Option<u32> {
        if ms.is_empty() {
            None
        } else {
            // Nearest rank.
            let rank = ((q * ms.len() as f64).ceil() as usize).clamp(1, ms.len());
            Some(ms[rank - 1])
        }
    };
    let jitter_ms = if in_order.len() < 2 {
        None
    } else {
        let total: u32 = in_order.windows(2).map(|w| w[0].abs_diff(w[1])).sum();
        Some(round1(total as f64 / (in_order.len() - 1) as f64))
    };
    Stats {
        sent,
        lost,
        loss_percent: if sent == 0 { 0.0 } else { round1(lost as f64 * 100.0 / sent as f64) },
        median_ms: pick(0.5),
        p95_ms: pick(0.95),
        worst_ms: ms.last().copied(),
        jitter_ms,
    }
}

/// A run of lost probes to one target: at least `MIN_OUTAGE` in a row.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Outage {
    pub target: Target,
    pub start: u64,
    pub end: u64,
    pub probes: u32,
    /// Whether the other target still answered at some point during the outage.
    pub other_answered: bool,
}

/// Fewer than this many lost probes in a row is a hiccup (counted in the loss figure), not an outage.
pub const MIN_OUTAGE: u32 = 3;

/// Every outage in `samples`. Skipped probes neither start nor end one.
///
/// A run of lost router probes while the internet probe answered is not an outage: many routers ignore or
/// rate-limit pings while the connection works. Those runs are listed by `router_quiet` instead, and never counted.
pub fn outages(samples: &[Sample]) -> Vec<Outage> {
    let mut v = runs(samples);
    v.retain(|o| !is_router_quiet(o));
    v
}

fn is_router_quiet(o: &Outage) -> bool {
    o.target == Target::Router && o.other_answered
}

/// Runs where the router did not answer but the internet did: probably a router that ignores pings.
pub fn router_quiet(samples: &[Sample]) -> Vec<Outage> {
    let mut v = runs(samples);
    v.retain(is_router_quiet);
    v
}

fn runs(samples: &[Sample]) -> Vec<Outage> {
    let mut out = Vec::new();
    for target in [Target::Router, Target::Internet] {
        let other = if target == Target::Router { Target::Internet } else { Target::Router };
        let mut run: Vec<&Sample> = Vec::new();
        let close = |run: &mut Vec<&Sample>, out: &mut Vec<Outage>| {
            if run.len() as u32 >= MIN_OUTAGE {
                out.push(Outage {
                    target,
                    start: run[0].t,
                    end: run[run.len() - 1].t,
                    probes: run.len() as u32,
                    other_answered: run.iter().any(|s| matches!(probe(s, other), Probe::Reply(_))),
                });
            }
            run.clear();
        };
        for s in samples {
            match probe(s, target) {
                Probe::Lost => run.push(s),
                Probe::Reply(_) => close(&mut run, &mut out),
                Probe::Skipped => {}
            }
        }
        close(&mut run, &mut out);
    }
    out.sort_by_key(|o| (o.start, o.target == Target::Internet));
    out
}

/// Where the trouble seems to be, in words that say "points to", not "is".
pub fn where_text(o: &Outage) -> &'static str {
    match (o.target, o.other_answered) {
        (Target::Internet, true) => "The router answered while the internet did not. That points past your router: your provider or the line.",
        (Target::Internet, false) => "Neither the router nor the internet answered, so this PC probably lost its connection to the router.",
        (Target::Router, false) => "This PC lost contact with the router. That points to Wi-Fi signal, the adapter, or the router itself.",
        (Target::Router, true) => "The router did not answer these tests while the internet did, so the router may be ignoring them. Some routers do. This is not counted as an outage of your connection.",
    }
}

/// For the scan: did the router and the outside address answer at moment `t`? Uses the
/// nearest sample within `window_secs`; `None` if there is none, or a target was skipped there.
pub fn at_moment(samples: &[Sample], t: u64, window_secs: u64) -> Option<(bool, bool)> {
    let s = samples.iter().filter(|s| s.t.abs_diff(t) <= window_secs).min_by_key(|s| s.t.abs_diff(t))?;
    let ok = |p: Probe| match p {
        Probe::Reply(_) => Some(true),
        Probe::Lost => Some(false),
        Probe::Skipped => None,
    };
    Some((ok(s.router)?, ok(s.internet)?))
}

/// The summary the screen shows for the samples from `since` on.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Summary {
    pub router: Stats,
    pub internet: Stats,
    pub outages: Vec<Outage>,
    /// One line per outage, newest first, with the time as Unix seconds for the screen to format.
    pub notes: Vec<(u64, String)>,
    pub first: Option<u64>,
    pub last: Option<u64>,
}

pub fn summarize(log: &Log, since: u64) -> Summary {
    summarize_to(log, since, u64::MAX)
}

/// Like `summarize`, but ignores samples stamped after `now` (they came from a wrong clock).
pub fn summarize_to(log: &Log, since: u64, now: u64) -> Summary {
    let part: Vec<Sample> = log.samples.iter().copied().filter(|s| s.t >= since && s.t <= now).collect();
    let outs = outages(&part);
    let mut notes: Vec<(u64, String)> = outs.iter().chain(router_quiet(&part).iter()).map(|o| (o.start, where_text(o).to_string())).collect();
    notes.sort_by(|a, b| b.0.cmp(&a.0));
    Summary { router: stats(&part, Target::Router), internet: stats(&part, Target::Internet), first: part.first().map(|s| s.t), last: part.last().map(|s| s.t), outages: outs, notes }
}

#[cfg(test)]
mod tests {
    use super::*;
    use Probe::*;

    fn s(t: u64, router: Probe, internet: Probe) -> Sample {
        Sample { t, router, internet }
    }

    #[test]
    fn a_clock_that_jumped_forward_and_was_corrected_does_not_swallow_later_samples() {
        let mut l = Log::default();
        l.push(s(1000, Reply(10), Reply(20)));
        l.push(s(9_000_000, Reply(10), Reply(20)));
        l.push(s(1010, Reply(10), Reply(20)));
        l.push(s(1020, Reply(10), Reply(20)));
        let times: Vec<u64> = l.samples.iter().map(|x| x.t).collect();
        assert_eq!(times, [1000, 1010, 1020, 9_000_000]);
        let sum = summarize_to(&l, 0, 1100);
        assert_eq!(sum.router.sent, 3, "the wrong-clock sample is not shown");
        assert_eq!(sum.last, Some(1020));
    }

    #[test]
    fn loss_median_and_jitter_come_from_the_answers() {
        let v: Vec<Sample> = [10u16, 12, 11, 40, 10].iter().enumerate().map(|(i, m)| s(i as u64 * 10, Reply(*m), Reply(*m + 5))).collect();
        let st = stats(&v, Target::Router);
        assert_eq!((st.sent, st.lost, st.loss_percent), (5, 0, 0.0));
        assert_eq!((st.median_ms, st.p95_ms, st.worst_ms), (Some(11), Some(40), Some(40)));
        // |10-12| + |12-11| + |11-40| + |40-10| = 2+1+29+30 = 62, over 4 steps.
        assert_eq!(st.jitter_ms, Some(15.5));
    }

    #[test]
    fn lost_probes_count_but_skipped_ones_do_not() {
        let v = vec![s(0, Reply(5), Lost), s(10, Lost, Lost), s(20, Skipped, Reply(30)), s(30, Reply(7), Lost)];
        let r = stats(&v, Target::Router);
        assert_eq!((r.sent, r.lost, r.loss_percent), (3, 1, 33.3));
        let i = stats(&v, Target::Internet);
        assert_eq!((i.sent, i.lost, i.loss_percent), (4, 3, 75.0));
    }

    #[test]
    fn nothing_sent_means_no_numbers_not_zero_milliseconds() {
        let st = stats(&[s(0, Skipped, Skipped)], Target::Router);
        assert_eq!((st.sent, st.median_ms, st.jitter_ms, st.loss_percent), (0, None, None, 0.0));
        assert_eq!(stats(&[], Target::Internet).sent, 0);
    }

    #[test]
    fn two_lost_in_a_row_is_a_hiccup_three_is_an_outage() {
        let hiccup = vec![s(0, Reply(5), Reply(9)), s(10, Reply(5), Lost), s(20, Reply(5), Lost), s(30, Reply(5), Reply(9))];
        assert!(outages(&hiccup).is_empty());
        let outage = vec![s(0, Reply(5), Reply(9)), s(10, Reply(5), Lost), s(20, Reply(5), Lost), s(30, Reply(5), Lost), s(40, Reply(5), Reply(9))];
        let o = outages(&outage);
        assert_eq!(o.len(), 1);
        assert_eq!((o[0].target, o[0].start, o[0].end, o[0].probes, o[0].other_answered), (Target::Internet, 10, 30, 3, true));
    }

    #[test]
    fn a_skipped_probe_does_not_break_or_start_an_outage() {
        let v = vec![s(0, Reply(5), Lost), s(10, Reply(5), Skipped), s(20, Reply(5), Lost), s(30, Reply(5), Lost), s(40, Reply(5), Reply(9))];
        assert_eq!(outages(&v).len(), 1);
        let only_skips = vec![s(0, Skipped, Skipped); 5];
        assert!(outages(&only_skips).is_empty());
    }

    #[test]
    fn an_outage_still_open_at_the_end_is_reported() {
        let v = vec![s(0, Lost, Lost), s(10, Lost, Lost), s(20, Lost, Lost)];
        let o = outages(&v);
        assert_eq!(o.len(), 2);
        assert!(o.iter().all(|x| !x.other_answered && x.probes == 3));
    }

    #[test]
    fn a_router_that_does_not_answer_while_the_internet_does_is_not_an_outage() {
        let v = vec![s(0, Reply(5), Reply(9)), s(10, Lost, Reply(9)), s(20, Lost, Reply(9)), s(30, Lost, Reply(9)), s(40, Reply(5), Reply(9))];
        assert!(outages(&v).is_empty(), "not counted as an outage");
        let q = router_quiet(&v);
        assert_eq!(q.len(), 1);
        assert_eq!((q[0].target, q[0].probes), (Target::Router, 3));
        // The router and the internet both lost: still an outage, and the router one is not "quiet".
        let both = vec![s(0, Lost, Lost), s(10, Lost, Lost), s(20, Lost, Lost)];
        assert_eq!(outages(&both).len(), 2);
        assert!(router_quiet(&both).is_empty());
        let log = Log { samples: v, ..Default::default() };
        let sum = summarize(&log, 0);
        assert!(sum.outages.is_empty());
        assert!(sum.notes.iter().any(|(_, t)| t.contains("may be ignoring them")), "{:?}", sum.notes);
    }

    #[test]
    fn the_wording_points_and_does_not_claim() {
        let past = Outage { target: Target::Internet, start: 0, end: 20, probes: 3, other_answered: true };
        assert!(where_text(&past).contains("points past your router"));
        let router = Outage { target: Target::Router, start: 0, end: 20, probes: 3, other_answered: false };
        assert!(where_text(&router).contains("points to Wi-Fi signal"));
        let quiet = Outage { target: Target::Router, start: 0, end: 20, probes: 3, other_answered: true };
        let text = where_text(&quiet);
        assert!(text.contains("may be ignoring them") && !text.contains("lost contact"), "{text}");
        let both = Outage { target: Target::Internet, start: 0, end: 20, probes: 3, other_answered: false };
        assert!(where_text(&both).contains("probably"));
    }

    #[test]
    fn the_moment_of_a_drop_reads_the_nearest_sample() {
        let v = vec![s(100, Reply(4), Reply(9)), s(110, Reply(4), Lost), s(120, Lost, Lost)];
        assert_eq!(at_moment(&v, 112, 15), Some((true, false)));
        assert_eq!(at_moment(&v, 119, 15), Some((false, false)));
        assert_eq!(at_moment(&v, 500, 15), None, "nothing near that time");
        assert_eq!(at_moment(&[s(0, Skipped, Reply(1))], 0, 5), None, "a skipped target is unknown, not down");
    }

    #[test]
    fn the_log_is_bounded_ordered_and_survives_a_round_trip() {
        let mut log = Log::default();
        for t in 0..(MAX_SAMPLES as u64 + 5) {
            log.push(s(t, Reply(1), Reply(2)));
        }
        assert_eq!(log.samples.len(), MAX_SAMPLES);
        assert_eq!(log.samples[0].t, 5);
        log.push(s(1, Lost, Lost));
        assert_eq!(log.samples.len(), MAX_SAMPLES, "a sample from the past is ignored");
        let dir = std::env::temp_dir().join(format!("pcopti-netlog-{}", std::process::id()));
        let path = dir.join("net.json");
        let mut small = Log::default();
        small.push(s(1, Reply(3), Skipped));
        small.push(s(2, Lost, Reply(4)));
        small.save(&path).unwrap();
        let back = Log::try_load(&path).unwrap();
        assert_eq!(back.samples, small.samples);
        std::fs::write(&path, "{broken").unwrap();
        assert!(Log::try_load(&path).is_err(), "a damaged log is an error, never an empty one");
        assert!(Log::try_load(&dir.join("missing.json")).unwrap().samples.is_empty());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_sample_holds_only_times_and_numbers() {
        let json = serde_json::to_string(&s(1_700_000_000, Reply(12), Lost)).unwrap();
        assert_eq!(json, r#"{"t":1700000000,"router":{"r":"reply","ms":12},"internet":{"r":"lost"}}"#);
    }

    #[test]
    fn the_summary_covers_only_what_is_asked_for() {
        let mut log = Log::default();
        for t in 0..10u64 {
            log.push(s(t * 10, Reply(5), if (3..6).contains(&t) { Lost } else { Reply(9) }));
        }
        let all = summarize(&log, 0);
        assert_eq!(all.outages.len(), 1);
        assert_eq!(all.notes[0].0, 30);
        let later = summarize(&log, 60);
        assert!(later.outages.is_empty());
        assert_eq!(later.first, Some(60));
    }
}
