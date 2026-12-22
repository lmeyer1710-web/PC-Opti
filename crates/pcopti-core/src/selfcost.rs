//! What Lathe itself costs the PC while it sits idle: memory and CPU of the app and the web view
//! processes it started. The Windows side lists processes (`Proc`); the sums, the CPU percentage and
//! the budget check are decided here so they can be tested without Windows.

use serde::Serialize;
use std::collections::{HashMap, HashSet};

/// Idle budget. Working sets of the web view's processes share pages, so the memory sum is on the high
/// side; the figures are a ceiling to catch regressions, to be tightened after real-PC measurements.
pub const MEMORY_BUDGET_MB: u32 = 600;
pub const CPU_BUDGET_PERCENT: f32 = 2.0;

/// One running process as Windows reports it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Proc {
    pub pid: u32,
    pub parent: u32,
    pub working_set_bytes: u64,
    /// Kernel plus user CPU time used so far, in milliseconds.
    pub cpu_ms: u64,
}

/// The process `root` and everything it started, directly or not. Each process is visited once, so a parent id
/// that loops back (Windows reuses ids) cannot make this run forever.
pub fn family(procs: &[Proc], root: u32) -> Vec<&Proc> {
    let mut kids: HashMap<u32, Vec<&Proc>> = HashMap::new();
    for p in procs {
        kids.entry(p.parent).or_default().push(p);
    }
    let mut seen: HashSet<u32> = HashSet::from([root]);
    let mut out: Vec<&Proc> = procs.iter().filter(|p| p.pid == root).collect();
    let mut frontier = vec![root];
    while let Some(pid) = frontier.pop() {
        for k in kids.get(&pid).into_iter().flatten() {
            if seen.insert(k.pid) {
                out.push(k);
                frontier.push(k.pid);
            }
        }
    }
    out
}

/// Turns two CPU-time readings into a percentage of one core.
#[derive(Default)]
pub struct CpuMeter {
    last: Option<(u64, u64)>,
}

impl CpuMeter {
    /// `now_ms` is any steady clock in milliseconds. The first call, and a call that comes with no time
    /// passed or with the total having gone down (a process ended), has no figure.
    pub fn percent(&mut self, now_ms: u64, cpu_ms: u64) -> Option<f32> {
        let prev = self.last.replace((now_ms, cpu_ms));
        let (t0, c0) = prev?;
        if now_ms <= t0 || cpu_ms < c0 {
            return None;
        }
        Some((cpu_ms - c0) as f32 * 100.0 / (now_ms - t0) as f32)
    }
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    pub processes: u32,
    pub memory_mb: u32,
    /// Percent of one core since the last look; none on the first look.
    pub cpu_percent: Option<f32>,
    pub memory_budget_mb: u32,
    pub cpu_budget_percent: f32,
    pub over_budget: bool,
}

pub fn view(procs: &[Proc], root: u32, now_ms: u64, meter: &mut CpuMeter) -> View {
    let fam = family(procs, root);
    let bytes: u64 = fam.iter().map(|p| p.working_set_bytes).sum();
    let cpu: u64 = fam.iter().map(|p| p.cpu_ms).sum();
    let memory_mb = (bytes / (1024 * 1024)) as u32;
    let cpu_percent = meter.percent(now_ms, cpu);
    View {
        processes: fam.len() as u32,
        memory_mb,
        cpu_percent,
        memory_budget_mb: MEMORY_BUDGET_MB,
        cpu_budget_percent: CPU_BUDGET_PERCENT,
        over_budget: memory_mb > MEMORY_BUDGET_MB || cpu_percent.is_some_and(|c| c > CPU_BUDGET_PERCENT),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn p(pid: u32, parent: u32, mb: u64, cpu_ms: u64) -> Proc {
        Proc { pid, parent, working_set_bytes: mb * 1024 * 1024, cpu_ms }
    }

    #[test]
    fn counts_the_app_and_everything_it_started_but_nothing_else() {
        let procs = [p(10, 1, 100, 500), p(11, 10, 80, 200), p(12, 11, 20, 50), p(99, 1, 5000, 9999)];
        let mut m = CpuMeter::default();
        let v = view(&procs, 10, 1000, &mut m);
        assert_eq!((v.processes, v.memory_mb), (3, 200));
        assert_eq!(v.cpu_percent, None);
        assert!(!v.over_budget);
    }

    #[test]
    fn a_parent_loop_does_not_hang_or_double_count() {
        let procs = [p(10, 11, 10, 0), p(11, 10, 10, 0)];
        assert_eq!(family(&procs, 10).len(), 2);
    }

    #[test]
    fn cpu_is_a_share_of_one_core_between_two_looks() {
        let mut m = CpuMeter::default();
        assert_eq!(m.percent(0, 1000), None);
        assert_eq!(m.percent(5000, 1050), Some(1.0)); // 50 ms of CPU in 5 s
        assert_eq!(m.percent(5000, 1100), None); // no time passed
        assert_eq!(m.percent(10_000, 1000), None); // total went down
    }

    #[test]
    fn going_over_either_budget_is_flagged() {
        let mut m = CpuMeter::default();
        let big = [p(1, 0, 601, 0)];
        assert!(view(&big, 1, 0, &mut m).over_budget);
        let mut m = CpuMeter::default();
        let busy0 = [p(1, 0, 50, 0)];
        let busy1 = [p(1, 0, 50, 500)];
        view(&busy0, 1, 0, &mut m);
        let v = view(&busy1, 1, 5000, &mut m); // 10 % of a core
        assert_eq!(v.cpu_percent, Some(10.0));
        assert!(v.over_budget);
    }
}
