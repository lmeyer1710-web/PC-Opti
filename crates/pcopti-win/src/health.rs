use crate::system::Raw;
use crate::winreg_impl;
use pcopti_core::parse;
use serde::Serialize;

#[derive(Serialize, Clone, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Finding {
    pub id: &'static str,
    pub area: &'static str,
    pub check: &'static str,
    pub severity: &'static str, // problem | warn | info | ok
    pub detail: String,
    pub fix: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fix_kind: Option<&'static str>, // auto | bios | manual
}

fn f(id: &'static str, area: &'static str, check: &'static str, severity: &'static str, detail: String, fix: &str, kind: Option<&'static str>) -> Finding {
    Finding { id, area, check, severity, detail, fix: fix.into(), fix_kind: kind }
}

/// Real findings from what Windows reports. `today` is "YYYY-MM-DD".
pub fn findings(raw: &Raw, startup_count: usize, today: &str) -> Vec<Finding> {
    let mut out = Vec::new();

    if let Some(g) = &raw.gpu {
        let (cur, max) = (g.current_refresh_rate, g.max_refresh_rate);
        out.push(if max > cur + 1 && cur > 0 {
            f("refresh", "Display", "Refresh rate", "problem", format!("Your display runs at {cur} Hz but supports {max} Hz."), "Windows Settings > System > Display > Advanced display > Choose a refresh rate.", Some("manual"))
        } else {
            f("refresh", "Display", "Refresh rate", "ok", format!("{cur} Hz, the highest this display offers."), "", None)
        });

        let age = parse::days_between(&g.driver_date, today);
        out.push(match age {
            Some(d) if d > 180 => f("driver", "GPU", "GPU driver", "info", format!("The driver is {d} days old."), "Download the latest driver from the GPU maker's site.", Some("manual")),
            Some(d) => f("driver", "GPU", "GPU driver", "ok", format!("Installed {d} days ago or newer."), "", None),
            None => f("driver", "GPU", "GPU driver", "ok", "Installed.".into(), "", None),
        });
    }

    if let Some(m) = raw.mem.first() {
        let running = if m.configured_clock_speed > 0 { m.configured_clock_speed } else { m.speed };
        out.push(if m.speed > 0 && running + 100 < m.speed {
            f("ram-speed", "Memory", "RAM speed", "warn", format!("Your memory is rated {} MT/s but runs at {running}.", m.speed), "In the BIOS, turn on the memory profile (EXPO or XMP).", Some("bios"))
        } else {
            f("ram-speed", "Memory", "RAM speed", "ok", format!("Running at {running} MT/s."), "", None)
        });
        if raw.mem.len() == 1 {
            out.push(f("ram-channels", "Memory", "Dual channel", "info", "Only one memory stick is installed, so memory runs single channel.".into(), "A second matching stick in the right slot roughly doubles memory bandwidth.", Some("manual")));
        }
    }

    out.push(if startup_count > 10 {
        f("startup", "Windows", "Startup programs", "warn", format!("{startup_count} programs start with Windows."), "Task Manager > Startup apps: disable the ones you don't need at sign-in.", Some("manual"))
    } else {
        f("startup", "Windows", "Startup programs", "ok", format!("{startup_count} programs start with Windows."), "", None)
    });

    let total = raw.free_bytes + raw.used_bytes;
    if total > 0 {
        let pct = raw.free_bytes as f64 / total as f64 * 100.0;
        let gb = raw.free_bytes as f64 / 1_073_741_824.0;
        out.push(if pct < 15.0 {
            f("space", "Storage", "Free space on C:", "warn", format!("{gb:.0} GB free ({pct:.0}%). Windows slows down and games fail to update when the drive is nearly full."), "Uninstall unused games or move them to another drive.", Some("manual"))
        } else {
            f("space", "Storage", "Free space on C:", "ok", format!("{gb:.0} GB free ({pct:.0}%)."), "", None)
        });
    }

    if !winreg_impl::is_elevated() {
        out.push(f("admin", "Windows", "Administrator rights", "warn", "PC-Opti isn't running as administrator, so optimizations that change system settings will fail.".into(), "Close PC-Opti, then open it with Run as administrator.", Some("manual")));
    }
    out
}
