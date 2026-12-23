//! Parsers for text Windows gives back, kept here so they can be tested anywhere.

/// "20261218120000.000000-300" (WMI) → "2026-12-18 12:00:00".
pub fn wmi_time(s: &str) -> Option<String> {
    let d = s.get(..14)?;
    if !d.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(format!("{}-{}-{} {}:{}:{}", &d[0..4], &d[4..6], &d[6..8], &d[8..10], &d[10..12], &d[12..14]))
}

/// SMBIOS memory type code → name.
pub fn memory_type(code: u32) -> &'static str {
    match code {
        20 => "DDR",
        21 => "DDR2",
        24 => "DDR3",
        26 => "DDR4",
        34 => "DDR5",
        _ => "RAM",
    }
}

/// "Power Scheme GUID: 381b4222-...  (Balanced)" → "Balanced".
pub fn power_plan(s: &str) -> Option<String> {
    let open = s.rfind('(')?;
    let close = s.rfind(')')?;
    (close > open).then(|| s[open + 1..close].trim().to_string())
}

/// The Windows product name is "Windows 10 ..." even on Windows 11; the build number tells them apart.
pub fn windows_name(product: &str, display_version: &str, build: u32) -> String {
    let product = if build >= 22000 { product.replacen("Windows 10", "Windows 11", 1) } else { product.to_string() };
    if display_version.is_empty() { product } else { format!("{product} {display_version}") }
}

/// Whole days between "YYYY-MM-DD" and "YYYY-MM-DD" (a rough count is enough for "driver is N days old").
pub fn days_between(from: &str, to: &str) -> Option<i64> {
    fn days(s: &str) -> Option<i64> {
        let y: i64 = s.get(0..4)?.parse().ok()?;
        let m: i64 = s.get(5..7)?.parse().ok()?;
        let d: i64 = s.get(8..10)?.parse().ok()?;
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
        let in_month = match m {
            1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
            4 | 6 | 9 | 11 => 30,
            2 if leap => 29,
            2 => 28,
            _ => return None,
        };
        if !(1..=in_month).contains(&d) {
            return None;
        }
        // days since 0000-03-01 (civil-from-days algorithm)
        let (y, m) = if m <= 2 { (y - 1, m + 9) } else { (y, m - 3) };
        Some(365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + d)
    }
    Some(days(to)? - days(from)?)
}

/// Windows reports an NVIDIA driver as "32.0.15.6094"; the version on the box is the
/// last five digits with a dot: "560.94". Other vendors are returned as given.
pub fn gpu_driver_version(vendor_is_nvidia: bool, raw: &str) -> String {
    if !vendor_is_nvidia {
        return raw.to_string();
    }
    let digits: String = raw.split('.').rev().take(2).collect::<Vec<_>>().into_iter().rev().collect::<Vec<_>>().concat();
    // Anything but plain digits (a stray letter or accent) is not a driver number: leave it as given.
    if digits.len() < 5 || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return raw.to_string();
    }
    let last5 = &digits[digits.len() - 5..];
    format!("{}.{}", &last5[..3], &last5[3..])
}

/// What the CPU name says about AMD's 3D V-Cache layout.
#[derive(Debug, PartialEq, Eq)]
pub enum VCache {
    None,
    /// One die with the cache (5800X3D, 7800X3D, 9800X3D): nothing to schedule.
    SingleDie,
    /// Two dies, only one with the cache (7900X3D, 7950X3D, 9900X3D, 9950X3D): Windows must
    /// keep games on the cache die, which AMD's chipset driver and Game Mode handle.
    DualDie,
}

pub fn vcache(cpu: &str) -> VCache {
    let up = cpu.to_uppercase();
    let Some(i) = up.find("X3D") else { return VCache::None };
    let digits: String = up[..i].chars().rev().take_while(|c| c.is_ascii_digit()).collect::<Vec<_>>().into_iter().rev().collect();
    // Model numbers ending in 900 or 950 are the 12- and 16-core parts with two dies.
    if digits.len() == 4 && (digits.ends_with("900") || digits.ends_with("950")) {
        VCache::DualDie
    } else {
        VCache::SingleDie
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wmi_time_reads_the_14_digit_stamp_and_refuses_anything_else() {
        assert_eq!(wmi_time("20261218120000.000000-300").as_deref(), Some("2026-12-18 12:00:00"));
        for bad in ["", "2026", "2026121812000", "2026121812000x.000000-300", "abcdefghijklmn", "é2026121812000"] {
            assert_eq!(wmi_time(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn power_plan_needs_a_closed_pair_of_brackets_in_order() {
        assert_eq!(power_plan("Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)").as_deref(), Some("Balanced"));
        assert_eq!(power_plan("x (High performance) "), Some("High performance".into()));
        for bad in ["", "no brackets", ") then (", "(open only", "close only)"] {
            assert_eq!(power_plan(bad), None, "{bad:?}");
        }
        // Non-ASCII text next to the brackets must not panic.
        assert_eq!(power_plan("Energiesparplan (Ausbalanciert é)").as_deref(), Some("Ausbalanciert é"));
    }

    #[test]
    fn days_between_counts_whole_days_and_rejects_garbage() {
        assert_eq!(days_between("2026-12-01", "2026-12-22"), Some(21));
        assert_eq!(days_between("2026-12-22", "2026-12-01"), Some(-21));
        assert_eq!(days_between("2028-02-28", "2028-03-01"), Some(2), "a leap year");
        assert_eq!(days_between("2026-02-28", "2026-03-01"), Some(1));
        for bad in ["", "2026", "20261201", "abcd-ef-gh", "2026-13-01", "2026-00-10", "2026-12-00", "2026-12-32", "é026-12-01"] {
            assert_eq!(days_between(bad, "2026-12-22"), None, "{bad:?}");
            assert_eq!(days_between("2026-12-22", bad), None, "{bad:?}");
        }
    }

    #[test]
    fn an_nvidia_driver_string_becomes_the_number_on_the_box() {
        assert_eq!(gpu_driver_version(true, "32.0.15.6094"), "560.94");
        assert_eq!(gpu_driver_version(true, "31.0.15.9559"), "595.59");
        assert_eq!(gpu_driver_version(false, "32.0.15.6094"), "32.0.15.6094");
        // Too short or odd: returned as given, never a panic.
        for raw in ["", "1", "1.2", "32.0.15", "a.b.c.d", "32.0.15.é9594", "é.é.é.éé"] {
            let _ = gpu_driver_version(true, raw);
        }
        assert_eq!(gpu_driver_version(true, "7.12"), "7.12");
    }

    #[test]
    fn windows_name_tells_11_from_10_by_build() {
        assert_eq!(windows_name("Windows 10 Pro", "25H2", 26200), "Windows 11 Pro 25H2");
        assert_eq!(windows_name("Windows 10 Pro", "22H2", 19045), "Windows 10 Pro 22H2");
        assert_eq!(windows_name("Windows 10 Pro", "", 22000), "Windows 11 Pro");
        assert_eq!(windows_name("", "", 0), "");
    }

    #[test]
    fn memory_type_and_vcache_handle_the_unknown() {
        assert_eq!(memory_type(34), "DDR5");
        assert_eq!(memory_type(0), "RAM");
        assert_eq!(memory_type(u32::MAX), "RAM");
        assert_eq!(vcache("AMD Ryzen 7 7800X3D 8-Core Processor"), VCache::SingleDie);
        assert_eq!(vcache("AMD Ryzen 9 7950X3D 16-Core Processor"), VCache::DualDie);
        assert_eq!(vcache("AMD Ryzen 9 9900x3d"), VCache::DualDie);
        for other in ["", "Intel Core i9-14900K", "X3D", "é X3D", "Ryzen X3D 5"] {
            let _ = vcache(other);
        }
        assert_eq!(vcache("Intel Core i9-14900K"), VCache::None);
    }
}
