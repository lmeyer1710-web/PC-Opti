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
            f("ram-speed", "Memory", "RAM speed", "warn", format!("The speed your memory modules report is {} MT/s, but they run at {running}.", m.speed), "In the BIOS, turn on the memory profile: it is called EXPO on AMD boards and XMP on Intel boards (some boards call it DOCP or A-XMP). Some boards ship with it off on purpose, so this may not be a mistake. Lathe never changes BIOS settings; you do it yourself. Steps: NZXT, \"How to enable XMP and EXPO\" (nzxt.com/blogs/news/how-to-enable-xmp-expo); your motherboard's manual has the exact menu name.", Some("bios"))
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

    // Memory Integrity: Windows turns it on by default from the 13 October 2026 update.
    // Independent tests measured about 5% lower average FPS, up to 10-15% in some games.
    match raw.hvci {
        Some(true) => out.push(f("vbs", "Windows", "Memory Integrity", "info",
            "Memory Integrity (core isolation) is on. It blocks malicious drivers; in tests it cost games about 5% FPS on average, more in some titles.".into(),
            "Your call: Windows Security > Device security > Core isolation details > Memory integrity off, then restart. This removes a protection against kernel malware. Benchmark before and after to see if it matters on your PC.", Some("manual"))),
        Some(false) => out.push(f("vbs", "Windows", "Memory Integrity", "ok", "Off. Windows updates can turn it back on, so this is checked every time.".into(), "", None)),
        None => {}
    }

    // Dual-die X3D chips: games belong on the die with the extra cache. AMD's chipset driver
    // (3D V-Cache Performance Optimizer) and Game Mode steer them there, with the Balanced plan.
    if parse::vcache(&raw.cpu) == parse::VCache::DualDie {
        let plan = parse::power_plan(&raw.plan).unwrap_or_default();
        if !raw.vcache_svc.eq_ignore_ascii_case("Running") {
            out.push(f("x3d-driver", "CPU", "3D V-Cache scheduling", "problem",
                format!("Your {} has the extra cache on one of its two dies, but AMD's 3D V-Cache Performance Optimizer isn't running, so games can land on the slower die.", raw.cpu.trim()),
                "Install the latest AMD chipset driver from amd.com, restart, and keep Game Mode on.", Some("manual")));
        } else if !plan.eq_ignore_ascii_case("Balanced") {
            out.push(f("x3d-driver", "CPU", "3D V-Cache scheduling", "warn",
                format!("The power plan is {plan}. AMD's core parking for dual-die X3D chips is designed around the Balanced plan; other plans can keep games spread over both dies."),
                "Switch to the Balanced plan: Settings > System > Power > Power mode, or run powercfg /s 381b4222-f694-41f0-9685-ff5bb260df2e.", Some("manual")));
        } else {
            out.push(f("x3d-driver", "CPU", "3D V-Cache scheduling", "ok", "AMD's optimizer is running with the Balanced plan.".into(), "", None));
        }
    }

    // Interrupt mode: modern drivers use message-signaled interrupts by default. Only an explicit 0
    // (line-based) is worth flagging; it can cause audio pops and dropped frames.
    if raw.gpu_msi == Some(0) {
        out.push(f("gpu-msi", "GPU", "GPU interrupt mode", "warn",
            "The GPU is set to line-based interrupts instead of message-signaled ones. That can show up as audio crackle or stutter.".into(),
            "Reinstalling the GPU driver usually restores the default. A restart is needed after any change.", Some("manual")));
    }

    if !winreg_impl::is_elevated() {
        out.push(f("admin", "Windows", "Administrator rights", "warn", "PC-Opti isn't running as administrator, so optimizations that change system settings will fail.".into(), "Close PC-Opti, then open it with Run as administrator.", Some("manual")));
    }
    out
}
