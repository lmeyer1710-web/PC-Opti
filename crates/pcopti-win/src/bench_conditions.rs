//! What the PC is doing right before a benchmark capture: mains or battery, battery charge, the active power
//! plan and how busy the processor is. Read-only. Anything that cannot be read is left out (`None`), never guessed.

use pcopti_core::bench::Conditions;

/// Power source and battery charge from `GetSystemPowerStatus`.
#[cfg(windows)]
fn power() -> (Option<String>, Option<u8>) {
    use windows_sys::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};
    let mut s: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
    // SAFETY: `s` is a valid out-pointer for the whole call.
    if unsafe { GetSystemPowerStatus(&mut s) } == 0 {
        return (None, None);
    }
    // ACLineStatus: 0 battery, 1 mains, 255 unknown. BatteryFlag 128: no battery. BatteryLifePercent 255: unknown.
    let source = match s.ACLineStatus {
        0 => Some("battery".to_string()),
        1 => Some("ac".to_string()),
        _ => None,
    };
    let pct = (s.BatteryFlag != 128 && s.BatteryLifePercent <= 100).then_some(s.BatteryLifePercent);
    (source, pct)
}

#[cfg(not(windows))]
fn power() -> (Option<String>, Option<u8>) {
    (None, None)
}

/// Processor busy time over about a second, from two `GetSystemTimes` readings.
#[cfg(windows)]
fn cpu_busy_pct() -> Option<f64> {
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::System::Threading::GetSystemTimes;
    fn read() -> Option<(u64, u64, u64)> {
        let z = FILETIME { dwLowDateTime: 0, dwHighDateTime: 0 };
        let (mut idle, mut kernel, mut user) = (z, z, z);
        // SAFETY: three valid out-pointers.
        if unsafe { GetSystemTimes(&mut idle, &mut kernel, &mut user) } == 0 {
            return None;
        }
        let q = |f: FILETIME| ((f.dwHighDateTime as u64) << 32) | f.dwLowDateTime as u64;
        Some((q(idle), q(kernel), q(user)))
    }
    let a = read()?;
    std::thread::sleep(std::time::Duration::from_millis(1000));
    let b = read()?;
    // Kernel time includes idle time.
    let total = b.1.saturating_sub(a.1).checked_add(b.2.saturating_sub(a.2))?;
    if total == 0 {
        return None;
    }
    let idle = b.0.saturating_sub(a.0).min(total);
    Some((1.0 - idle as f64 / total as f64) * 100.0)
}

#[cfg(not(windows))]
fn cpu_busy_pct() -> Option<f64> {
    None
}

/// The conditions right now. Takes about a second (the processor reading).
pub fn read() -> Conditions {
    let (power_source, battery_percent) = power();
    let plan = crate::power_plan::read().ok().and_then(|v| v.active).map(|p| p.name);
    Conditions { power_source, plan, battery_percent, background_cpu_pct: cpu_busy_pct() }.sanitized()
}

#[cfg(test)]
mod tests {
    #[test]
    fn off_windows_nothing_is_guessed() {
        #[cfg(not(windows))]
        {
            let c = super::read();
            assert_eq!((c.power_source, c.battery_percent, c.background_cpu_pct, c.plan), (None, None, None, None));
        }
    }
}
