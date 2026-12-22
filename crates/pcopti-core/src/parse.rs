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
    if digits.len() < 5 {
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
