//! Reads Windows' PhysicalDisk performance counters for the drive latency timeline: average
//! seconds per read and per write, and reads and writes per second (to tell an idle interval from
//! a fast one). Through the PDH API: no driver, no administrator rights, no child process.

use pcopti_core::drivelat::{is_real_drive, DriveSample, Sample};

/// An open counter query. Rate counters need two readings, so the first `read` after `new`
/// returns nothing; every later one covers the time since the one before.
pub struct Reader {
    imp: imp::Inner,
}

impl Reader {
    pub fn new() -> Result<Reader, String> {
        Ok(Reader { imp: imp::Inner::new()? })
    }
    /// One reading stamped `unix_secs`; `None` only for the priming one. A reading with no usable
    /// drive is an error, so the caller can tell "no drives yet" from "counters not working".
    pub fn read(&mut self, unix_secs: u64) -> Result<Option<Sample>, String> {
        self.imp.read(unix_secs)
    }
}

/// Microseconds from seconds, or `None` if the kind of I/O did not happen (rate 0 or missing).
fn latency_us(seconds: Option<f64>, per_sec: Option<f64>) -> Option<u32> {
    let (s, r) = (seconds?, per_sec?);
    (r > 0.0 && s.is_finite() && s >= 0.0).then(|| (s * 1_000_000.0).round().min(u32::MAX as f64) as u32)
}

/// Builds a sample from the four counters' per-drive values.
fn assemble(unix_secs: u64, rl: &[(String, f64)], wl: &[(String, f64)], rr: &[(String, f64)], wr: &[(String, f64)]) -> Sample {
    let get = |v: &[(String, f64)], n: &str| v.iter().find(|(k, _)| k == n).map(|(_, x)| *x);
    let mut names: Vec<&String> = rl.iter().chain(wl).chain(rr).chain(wr).map(|(k, _)| k).filter(|k| is_real_drive(k)).collect();
    names.sort();
    names.dedup();
    let drives = names.into_iter().map(|n| DriveSample { drive: n.clone(), read_us: latency_us(get(rl, n), get(rr, n)), write_us: latency_us(get(wl, n), get(wr, n)) }).collect();
    Sample { t: unix_secs, drives }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use windows_sys::Win32::System::Performance::*;

    pub struct Inner {
        query: isize,
        read_lat: isize,
        write_lat: isize,
        reads: isize,
        writes: isize,
        primed: bool,
    }

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    impl Inner {
        pub fn new() -> Result<Inner, String> {
            let mut query = 0isize;
            // SAFETY: plain PDH calls with valid out-pointers; the query is closed in Drop.
            let rc = unsafe { PdhOpenQueryW(std::ptr::null(), 0, &mut query) };
            if rc != 0 {
                return Err(format!("Windows would not open its performance counters (code {rc:#x})."));
            }
            let mut me = Inner { query, read_lat: 0, write_lat: 0, reads: 0, writes: 0, primed: false };
            for (slot, path) in [
                (&mut me.read_lat, r"\PhysicalDisk(*)\Avg. Disk sec/Read"),
                (&mut me.write_lat, r"\PhysicalDisk(*)\Avg. Disk sec/Write"),
                (&mut me.reads, r"\PhysicalDisk(*)\Disk Reads/sec"),
                (&mut me.writes, r"\PhysicalDisk(*)\Disk Writes/sec"),
            ] {
                let p = wide(path);
                let rc = unsafe { PdhAddEnglishCounterW(query, p.as_ptr(), 0, slot) };
                if rc != 0 {
                    return Err(format!("Windows has no disk counter {path} (code {rc:#x})."));
                }
            }
            Ok(me)
        }

        /// (instance name, value) for every instance whose reading is valid.
        fn values(counter: isize) -> Vec<(String, f64)> {
            let (mut size, mut count) = (0u32, 0u32);
            let rc = unsafe { PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &mut size, &mut count, std::ptr::null_mut()) };
            if rc != PDH_MORE_DATA || size == 0 {
                return vec![];
            }
            // u64 elements keep the buffer aligned for the item structs.
            let mut buf = vec![0u64; (size as usize).div_ceil(8)];
            let items = buf.as_mut_ptr().cast::<PDH_FMT_COUNTERVALUE_ITEM_W>();
            let rc = unsafe { PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &mut size, &mut count, items) };
            if rc != 0 {
                return vec![];
            }
            let mut out = Vec::new();
            for i in 0..count as usize {
                // SAFETY: Windows filled `count` items inside `buf`; names point into the same buffer.
                let item = unsafe { &*items.add(i) };
                // PDH reports a good value as VALID_DATA, or as NEW_DATA for a counter read for the first time.
                if !(item.FmtValue.CStatus == PDH_CSTATUS_VALID_DATA || item.FmtValue.CStatus == PDH_CSTATUS_NEW_DATA) || item.szName.is_null() {
                    continue;
                }
                let mut len = 0;
                while unsafe { *item.szName.add(len) } != 0 && len < 256 {
                    len += 1;
                }
                let name = String::from_utf16_lossy(unsafe { std::slice::from_raw_parts(item.szName, len) });
                out.push((name, unsafe { item.FmtValue.Anonymous.doubleValue }));
            }
            out
        }

        pub fn read(&mut self, unix_secs: u64) -> Result<Option<Sample>, String> {
            let rc = unsafe { PdhCollectQueryData(self.query) };
            if rc != 0 {
                return Err(format!("Windows would not read its disk counters (code {rc:#x})."));
            }
            if !self.primed {
                self.primed = true;
                return Ok(None);
            }
            let s = assemble(unix_secs, &Self::values(self.read_lat), &Self::values(self.write_lat), &Self::values(self.reads), &Self::values(self.writes));
            if s.drives.is_empty() {
                return Err("Windows returned no usable disk readings.".into());
            }
            Ok(Some(s))
        }
    }

    impl Drop for Inner {
        fn drop(&mut self) {
            unsafe { PdhCloseQuery(self.query) };
        }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::*;
    pub struct Inner;
    impl Inner {
        pub fn new() -> Result<Inner, String> {
            Err(crate::NOT_WINDOWS.into())
        }
        pub fn read(&mut self, _: u64) -> Result<Option<Sample>, String> {
            Err(crate::NOT_WINDOWS.into())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v(items: &[(&str, f64)]) -> Vec<(String, f64)> {
        items.iter().map(|(k, x)| (k.to_string(), *x)).collect()
    }

    #[test]
    fn latency_needs_io_to_have_happened() {
        assert_eq!(latency_us(Some(0.0042), Some(120.0)), Some(4200));
        assert_eq!(latency_us(Some(0.0), Some(0.0)), None, "no reads this interval is not 0 ms");
        assert_eq!(latency_us(Some(0.5), None), None);
        assert_eq!(latency_us(None, Some(5.0)), None);
        assert_eq!(latency_us(Some(f64::NAN), Some(5.0)), None);
        assert_eq!(latency_us(Some(-1.0), Some(5.0)), None);
    }

    #[test]
    fn a_sample_joins_the_four_counters_per_drive_and_drops_the_total() {
        let s = assemble(
            100,
            &v(&[("0 C:", 0.001), ("1 D:", 0.0), ("_Total", 0.001)]),
            &v(&[("0 C:", 0.002), ("1 D:", 0.0), ("_Total", 0.002)]),
            &v(&[("0 C:", 50.0), ("1 D:", 0.0), ("_Total", 50.0)]),
            &v(&[("0 C:", 0.0), ("1 D:", 0.0), ("_Total", 0.0)]),
        );
        assert_eq!(s.t, 100);
        assert_eq!(s.drives.len(), 2);
        assert_eq!(s.drives[0], DriveSample { drive: "0 C:".into(), read_us: Some(1000), write_us: None });
        assert_eq!(s.drives[1], DriveSample { drive: "1 D:".into(), read_us: None, write_us: None });
    }

    #[test]
    #[cfg(not(windows))]
    fn off_windows_there_is_no_reader() {
        assert!(Reader::new().is_err());
    }
}
