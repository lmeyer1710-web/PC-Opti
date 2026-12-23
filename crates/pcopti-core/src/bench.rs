//! Real, repeatable timings of this PC: CPU, memory and disk. A synthetic test, not game fps.
//!
//! One capture is a warm-up pass (run and thrown away, so caches, boost clocks and the file
//! system are in their usual state) followed by three or more measured passes. Each metric keeps
//! every pass's value, so the spread is visible and the existing "did it help?" verdict can treat
//! the passes as repeated runs. Nothing here needs a driver, administrator rights or the network.
//!
//! What the numbers are: how fast a fixed amount of work ran. What they are not: frames per
//! second in any game. A tweak that moves these has moved this PC's raw speed; whether a game
//! notices is a separate question and the screen must say so.

use serde::{Deserialize, Serialize};
use std::hint::black_box;
use std::path::PathBuf;
use std::time::Instant;

/// Fewest measured passes that make a spread meaningful.
pub const MIN_PASSES: u32 = 3;
pub const MAX_PASSES: u32 = 15;
/// A metric whose passes differ by more than this (standard deviation as a percent of the mean) is flagged as noisy.
pub const NOISY_PCT: f64 = 5.0;

/// What to measure and how much work each test does.
#[derive(Clone, Debug)]
pub struct Options {
    pub passes: u32,
    /// Integer operations per CPU test (millions).
    pub cpu_mops: u32,
    /// Bytes copied per memory test (the buffer is this big; use more than the CPU cache).
    pub mem_bytes: usize,
    /// Bytes written by the disk test.
    pub disk_bytes: u64,
    /// Where the disk test writes its one temporary file (deleted afterwards). `None` skips the disk test.
    pub disk_dir: Option<PathBuf>,
    /// Free bytes on the drive holding `disk_dir`, as the caller read them. The disk test needs
    /// `disk_bytes` plus `DISK_RESERVE` free; when this is `None` (unknown) the test is skipped.
    pub disk_free_bytes: Option<u64>,
}

/// Room that must stay free after the disk test's file, so the drive is never filled to zero.
pub const DISK_RESERVE: u64 = 2 * 1024 * 1024 * 1024;
/// How many tweak ids and how long each one a saved capture keeps.
const MAX_TWEAKS: usize = 50;
const MAX_TWEAK_ID: usize = 100;

impl Default for Options {
    fn default() -> Options {
        Options { passes: 5, cpu_mops: 400, mem_bytes: 192 * 1024 * 1024, disk_bytes: 256 * 1024 * 1024, disk_dir: None, disk_free_bytes: None }
    }
}

/// One thing measured, with every pass's value. Higher is always better.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Metric {
    pub id: String,
    pub label: String,
    pub unit: String,
    pub values: Vec<f64>,
    pub mean: f64,
    /// Standard deviation as a percent of the mean (0 for a single value).
    pub spread_pct: f64,
    pub noisy: bool,
}

/// What the PC was doing when a capture was taken. Two captures taken under different conditions are not
/// comparable: a laptop on battery or a busy processor gives lower numbers that no tweak caused. Every field is
/// optional, because each can be unreadable, and a missing one is "unknown", never "the same".
#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Conditions {
    /// "ac" (plugged in) or "battery".
    pub power_source: Option<String>,
    /// The active Windows power plan's name, as the user sees it.
    pub plan: Option<String>,
    /// Battery charge, 0 to 100. `None` on a PC with no battery or when unreadable.
    pub battery_percent: Option<u8>,
    /// How busy the processor was in the second before the test started, 0 to 100.
    pub background_cpu_pct: Option<f64>,
}

/// The processor was busier than this before the run: other programs are taking part of what the test measures.
pub const BUSY_BEFORE_PCT: f64 = 25.0;

impl Conditions {
    /// Keeps only believable values: an unknown power source is dropped, percentages are clamped, the plan name
    /// is cleaned and cut. Used on whatever the reader returns, so a saved file never holds nonsense.
    pub fn sanitized(self) -> Conditions {
        let plan = self
            .plan
            .map(|p| p.chars().map(|c| if c.is_control() { ' ' } else { c }).collect::<String>().trim().chars().take(60).collect::<String>())
            .filter(|p| !p.is_empty());
        Conditions {
            power_source: self.power_source.filter(|s| s == "ac" || s == "battery"),
            plan,
            battery_percent: self.battery_percent.filter(|p| *p <= 100),
            background_cpu_pct: self.background_cpu_pct.filter(|p| p.is_finite()).map(|p| p.clamp(0.0, 100.0)),
        }
    }

    /// Plain-words notes about these conditions for the capture's notes.
    pub fn notes(&self) -> Vec<String> {
        let mut out = Vec::new();
        if self.power_source.as_deref() == Some("battery") {
            out.push("This ran on battery. Laptops often run slower on battery, so only compare it with other runs on battery.".into());
        }
        if let Some(c) = self.background_cpu_pct.filter(|c| *c >= BUSY_BEFORE_PCT) {
            out.push(format!("The processor was already about {c:.0}% busy before the test. Close other programs and run it again before trusting a small difference."));
        }
        out
    }
}

/// A finished capture.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Capture {
    /// What the PC was doing at the time. Missing in captures saved before this was recorded.
    #[serde(default)]
    pub conditions: Option<Conditions>,
    pub passes: u32,
    /// Logical processors the multi-thread test used.
    pub threads: u32,
    pub metrics: Vec<Metric>,
    /// Plain-words notes: skipped tests, noisy metrics.
    pub notes: Vec<String>,
    /// Always says what this is.
    pub label: String,
}

impl Capture {
    /// Records the conditions (cleaned) and adds the notes they call for.
    pub fn with_conditions(mut self, c: Conditions) -> Capture {
        let c = c.sanitized();
        self.notes.extend(c.notes());
        self.conditions = Some(c);
        self
    }
}

pub const LABEL: &str = "Synthetic test of this PC's raw speed. Not game fps.";

/// Where a capture is up to, for a progress bar.
#[derive(Serialize, Clone, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Progress {
    /// 0 for the warm-up, then 1..=passes.
    pub pass: u32,
    pub passes: u32,
    pub stage: &'static str,
}

fn mean(v: &[f64]) -> f64 {
    v.iter().sum::<f64>() / v.len() as f64
}

/// Mean and spread (standard deviation as a percent of the mean).
pub fn spread(v: &[f64]) -> (f64, f64) {
    let m = mean(v);
    if v.len() < 2 || m == 0.0 {
        return (m, 0.0);
    }
    let var = v.iter().map(|x| (x - m).powi(2)).sum::<f64>() / (v.len() - 1) as f64;
    (m, var.sqrt() / m.abs() * 100.0)
}

/// Three decimals: plenty for a timing, and it keeps saved results exact through JSON.
fn r3(x: f64) -> f64 {
    (x * 1000.0).round() / 1000.0
}

fn metric(id: &str, label: &str, unit: &str, values: Vec<f64>) -> Metric {
    let values: Vec<f64> = values.into_iter().map(r3).collect();
    let (m, s) = spread(&values);
    let (m, s) = (r3(m), r3(s));
    Metric { id: id.into(), label: label.into(), unit: unit.into(), noisy: s > NOISY_PCT, values, mean: m, spread_pct: s }
}

/// A fixed integer workload; the result is returned so the compiler cannot skip the work.
fn cpu_work(iters: u64, seed: u64) -> u64 {
    let mut x = seed | 1;
    let mut acc = 0u64;
    for i in 0..iters {
        // xorshift mixed with a multiply and an add: serial, so it measures one core's speed.
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        acc = acc.wrapping_add(x.wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ i);
    }
    acc
}

fn cpu_single(mops: u32) -> f64 {
    let iters = mops as u64 * 1_000_000;
    let t = Instant::now();
    black_box(cpu_work(black_box(iters), 0x1234_5678));
    mops as f64 / t.elapsed().as_secs_f64().max(1e-9)
}

fn cpu_multi(mops: u32, threads: u32) -> f64 {
    let iters = mops as u64 * 1_000_000;
    let t = Instant::now();
    std::thread::scope(|s| {
        for n in 0..threads {
            s.spawn(move || black_box(cpu_work(black_box(iters), 0x1234_5678 + n as u64)));
        }
    });
    (mops as f64 * threads as f64) / t.elapsed().as_secs_f64().max(1e-9)
}

/// Gigabytes per second copying one big buffer to another a few times.
fn memory_copy(src: &[u8], dst: &mut [u8]) -> f64 {
    const ROUNDS: usize = 4;
    let t = Instant::now();
    for r in 0..ROUNDS {
        // The first byte changes each round so the copy cannot be proven redundant.
        dst.copy_from_slice(black_box(src));
        dst[0] = r as u8;
        black_box(&dst[..]);
    }
    (src.len() * ROUNDS) as f64 / 1e9 / t.elapsed().as_secs_f64().max(1e-9)
}

/// Megabytes per second writing and syncing one temporary file, which is removed afterwards.
fn disk_write(dir: &std::path::Path, bytes: u64) -> Result<f64, String> {
    use std::io::Write;
    let path = dir.join(format!("lathe-bench-{}.tmp", std::process::id()));
    let result = (|| {
        let mut f = std::fs::File::create(&path).map_err(|e| e.to_string())?;
        // Pseudo-random chunk so a compressing disk cannot cheat.
        let mut chunk = vec![0u8; 1024 * 1024];
        let mut x = 0x2545_F491_4F6C_DD1Du64;
        for b in chunk.iter_mut() {
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            *b = x as u8;
        }
        let t = Instant::now();
        let mut left = bytes;
        while left > 0 {
            let n = left.min(chunk.len() as u64) as usize;
            f.write_all(&chunk[..n]).map_err(|e| e.to_string())?;
            left -= n as u64;
        }
        f.sync_all().map_err(|e| e.to_string())?;
        Ok(bytes as f64 / 1e6 / t.elapsed().as_secs_f64().max(1e-9))
    })();
    let _ = std::fs::remove_file(&path);
    result
}

/// Two zeroed buffers of `bytes` each, or `None` if the memory is not there (no abort).
fn alloc_pair(bytes: usize) -> Option<(Vec<u8>, Vec<u8>)> {
    let mut a: Vec<u8> = Vec::new();
    a.try_reserve_exact(bytes).ok()?;
    a.resize(bytes, 0xA5);
    let mut b: Vec<u8> = Vec::new();
    b.try_reserve_exact(bytes).ok()?;
    b.resize(bytes, 0);
    Some((a, b))
}

/// Removes `lathe-bench-<digits>.tmp` files left behind by an earlier run that was closed or crashed
/// mid-test. Only that exact name pattern, and only files untouched for ten minutes (so another
/// running copy's file is left alone). Returns how many were removed.
pub fn clean_stale(dir: &std::path::Path) -> usize {
    let mut n = 0;
    let Ok(rd) = std::fs::read_dir(dir) else { return 0 };
    for e in rd.flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        let ours = name.strip_prefix("lathe-bench-").and_then(|r| r.strip_suffix(".tmp")).is_some_and(|mid| !mid.is_empty() && mid.chars().all(|c| c.is_ascii_digit()));
        if !ours {
            continue;
        }
        let Ok(md) = e.metadata() else { continue };
        let old = md.modified().ok().and_then(|m| m.elapsed().ok()).is_some_and(|d| d.as_secs() >= 600);
        if md.is_file() && old && std::fs::remove_file(e.path()).is_ok() {
            n += 1;
        }
    }
    n
}

/// Runs a capture. `progress` is called before each stage. A failed disk test is a note, not an error.
pub fn run(opts: &Options, progress: &mut dyn FnMut(Progress)) -> Result<Capture, String> {
    run_until(opts, &|| false, progress)
}

/// What `run_until` returns when `stop` says so. Nothing is kept.
pub const STOPPED: &str = "Stopped. Nothing was saved.";

/// Like `run`, but asks `stop` before every stage and gives up with `STOPPED` when it says yes.
/// No stage is cut short, so the disk test's temporary file is already gone when this returns.
pub fn run_until(opts: &Options, stop: &dyn Fn() -> bool, progress: &mut dyn FnMut(Progress)) -> Result<Capture, String> {
    if opts.passes < MIN_PASSES || opts.passes > MAX_PASSES {
        return Err(format!("Run {MIN_PASSES} to {MAX_PASSES} passes: fewer cannot show how much the numbers move by themselves."));
    }
    let threads = std::thread::available_parallelism().map_or(1, |n| n.get() as u32);
    let mut notes = Vec::new();
    // Two buffers of `mem_bytes`; if the PC cannot spare them the memory test is skipped, not the app.
    let mut buffers = alloc_pair(opts.mem_bytes);
    if buffers.is_none() {
        notes.push("The memory test was skipped: there was not enough free memory for its buffers.".to_string());
    }
    // The disk test needs room for its file and a reserve, and a folder it can clean up in.
    let disk_dir = match (&opts.disk_dir, opts.disk_free_bytes) {
        (None, _) => None,
        (Some(_), None) => {
            notes.push("The disk test was skipped: the free space on the drive could not be read.".to_string());
            None
        }
        (Some(_), Some(free)) if free < opts.disk_bytes.saturating_add(DISK_RESERVE) => {
            notes.push(format!(
                "The disk test was skipped: it needs {:.1} GB free on the drive and there is {:.1} GB.",
                (opts.disk_bytes + DISK_RESERVE) as f64 / 1e9,
                free as f64 / 1e9
            ));
            None
        }
        (Some(dir), Some(_)) => {
            clean_stale(dir);
            Some(dir.clone())
        }
    };
    let (mut single, mut multi, mut mem, mut disk) = (vec![], vec![], vec![], vec![]);
    let mut disk_note_done = false;
    // Pass 0 is the warm-up: same work, results dropped.
    for pass in 0..=opts.passes {
        let keep = pass > 0;
        if stop() {
            return Err(STOPPED.into());
        }
        progress(Progress { pass, passes: opts.passes, stage: "processor, one core" });
        let a = cpu_single(opts.cpu_mops);
        if stop() {
            return Err(STOPPED.into());
        }
        progress(Progress { pass, passes: opts.passes, stage: "processor, all cores" });
        let b = cpu_multi(opts.cpu_mops, threads);
        if stop() {
            return Err(STOPPED.into());
        }
        progress(Progress { pass, passes: opts.passes, stage: "memory" });
        let c = buffers.as_mut().map(|(src, dst)| memory_copy(src, dst));
        let d = match &disk_dir {
            Some(dir) => {
                if stop() {
                    return Err(STOPPED.into());
                }
                progress(Progress { pass, passes: opts.passes, stage: "disk" });
                match disk_write(dir, opts.disk_bytes) {
                    Ok(v) => Some(v),
                    Err(e) => {
                        if !disk_note_done {
                            notes.push(format!("The disk test was skipped: {e}"));
                            disk_note_done = true;
                        }
                        None
                    }
                }
            }
            None => None,
        };
        if keep {
            single.push(a);
            multi.push(b);
            mem.extend(c);
            disk.extend(d);
        }
    }
    let mut metrics = vec![metric("cpu-single", "Processor, one core", "million steps/s", single), metric("cpu-multi", "Processor, all cores", "million steps/s", multi)];
    if mem.len() == opts.passes as usize {
        metrics.push(metric("memory-copy", "Memory copy", "GB/s", mem));
    }
    if disk.len() == opts.passes as usize {
        metrics.push(metric("disk-write", "Disk write (synced)", "MB/s", disk));
    } else if opts.disk_dir.is_none() {
        notes.push("The disk test was not run.".into());
    }
    for m in &metrics {
        if m.noisy {
            notes.push(format!("{} moved by {:.1}% between passes. Close other programs and run it again before trusting a small difference.", m.label, m.spread_pct));
        }
    }
    Ok(Capture { conditions: None, passes: opts.passes, threads, metrics, notes, label: LABEL.into() })
}

/// A capture kept on disk with what the user said about it.
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Saved {
    pub id: String,
    /// Local time, "YYYY-MM-DD HH:MM:SS".
    pub when: String,
    /// The user's name for it ("baseline", "after HAGS").
    pub label: String,
    /// Ids of the Lathe tweaks that were applied at the time, as the screen reported them.
    pub tweaks: Vec<String>,
    pub capture: Capture,
}

/// How many captures are kept (oldest dropped first).
pub const KEEP: usize = 100;

#[derive(Serialize, Deserialize, Default, Debug)]
pub struct Store {
    /// Oldest first.
    pub runs: Vec<Saved>,
}

impl Store {
    pub fn add(&mut self, when: &str, label: &str, tweaks: Vec<String>, capture: Capture) -> Saved {
        let label = label.trim();
        let label: String = if label.is_empty() { "unnamed".into() } else { label.chars().take(60).collect() };
        let tweaks: Vec<String> = tweaks.into_iter().take(MAX_TWEAKS).map(|t| t.chars().take(MAX_TWEAK_ID).collect()).collect();
        // The full timestamp, plus a counter if two captures share one: ids stay unique after the history is full.
        let base = format!("c{}", when.chars().filter(|c| c.is_ascii_digit()).collect::<String>());
        let mut id = base.clone();
        let mut n = 2;
        while self.runs.iter().any(|r| r.id == id) {
            id = format!("{base}-{n}");
            n += 1;
        }
        let saved = Saved { id, when: when.into(), label, tweaks, capture };
        self.runs.push(saved.clone());
        if self.runs.len() > KEEP {
            let extra = self.runs.len() - KEEP;
            self.runs.drain(..extra);
        }
        saved
    }
    /// Only a missing file is an empty store; a damaged one is an error so saving never overwrites results.
    pub fn try_load(path: &std::path::Path) -> Result<Store, String> {
        match std::fs::read_to_string(path) {
            Ok(s) => serde_json::from_str(&s).map_err(|e| format!("The saved test results could not be read ({e}); they were left as they are")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Store::default()),
            Err(e) => Err(format!("The saved test results could not be read ({e}); they were left as they are")),
        }
    }
    pub fn save(&self, path: &std::path::Path) -> Result<(), String> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        }
        let tmp = path.with_extension("json.tmp");
        std::fs::write(&tmp, serde_json::to_string_pretty(self).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tiny(passes: u32) -> Options {
        Options { passes, cpu_mops: 1, mem_bytes: 1024 * 1024, disk_bytes: 2 * 1024 * 1024, disk_dir: None, disk_free_bytes: None }
    }

    #[test]
    fn too_few_or_too_many_passes_are_refused() {
        assert!(run(&tiny(2), &mut |_| {}).is_err());
        assert!(run(&tiny(MAX_PASSES + 1), &mut |_| {}).is_err());
        assert!(run(&tiny(3), &mut |_| {}).is_ok());
    }

    #[test]
    fn the_warmup_runs_but_is_not_kept() {
        let mut calls = Vec::new();
        let c = run(&tiny(3), &mut |p| calls.push((p.pass, p.stage))).unwrap();
        assert!(calls.iter().any(|(p, _)| *p == 0), "a warm-up pass ran");
        assert_eq!(calls.iter().filter(|(p, s)| *p == 0 && *s == "memory").count(), 1);
        for m in &c.metrics {
            assert_eq!(m.values.len(), 3, "{}: three kept values, not four", m.id);
        }
    }

    #[test]
    fn every_value_is_positive_and_the_label_says_it_is_not_fps() {
        let c = run(&tiny(3), &mut |_| {}).unwrap();
        assert!(c.metrics.iter().all(|m| m.values.iter().all(|v| *v > 0.0 && v.is_finite())));
        assert!(c.label.contains("Not game fps"));
        assert!(c.threads >= 1);
        let ids: Vec<&str> = c.metrics.iter().map(|m| m.id.as_str()).collect();
        assert_eq!(ids, ["cpu-single", "cpu-multi", "memory-copy"]);
        assert!(c.notes.iter().any(|n| n.contains("disk test was not run")));
    }

    #[test]
    fn stopping_ends_the_run_with_a_plain_sentence_and_leaves_no_temp_file() {
        let dir = std::env::temp_dir().join(format!("pcopti-benchstop-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut o = tiny(3);
        o.disk_dir = Some(dir.clone());
        o.disk_free_bytes = Some(u64::MAX);
        let calls = std::cell::Cell::new(0u32);
        // Say stop from the sixth stage on, which is inside the first measured pass.
        let stop = || {
            calls.set(calls.get() + 1);
            calls.get() > 5
        };
        let e = run_until(&o, &stop, &mut |_| {}).unwrap_err();
        assert_eq!(e, "Stopped. Nothing was saved.");
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_nearly_full_or_unreadable_drive_skips_the_disk_test_with_a_note() {
        let dir = std::env::temp_dir().join(format!("pcopti-benchfull-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        for (free, word) in [(Some(DISK_RESERVE), "needs"), (None, "could not be read")] {
            let mut o = tiny(3);
            o.disk_dir = Some(dir.clone());
            o.disk_free_bytes = free;
            let c = run(&o, &mut |_| {}).unwrap();
            assert!(c.metrics.iter().all(|m| m.id != "disk-write"));
            assert_eq!(c.notes.iter().filter(|n| n.contains("disk test was skipped") && n.contains(word)).count(), 1);
            assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0, "nothing was written");
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn only_old_files_with_the_exact_temp_name_are_cleaned_up() {
        let dir = std::env::temp_dir().join(format!("pcopti-benchstale-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let old = dir.join("lathe-bench-4242.tmp");
        let fresh = dir.join("lathe-bench-77.tmp");
        let other = dir.join("lathe-bench-notes.tmp");
        let unrelated = dir.join("keep.tmp");
        for f in [&old, &fresh, &other, &unrelated] {
            std::fs::write(f, b"x").unwrap();
        }
        let ten_min_ago = std::time::SystemTime::now() - std::time::Duration::from_secs(1200);
        std::fs::File::options().write(true).open(&old).unwrap().set_modified(ten_min_ago).unwrap();
        assert_eq!(clean_stale(&dir), 1);
        assert!(!old.exists() && fresh.exists() && other.exists() && unrelated.exists());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn saved_ids_stay_unique_and_tweak_lists_are_capped() {
        let c = run(&tiny(3), &mut |_| {}).unwrap();
        let mut store = Store::default();
        let many: Vec<String> = (0..80).map(|i| format!("{i}{}", "x".repeat(200))).collect();
        let a = store.add("2026-12-22 08:00:00", "a", many, c.clone());
        assert_eq!(a.tweaks.len(), 50);
        assert!(a.tweaks.iter().all(|t| t.chars().count() <= 100));
        let b = store.add("2026-12-22 08:00:00", "b", vec![], c.clone());
        assert_ne!(a.id, b.id);
        for i in 0..(KEEP + 10) {
            store.add("2026-12-22 08:00:00", &i.to_string(), vec![], c.clone());
        }
        let mut ids: Vec<&str> = store.runs.iter().map(|r| r.id.as_str()).collect();
        let n = ids.len();
        ids.sort();
        ids.dedup();
        assert_eq!(ids.len(), n, "no two saved runs share an id");
    }

    #[test]
    fn a_stop_that_never_comes_changes_nothing() {
        let c = run_until(&tiny(3), &|| false, &mut |_| {}).unwrap();
        assert_eq!(c.passes, 3);
    }

    #[test]
    fn the_disk_test_writes_one_temp_file_and_removes_it() {
        let dir = std::env::temp_dir().join(format!("pcopti-bench-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut o = tiny(3);
        o.disk_dir = Some(dir.clone());
        o.disk_free_bytes = Some(u64::MAX);
        let c = run(&o, &mut |_| {}).unwrap();
        assert_eq!(c.metrics.last().unwrap().id, "disk-write");
        assert_eq!(c.metrics.last().unwrap().values.len(), 3);
        assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0, "the temporary file is gone");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_disk_that_cannot_be_written_is_a_note_not_a_failure() {
        let mut o = tiny(3);
        o.disk_dir = Some(std::env::temp_dir().join("pcopti-bench-does-not-exist").join("nope"));
        o.disk_free_bytes = Some(u64::MAX);
        let c = run(&o, &mut |_| {}).unwrap();
        assert!(c.metrics.iter().all(|m| m.id != "disk-write"));
        assert_eq!(c.notes.iter().filter(|n| n.contains("disk test was skipped")).count(), 1, "said once, not once per pass");
    }

    #[test]
    fn spread_is_the_standard_deviation_as_a_percent_of_the_mean() {
        let (m, s) = spread(&[100.0, 102.0, 98.0, 100.0]);
        assert_eq!(m, 100.0);
        assert!((s - 1.633).abs() < 0.01, "{s}");
        assert_eq!(spread(&[5.0]), (5.0, 0.0));
        assert_eq!(spread(&[0.0, 0.0]).1, 0.0);
    }

    #[test]
    fn a_noisy_metric_is_flagged_and_explained() {
        let m = metric("x", "X", "u", vec![100.0, 130.0, 80.0]);
        assert!(m.noisy);
        let calm = metric("x", "X", "u", vec![100.0, 101.0, 99.0]);
        assert!(!calm.noisy);
    }

    #[test]
    fn the_workload_is_deterministic_so_runs_are_comparable() {
        assert_eq!(cpu_work(10_000, 7), cpu_work(10_000, 7));
        assert_ne!(cpu_work(10_000, 7), cpu_work(10_000, 8));
    }

    #[test]
    fn a_capture_round_trips_as_json() {
        let c = run(&tiny(3), &mut |_| {}).unwrap();
        let back: Capture = serde_json::from_str(&serde_json::to_string(&c).unwrap()).unwrap();
        assert_eq!(back, c);
    }

    #[test]
    fn saved_results_keep_a_label_the_tweaks_and_a_bounded_history() {
        let c = run(&tiny(3), &mut |_| {}).unwrap();
        let mut store = Store::default();
        let a = store.add("2026-12-22 08:00:00", "  baseline  ", vec!["hags".into()], c.clone());
        assert_eq!((a.label.as_str(), a.tweaks.len()), ("baseline", 1));
        assert_eq!(store.add("2026-12-22 08:05:00", "   ", vec![], c.clone()).label, "unnamed");
        for i in 0..KEEP + 5 {
            store.add(&format!("2026-12-23 00:00:{:02}", i % 60), "x", vec![], c.clone());
        }
        assert_eq!(store.runs.len(), KEEP);
        let ids: std::collections::HashSet<&String> = store.runs.iter().map(|r| &r.id).collect();
        assert_eq!(ids.len(), KEEP, "ids stay unique");
        assert_eq!(store.add("t", &"y".repeat(500), vec![], c).label.len(), 60);
    }

    #[test]
    fn a_damaged_results_file_is_an_error_never_an_empty_store() {
        let dir = std::env::temp_dir().join(format!("pcopti-benchstore-{}", std::process::id()));
        let path = dir.join("b.json");
        let mut s = Store::default();
        s.add("2026-12-22 08:00:00", "one", vec![], run(&tiny(3), &mut |_| {}).unwrap());
        s.save(&path).unwrap();
        assert_eq!(Store::try_load(&path).unwrap().runs, s.runs);
        std::fs::write(&path, "[").unwrap();
        assert!(Store::try_load(&path).is_err());
        assert!(Store::try_load(&dir.join("none.json")).unwrap().runs.is_empty());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn conditions_are_cleaned_before_they_are_kept() {
        let c = Conditions { power_source: Some("sideways".into()), plan: Some("  Balanced\n\u{1b}[31m  ".into()), battery_percent: Some(250), background_cpu_pct: Some(f64::NAN) }.sanitized();
        assert_eq!(c.power_source, None);
        assert_eq!(c.plan.as_deref(), Some("Balanced  [31m"));
        assert_eq!(c.battery_percent, None);
        assert_eq!(c.background_cpu_pct, None);
        let big = Conditions { plan: Some("p".repeat(500)), background_cpu_pct: Some(900.0), power_source: Some("ac".into()), battery_percent: Some(80) }.sanitized();
        assert_eq!(big.plan.unwrap().chars().count(), 60);
        assert_eq!(big.background_cpu_pct, Some(100.0));
        assert_eq!((big.power_source.as_deref(), big.battery_percent), (Some("ac"), Some(80)));
        assert_eq!(Conditions { plan: Some("   ".into()), ..Default::default() }.sanitized().plan, None);
    }

    #[test]
    fn battery_or_a_busy_processor_adds_a_note_and_a_quiet_pc_adds_none() {
        let base = run(&tiny(3), &mut |_| {}).unwrap();
        let quiet = base.clone().with_conditions(Conditions { power_source: Some("ac".into()), background_cpu_pct: Some(3.0), ..Default::default() });
        assert_eq!(quiet.notes.len(), base.notes.len());
        let bad = base.with_conditions(Conditions { power_source: Some("battery".into()), background_cpu_pct: Some(60.0), ..Default::default() });
        assert!(bad.notes.iter().any(|n| n.contains("battery")));
        assert!(bad.notes.iter().any(|n| n.contains("60% busy")));
        assert!(bad.conditions.is_some());
    }

    #[test]
    fn old_saved_captures_without_conditions_still_load() {
        let c = run(&tiny(3), &mut |_| {}).unwrap();
        let mut v = serde_json::to_value(&c).unwrap();
        v.as_object_mut().unwrap().remove("conditions");
        let back: Capture = serde_json::from_value(v).unwrap();
        assert!(back.conditions.is_none());
    }
}
