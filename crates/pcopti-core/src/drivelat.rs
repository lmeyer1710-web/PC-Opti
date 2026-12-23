//! Per-drive latency timeline: how long each drive took to answer reads and writes, over time.
//!
//! Numbers come from Windows' own PhysicalDisk counters ("Avg. Disk sec/Read" and "/Write",
//! with "Disk Reads/sec" and "Writes/sec" to tell an idle interval from a fast one). No driver,
//! no administrator rights. This module is the logic only (summaries, the timeline, the log
//! file); reading the counters is `pcopti-win`'s job, so it is all tested without Windows.
//!
//! What it deliberately does not do: pass or fail a drive. The old "10 ms is slow, 20 ms is bad"
//! rule of thumb was written for spinning disks and does not fit SSDs, and nobody has yet
//! checked these counters against real drives here, so the screen shows numbers and the
//! slowest moments, never a verdict.

use serde::{Deserialize, Serialize};

/// One drive over one sampling interval. Latency is microseconds; `None` means that kind of
/// I/O did not happen in the interval (not "0 microseconds").
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct DriveSample {
    /// Windows' instance name, like "0 C:" (disk number and drive letters). No user data.
    pub drive: String,
    pub read_us: Option<u32>,
    pub write_us: Option<u32>,
}

/// All drives at one moment. `t` is Unix seconds.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
pub struct Sample {
    pub t: u64,
    pub drives: Vec<DriveSample>,
}

/// About two days at one sample every 30 s, with a few drives.
pub const MAX_SAMPLES: usize = 6_000;

#[derive(Serialize, Deserialize, Default, Debug)]
pub struct Log {
    /// Oldest first.
    pub samples: Vec<Sample>,
}

impl Log {
    /// Adds a sample in time order. Nothing is thrown away because the clock moved: a sample stamped
    /// in the future (a wrong date at boot) stays where it sorts, and `view` ignores anything later
    /// than now, so readings taken after the clock was corrected are kept.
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
            Ok(s) => serde_json::from_str(&s).map_err(|e| format!("The drive log could not be read ({e}); it was left as it is")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Log::default()),
            Err(e) => Err(format!("The drive log could not be read ({e}); it was left as it is")),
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

/// Read or write.
#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum Kind {
    Read,
    Write,
}

fn pick(d: &DriveSample, k: Kind) -> Option<u32> {
    match k {
        Kind::Read => d.read_us,
        Kind::Write => d.write_us,
    }
}

/// Counter instances that are not a drive: the all-drives total.
pub fn is_real_drive(name: &str) -> bool {
    !name.trim().is_empty() && !name.eq_ignore_ascii_case("_total")
}

/// Every drive that appears in `samples`, sorted.
pub fn drives(samples: &[Sample]) -> Vec<String> {
    let mut v: Vec<String> = samples.iter().flat_map(|s| s.drives.iter().map(|d| d.drive.clone())).filter(|n| is_real_drive(n)).collect();
    v.sort();
    v.dedup();
    v
}

/// Latency figures for one drive and one kind of I/O, in milliseconds (one decimal).
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Figures {
    /// Intervals in which this kind of I/O happened.
    pub intervals: u32,
    pub median_ms: Option<f64>,
    pub p95_ms: Option<f64>,
    pub worst_ms: Option<f64>,
}

fn ms(us: u32) -> f64 {
    ((us as f64) / 100.0).round() / 10.0
}

fn rank(sorted: &[u32], q: f64) -> Option<u32> {
    if sorted.is_empty() {
        return None;
    }
    let r = ((q * sorted.len() as f64).ceil() as usize).clamp(1, sorted.len());
    Some(sorted[r - 1])
}

pub fn figures(samples: &[Sample], drive: &str, kind: Kind) -> Figures {
    let mut v: Vec<u32> = samples.iter().filter_map(|s| s.drives.iter().find(|d| d.drive == drive)).filter_map(|d| pick(d, kind)).collect();
    v.sort_unstable();
    Figures { intervals: v.len() as u32, median_ms: rank(&v, 0.5).map(ms), p95_ms: rank(&v, 0.95).map(ms), worst_ms: v.last().copied().map(ms) }
}

/// One of the slowest moments.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Slow {
    pub t: u64,
    pub kind: Kind,
    pub ms: f64,
}

/// The `n` slowest intervals for a drive, slowest first (ties: the newer one).
pub fn slowest(samples: &[Sample], drive: &str, n: usize) -> Vec<Slow> {
    let mut all: Vec<(u32, u64, Kind)> = Vec::new();
    for s in samples {
        if let Some(d) = s.drives.iter().find(|d| d.drive == drive) {
            for k in [Kind::Read, Kind::Write] {
                if let Some(us) = pick(d, k) {
                    all.push((us, s.t, k));
                }
            }
        }
    }
    all.sort_by(|a, b| b.0.cmp(&a.0).then(b.1.cmp(&a.1)));
    all.into_iter().take(n).map(|(us, t, kind)| Slow { t, kind, ms: ms(us) }).collect()
}

/// One bucket of the chart: the 95th percentile of the intervals inside it, so one brief stall
/// shows as a tall bar without hiding what a normal stretch looks like.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Bucket {
    /// Start of the bucket, Unix seconds.
    pub t: u64,
    pub read_p95_ms: Option<f64>,
    pub write_p95_ms: Option<f64>,
}

pub fn timeline(samples: &[Sample], drive: &str, bucket_secs: u64) -> Vec<Bucket> {
    let w = bucket_secs.max(1);
    let mut out: Vec<(u64, Vec<u32>, Vec<u32>)> = Vec::new();
    for s in samples {
        let Some(d) = s.drives.iter().find(|d| d.drive == drive) else { continue };
        let start = s.t / w * w;
        if out.last().map_or(true, |b| b.0 != start) {
            out.push((start, vec![], vec![]));
        }
        let b = out.last_mut().expect("just pushed");
        if let Some(us) = d.read_us {
            b.1.push(us);
        }
        if let Some(us) = d.write_us {
            b.2.push(us);
        }
    }
    out.into_iter()
        .map(|(t, mut r, mut wr)| {
            r.sort_unstable();
            wr.sort_unstable();
            Bucket { t, read_p95_ms: rank(&r, 0.95).map(ms), write_p95_ms: rank(&wr, 0.95).map(ms) }
        })
        .collect()
}

/// What the screen shows for one drive.
#[derive(Serialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct DriveView {
    pub drive: String,
    pub read: Figures,
    pub write: Figures,
    pub slowest: Vec<Slow>,
    pub timeline: Vec<Bucket>,
}

/// Everything for the samples from `since` on. Buckets are an hour wide for a day or more, ten
/// minutes below that.
pub fn view(log: &Log, since: u64, now: u64) -> Vec<DriveView> {
    // Anything stamped after `now` came from a wrong clock; it is kept in the file but not shown.
    let part: Vec<Sample> = log.samples.iter().filter(|s| s.t >= since && s.t <= now).cloned().collect();
    let bucket = if now.saturating_sub(since) >= 24 * 3600 { 3600 } else { 600 };
    drives(&part)
        .into_iter()
        .map(|d| DriveView { read: figures(&part, &d, Kind::Read), write: figures(&part, &d, Kind::Write), slowest: slowest(&part, &d, 5), timeline: timeline(&part, &d, bucket), drive: d })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(name: &str, r: Option<u32>, w: Option<u32>) -> DriveSample {
        DriveSample { drive: name.into(), read_us: r, write_us: w }
    }
    fn s(t: u64, drives: Vec<DriveSample>) -> Sample {
        Sample { t, drives }
    }

    #[test]
    fn a_clock_that_jumped_forward_and_was_corrected_does_not_swallow_later_samples() {
        let mut l = Log::default();
        l.push(s(1000, vec![]));
        l.push(s(9_000_000, vec![]));
        l.push(s(1030, vec![]));
        l.push(s(1060, vec![]));
        let times: Vec<u64> = l.samples.iter().map(|x| x.t).collect();
        assert_eq!(times, [1000, 1030, 1060, 9_000_000], "kept, in order");
        // The screen never shows the one from the wrong clock.
        let mut with = Log::default();
        with.push(s(1000, vec![d("0 C:", Some(1000), None)]));
        with.push(s(9_000_000, vec![d("0 C:", Some(5_000_000), None)]));
        with.push(s(1030, vec![d("0 C:", Some(2000), None)]));
        let v = view(&with, 0, 1100);
        assert_eq!(v[0].read.intervals, 2);
    }

    #[test]
    fn figures_come_from_intervals_that_had_io_and_idle_is_not_zero() {
        let v = vec![
            s(0, vec![d("0 C:", Some(1000), None)]),
            s(30, vec![d("0 C:", Some(3000), Some(500))]),
            s(60, vec![d("0 C:", None, None)]),
            s(90, vec![d("0 C:", Some(2000), None)]),
        ];
        let r = figures(&v, "0 C:", Kind::Read);
        assert_eq!((r.intervals, r.median_ms, r.worst_ms), (3, Some(2.0), Some(3.0)));
        let w = figures(&v, "0 C:", Kind::Write);
        assert_eq!((w.intervals, w.median_ms), (1, Some(0.5)));
        let none = figures(&v, "9 Z:", Kind::Read);
        assert_eq!((none.intervals, none.median_ms, none.p95_ms), (0, None, None));
    }

    #[test]
    fn the_all_drives_total_is_not_a_drive() {
        let v = vec![s(0, vec![d("_Total", Some(1), None), d("1 D:", Some(1), None), d("0 C:", Some(1), None), d("", Some(1), None)])];
        assert_eq!(drives(&v), ["0 C:", "1 D:"]);
    }

    #[test]
    fn the_slowest_moments_are_listed_slowest_first_with_what_kind() {
        let v = vec![s(0, vec![d("0 C:", Some(900), Some(4000))]), s(30, vec![d("0 C:", Some(120_000), None)]), s(60, vec![d("0 C:", Some(1900), Some(2000))])];
        let top = slowest(&v, "0 C:", 3);
        assert_eq!(top.iter().map(|x| (x.t, x.kind, x.ms)).collect::<Vec<_>>(), vec![(30, Kind::Read, 120.0), (0, Kind::Write, 4.0), (60, Kind::Write, 2.0)]);
        assert_eq!(slowest(&v, "0 C:", 1).len(), 1);
        assert!(slowest(&v, "nope", 5).is_empty());
    }

    #[test]
    fn a_brief_stall_shows_in_its_bucket_but_a_quiet_hour_stays_low() {
        let mut v = Vec::new();
        for i in 0..20u64 {
            // The first ten minutes (20 intervals of 30 s) are calm; one interval stalls.
            v.push(s(i * 30, vec![d("0 C:", Some(if i == 7 { 250_000 } else { 800 }), None)]));
        }
        for i in 20..40u64 {
            v.push(s(i * 30, vec![d("0 C:", Some(900), None)]));
        }
        let t = timeline(&v, "0 C:", 600);
        assert_eq!(t.len(), 2);
        assert_eq!((t[0].t, t[1].t), (0, 600));
        assert_eq!(t[0].read_p95_ms, Some(0.8), "one stall in twenty is under the 95th percentile");
        // Two stalls in twenty would show.
        let mut v2 = v.clone();
        v2[3] = s(90, vec![d("0 C:", Some(300_000), None)]);
        assert_eq!(timeline(&v2, "0 C:", 600)[0].read_p95_ms, Some(250.0));
        assert_eq!(t[1].write_p95_ms, None, "no writes, no figure");
    }

    #[test]
    fn the_view_has_one_entry_per_drive_for_the_asked_for_stretch() {
        let mut log = Log::default();
        for i in 0..10u64 {
            log.push(s(i * 30, vec![d("0 C:", Some(1000 + i as u32), Some(500)), d("1 D:", None, Some(700))]));
        }
        let all = view(&log, 0, 300);
        assert_eq!(all.iter().map(|v| v.drive.as_str()).collect::<Vec<_>>(), ["0 C:", "1 D:"]);
        assert_eq!(all[1].read.intervals, 0);
        let later = view(&log, 150, 300);
        assert_eq!(later[0].read.intervals, 5);
        assert!(view(&log, 10_000, 10_100).is_empty());
    }

    #[test]
    fn the_log_is_bounded_ordered_and_a_damaged_file_is_an_error() {
        let mut log = Log::default();
        for t in 0..(MAX_SAMPLES as u64 + 3) {
            log.push(s(t, vec![]));
        }
        assert_eq!((log.samples.len(), log.samples[0].t), (MAX_SAMPLES, 3));
        // A late-arriving older stamp is placed in order, and the bound still holds.
        log.push(s(5, vec![]));
        assert_eq!(log.samples.len(), MAX_SAMPLES);
        assert!(log.samples.windows(2).all(|w| w[0].t <= w[1].t));
        let dir = std::env::temp_dir().join(format!("pcopti-drivelat-{}", std::process::id()));
        let path = dir.join("d.json");
        let mut small = Log::default();
        small.push(s(5, vec![d("0 C:", Some(10), None)]));
        small.save(&path).unwrap();
        assert_eq!(Log::try_load(&path).unwrap().samples, small.samples);
        std::fs::write(&path, "oops").unwrap();
        assert!(Log::try_load(&path).is_err());
        assert!(Log::try_load(&dir.join("missing.json")).unwrap().samples.is_empty());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn there_is_no_verdict_anywhere_in_what_the_screen_gets() {
        let v = vec![s(0, vec![d("0 C:", Some(900_000), Some(900_000))])];
        let json = serde_json::to_string(&view(&Log { samples: v }, 0, 10)).unwrap();
        for word in ["fail", "bad", "healthy", "pass", "problem", "warn"] {
            assert!(!json.to_lowercase().contains(word), "{word}");
        }
    }
}
