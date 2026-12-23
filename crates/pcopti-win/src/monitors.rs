//! The monitors that are switched on: resolution, refresh rate and whether HDR is on, read from Windows'
//! display configuration (the same source as Settings > Display), and, for the screen on this PC only, the raw
//! EDID bytes of one monitor.
//!
//! Read-only. Nothing here changes a display setting, and nothing here ever edits an EDID.
//!
//! Privacy: the facts sent to a scan carry numbers only (how many monitors, size, refresh rate, HDR on or off),
//! numbered `display-1`, `display-2`. A monitor's name, its maker's code and its serial number are inside the
//! EDID and the device path; `edid_bytes` hands them to the screen on this PC and nothing else, and `facts`
//! never sees them.
//!
//! Honest limits:
//! - HDR is read from the "advanced color" state. Windows sets the same state for wide-colour SDR, so HDR counts
//!   as on only when advanced colour is on and wide colour is not what is being enforced. Newer Windows 11
//!   builds have a second, more exact query; this reader does not use it yet.
//! - A monitor the driver does not describe has no refresh rate: that is `None`, never 0.
//! - The highest rate is read from the modes Windows lists for the monitor (the same list as Settings > Display >
//!   Advanced display), at the size the monitor runs now. It is what the driver and the monitor report, not a
//!   promise that a cable or a port can carry it.

use serde_json::{json, Value};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hdr {
    On,
    Off,
    /// The monitor or the driver does not offer HDR.
    Unsupported,
    /// Windows would not say (an older Windows, or the query failed).
    Unknown,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Monitor {
    pub width: u32,
    pub height: u32,
    /// Refresh rate in thousandths of a hertz (143 981 = 143.981 Hz), if the driver reports one.
    pub refresh_millihz: Option<u32>,
    /// The highest refresh rate (thousandths of a hertz) Windows lists for this monitor at the size it is running
    /// now, if it could be read. Lower sizes can list higher rates; those are not counted, so the two numbers
    /// can be compared.
    pub max_refresh_millihz: Option<u32>,
    pub hdr: Hdr,
    /// Windows' device path for the monitor, kept only so its EDID can be found. Never put in a fact.
    pub device_path: String,
}

/// A rational refresh rate (numerator / denominator Hz) in millihertz. A zero part means "not reported".
pub fn refresh_millihz(numerator: u32, denominator: u32) -> Option<u32> {
    if numerator == 0 || denominator == 0 {
        return None;
    }
    let v = (numerator as u64 * 1000 + denominator as u64 / 2) / denominator as u64;
    u32::try_from(v).ok().filter(|v| *v > 0)
}

/// Windows' advanced-colour bits: 1 = supported, 2 = enabled, 4 = wide colour enforced.
pub fn hdr_from_bits(bits: u32) -> Hdr {
    let (supported, enabled, wide_enforced) = (bits & 1 != 0, bits & 2 != 0, bits & 4 != 0);
    if !supported && !enabled {
        Hdr::Unsupported
    } else if enabled && !wide_enforced {
        Hdr::On
    } else {
        Hdr::Off
    }
}

/// The registry key under HKLM that holds a monitor's EDID, from its device path:
/// `\\?\DISPLAY#GSM5B09#5&2b8e6a8&0&UID4352#{e6f07b5f-...}` becomes
/// `SYSTEM\CurrentControlSet\Enum\DISPLAY\GSM5B09\5&2b8e6a8&0&UID4352`.
pub fn edid_key(device_path: &str) -> Option<String> {
    let p = device_path
        .trim_start_matches(r"\\?\")
        .trim_start_matches(r"\\.\");
    let mut parts = p.split('#');
    let (class, model, instance) = (parts.next()?, parts.next()?, parts.next()?);
    let ok = |s: &str| {
        !s.is_empty()
            && s.chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '&' | '_' | '-'))
    };
    if !class.eq_ignore_ascii_case("DISPLAY") || !ok(model) || !ok(instance) {
        return None;
    }
    Some(format!(
        r"SYSTEM\CurrentControlSet\Enum\DISPLAY\{model}\{instance}"
    ))
}

/// The facts for the scan: numbers and on/off only. Blank readings are `not_set` or `unsupported`, never 0.
pub fn facts(monitors: &[Monitor], now: &str) -> Vec<Value> {
    let src = "win32:QueryDisplayConfig";
    let fact = |id: String, value: Value, state: &str| json!({"id": id, "value": value, "state": state, "source": src, "readAt": now, "observedAt": null, "privacy": "send", "policy": null, "note": null});
    let mut out = vec![fact("display.count".into(), json!(monitors.len()), "ok")];
    for (i, m) in monitors.iter().enumerate() {
        let n = i + 1;
        out.push(fact(
            format!("display.width#display-{n}"),
            json!(m.width),
            "ok",
        ));
        out.push(fact(
            format!("display.height#display-{n}"),
            json!(m.height),
            "ok",
        ));
        match m.refresh_millihz {
            Some(r) => out.push(fact(
                format!("display.refresh_millihz#display-{n}"),
                json!(r),
                "ok",
            )),
            None => out.push(fact(
                format!("display.refresh_millihz#display-{n}"),
                Value::Null,
                "not_set",
            )),
        }
        match m.max_refresh_millihz {
            Some(r) => out.push(fact(format!("display.max_refresh_millihz#display-{n}"), json!(r), "ok")),
            None => out.push(fact(format!("display.max_refresh_millihz#display-{n}"), Value::Null, "not_set")),
        }
        let hdr = format!("display.hdr#display-{n}");
        out.push(match m.hdr {
            Hdr::On => fact(hdr, json!("on"), "ok"),
            Hdr::Off => fact(hdr, json!("off"), "ok"),
            Hdr::Unsupported => fact(hdr, Value::Null, "unsupported"),
            Hdr::Unknown => fact(hdr, Value::Null, "not_set"),
        });
    }
    out
}

/// The facts for a failed read: one `display.count` that says why, so the scan lists it as not checked.
pub fn failed_facts(now: &str) -> Vec<Value> {
    vec![
        json!({"id": "display.count", "value": null, "state": "error", "source": "win32:QueryDisplayConfig", "readAt": now, "observedAt": null, "privacy": "send", "policy": null, "note": null}),
    ]
}

#[cfg(windows)]
mod imp {
    use super::*;
    use std::mem::size_of;
    use windows_sys::Win32::Devices::Display::*;

    const QDC_ONLY_ACTIVE_PATHS: u32 = 0x0000_0002;
    // GetDisplayConfigBufferSizes and QueryDisplayConfig return a Win32 error code (u32); DisplayConfigGetDeviceInfo returns an i32.
    const ERROR_SUCCESS: u32 = 0;
    const ERROR_INSUFFICIENT_BUFFER: u32 = 122;

    /// Active monitors, in the order Windows lists them.
    pub fn read() -> Result<Vec<Monitor>, String> {
        // The set of displays can change between asking for the size and asking for the data; ask again.
        for _ in 0..3 {
            let (mut paths_n, mut modes_n) = (0u32, 0u32);
            let r = unsafe {
                GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &mut paths_n, &mut modes_n)
            };
            if r != ERROR_SUCCESS {
                return Err(format!("Windows would not list the displays (code {r})."));
            }
            let mut paths: Vec<DISPLAYCONFIG_PATH_INFO> =
                vec![unsafe { std::mem::zeroed() }; paths_n as usize];
            let mut modes: Vec<DISPLAYCONFIG_MODE_INFO> =
                vec![unsafe { std::mem::zeroed() }; modes_n as usize];
            let r = unsafe {
                QueryDisplayConfig(
                    QDC_ONLY_ACTIVE_PATHS,
                    &mut paths_n,
                    paths.as_mut_ptr(),
                    &mut modes_n,
                    modes.as_mut_ptr(),
                    std::ptr::null_mut(),
                )
            };
            if r == ERROR_INSUFFICIENT_BUFFER {
                continue;
            }
            if r != ERROR_SUCCESS {
                return Err(format!(
                    "Windows would not describe the displays (code {r})."
                ));
            }
            paths.truncate(paths_n as usize);
            modes.truncate(modes_n as usize);
            return Ok(paths.iter().filter_map(|p| monitor_of(p, &modes)).collect());
        }
        Err("The set of displays kept changing.".into())
    }

    fn monitor_of(
        p: &DISPLAYCONFIG_PATH_INFO,
        modes: &[DISPLAYCONFIG_MODE_INFO],
    ) -> Option<Monitor> {
        // The desktop size is in the source mode this path points at.
        let idx = unsafe { p.sourceInfo.Anonymous.modeInfoIdx } as usize;
        let mode = modes
            .get(idx)
            .filter(|m| m.infoType == DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE)?;
        let src = unsafe { mode.Anonymous.sourceMode };
        let r = p.targetInfo.refreshRate;
        Some(Monitor {
            width: src.width,
            height: src.height,
            refresh_millihz: refresh_millihz(r.Numerator, r.Denominator),
            max_refresh_millihz: max_refresh_millihz(p, src.width, src.height),
            hdr: hdr_of(p),
            device_path: device_path_of(p).unwrap_or_default(),
        })
    }

    /// The highest refresh rate Windows lists for this monitor at `width` x `height`. `None` if the list cannot be read.
    fn max_refresh_millihz(p: &DISPLAYCONFIG_PATH_INFO, width: u32, height: u32) -> Option<u32> {
        use windows_sys::Win32::Graphics::Gdi::{EnumDisplaySettingsW, DEVMODEW};
        // The display's Windows name (`\\.\DISPLAY1`) comes from the source of this path.
        let mut name: DISPLAYCONFIG_SOURCE_DEVICE_NAME = unsafe { std::mem::zeroed() };
        name.header.r#type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
        name.header.size = size_of::<DISPLAYCONFIG_SOURCE_DEVICE_NAME>() as u32;
        name.header.adapterId = p.sourceInfo.adapterId;
        name.header.id = p.sourceInfo.id;
        if unsafe { DisplayConfigGetDeviceInfo(&mut name.header) } != 0 {
            return None;
        }
        // Without the "raw modes" flag, only modes this display supports are listed.
        let mut best: Option<u32> = None;
        for i in 0..4096u32 {
            let mut dm: DEVMODEW = unsafe { std::mem::zeroed() };
            dm.dmSize = size_of::<DEVMODEW>() as u16;
            if unsafe { EnumDisplaySettingsW(name.viewGdiDeviceName.as_ptr(), i, &mut dm) } == 0 {
                break;
            }
            // 0 and 1 mean "the hardware default"; not a rate.
            if dm.dmPelsWidth == width && dm.dmPelsHeight == height && dm.dmDisplayFrequency > 1 {
                best = best.max(Some(dm.dmDisplayFrequency));
            }
        }
        best.map(|hz| hz.saturating_mul(1000))
    }

    fn hdr_of(p: &DISPLAYCONFIG_PATH_INFO) -> Hdr {
        let mut info: DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO = unsafe { std::mem::zeroed() };
        info.header.r#type = DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO;
        info.header.size = size_of::<DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO>() as u32;
        info.header.adapterId = p.targetInfo.adapterId;
        info.header.id = p.targetInfo.id;
        let r = unsafe { DisplayConfigGetDeviceInfo(&mut info.header) };
        if r != 0 {
            return Hdr::Unknown;
        }
        hdr_from_bits(unsafe { info.Anonymous.value })
    }

    fn device_path_of(p: &DISPLAYCONFIG_PATH_INFO) -> Option<String> {
        let mut name: DISPLAYCONFIG_TARGET_DEVICE_NAME = unsafe { std::mem::zeroed() };
        name.header.r#type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
        name.header.size = size_of::<DISPLAYCONFIG_TARGET_DEVICE_NAME>() as u32;
        name.header.adapterId = p.targetInfo.adapterId;
        name.header.id = p.targetInfo.id;
        let r = unsafe { DisplayConfigGetDeviceInfo(&mut name.header) };
        if r != 0 {
            return None;
        }
        let len = name
            .monitorDevicePath
            .iter()
            .position(|c| *c == 0)
            .unwrap_or(name.monitorDevicePath.len());
        Some(String::from_utf16_lossy(&name.monitorDevicePath[..len]))
    }

    /// The raw EDID of a monitor from its device path. Read-only; for the screen on this PC, never for a scan.
    pub fn edid_bytes(device_path: &str) -> Result<Vec<u8>, String> {
        use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};
        let key = edid_key(device_path).ok_or("That is not a monitor path.")?;
        let k = RegKey::predef(HKEY_LOCAL_MACHINE)
            .open_subkey(format!(r"{key}\Device Parameters"))
            .map_err(|_| "Windows keeps no EDID for this monitor.".to_string())?;
        let v = k
            .get_raw_value("EDID")
            .map_err(|_| "Windows keeps no EDID for this monitor.".to_string())?;
        Ok(v.bytes)
    }
}

/// Active monitors. Off Windows there are none to read.
#[cfg(windows)]
pub fn read() -> Result<Vec<Monitor>, String> {
    imp::read()
}
#[cfg(not(windows))]
pub fn read() -> Result<Vec<Monitor>, String> {
    Err("Reading displays needs Windows.".into())
}

/// The raw EDID bytes of one monitor, by the `device_path` from `read`. Local screen only.
#[cfg(windows)]
pub fn edid_bytes(device_path: &str) -> Result<Vec<u8>, String> {
    imp::edid_bytes(device_path)
}
#[cfg(not(windows))]
pub fn edid_bytes(_device_path: &str) -> Result<Vec<u8>, String> {
    Err("Reading an EDID needs Windows.".into())
}

/// One monitor as the Monitor screen shows it: what Windows runs it at, next to what its table says it can do.
/// Local screen only: it carries the monitor's name and maker, so it never goes into a scan fact.
#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MonitorEntry {
    pub width: u32,
    pub height: u32,
    pub current_hz: Option<f32>,
    /// The table's view, or `None` with `note` saying why it couldn't be read.
    pub view: Option<pcopti_core::edid::MonitorView>,
    pub note: Option<String>,
}

/// Pair each monitor with its parsed table. `read_edid` fetches the raw bytes for a device path.
pub fn entries(
    list: Vec<Monitor>,
    read_edid: impl Fn(&str) -> Result<Vec<u8>, String>,
) -> Vec<MonitorEntry> {
    use pcopti_core::edid;
    list.into_iter()
        .map(|m| {
            let current_hz = m.refresh_millihz.map(|r| r as f32 / 1000.0);
            let parsed = read_edid(&m.device_path).and_then(|b| {
                edid::parse(&b)
                    .map_err(|e| format!("The monitor's table could not be read ({e:?})."))
            });
            match parsed {
                Ok(info) => MonitorEntry {
                    width: m.width,
                    height: m.height,
                    current_hz,
                    view: Some(edid::view(&info, m.width, m.height, m.refresh_millihz)),
                    note: None,
                },
                Err(note) => MonitorEntry {
                    width: m.width,
                    height: m.height,
                    current_hz,
                    view: None,
                    note: Some(note),
                },
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mon(w: u32, h: u32, r: Option<u32>, hdr: Hdr) -> Monitor {
        Monitor {
            width: w,
            height: h,
            refresh_millihz: r,
            max_refresh_millihz: r.map(|v| v.div_ceil(1000) * 1000),
            hdr,
            device_path: r"\\?\DISPLAY#GSM5B09#5&2b8e6a8&0&UID4352#{e6f07b5f}".into(),
        }
    }

    #[test]
    fn refresh_rates_are_rounded_to_thousandths_and_zero_parts_are_not_reported() {
        assert_eq!(refresh_millihz(144000, 1000), Some(144000));
        assert_eq!(refresh_millihz(143981, 1000), Some(143981));
        assert_eq!(refresh_millihz(60000, 1001), Some(59940));
        assert_eq!(refresh_millihz(0, 1), None);
        assert_eq!(refresh_millihz(60, 0), None);
    }

    #[test]
    fn hdr_is_on_only_when_advanced_colour_is_on_and_wide_colour_is_not_what_is_enforced() {
        assert_eq!(hdr_from_bits(0), Hdr::Unsupported);
        assert_eq!(hdr_from_bits(1), Hdr::Off); // supported, not enabled
        assert_eq!(hdr_from_bits(1 | 2), Hdr::On);
        assert_eq!(hdr_from_bits(1 | 2 | 4), Hdr::Off); // wide-colour SDR
    }

    #[test]
    fn the_edid_key_comes_from_the_device_path_and_a_bad_path_gives_none() {
        assert_eq!(
            edid_key(
                r"\\?\DISPLAY#GSM5B09#5&2b8e6a8&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}"
            )
            .as_deref(),
            Some(r"SYSTEM\CurrentControlSet\Enum\DISPLAY\GSM5B09\5&2b8e6a8&0&UID4352")
        );
        assert_eq!(edid_key(r"\\?\USB#VID_1234#abc#{x}"), None);
        assert_eq!(edid_key(r"\\?\DISPLAY#..\..#abc#{x}"), None);
        assert_eq!(edid_key("DISPLAY"), None);
        assert_eq!(edid_key(""), None);
    }

    #[test]
    fn facts_carry_numbers_only_and_blank_readings_are_never_zero() {
        let f = facts(
            &[
                mon(2560, 1440, Some(143981), Hdr::On),
                mon(1920, 1080, None, Hdr::Unsupported),
            ],
            "2026-12-22T12:00:00Z",
        );
        let by = |id: &str| f.iter().find(|x| x["id"] == id).unwrap();
        assert_eq!(by("display.count")["value"], 2);
        assert_eq!(by("display.width#display-1")["value"], 2560);
        assert_eq!(by("display.refresh_millihz#display-1")["value"], 143981);
        assert_eq!(by("display.hdr#display-1")["value"], "on");
        assert_eq!(by("display.max_refresh_millihz#display-1")["value"], 144000);
        assert_eq!(by("display.max_refresh_millihz#display-2")["state"], "not_set");
        assert!(by("display.max_refresh_millihz#display-2")["value"].is_null());
        assert_eq!(by("display.refresh_millihz#display-2")["state"], "not_set");
        assert!(by("display.refresh_millihz#display-2")["value"].is_null());
        assert_eq!(by("display.hdr#display-2")["state"], "unsupported");
        let text = serde_json::to_string(&f).unwrap();
        for private in ["GSM5B09", "UID4352", "DISPLAY#", "e6f07b5f"] {
            assert!(!text.contains(private), "{private} must not reach a fact");
        }
    }

    #[test]
    fn a_failed_read_is_one_error_fact_so_the_scan_says_not_checked() {
        let f = failed_facts("2026-12-22T12:00:00Z");
        assert_eq!(f.len(), 1);
        assert_eq!(f[0]["state"], "error");
    }

    #[test]
    fn an_unreadable_table_gives_a_note_and_keeps_the_current_numbers() {
        let m = Monitor {
            width: 1920,
            height: 1080,
            refresh_millihz: Some(60_000),
            max_refresh_millihz: None,
            hdr: Hdr::Off,
            device_path: "x".into(),
        };
        let e = entries(vec![m], |_| {
            Err("Windows keeps no EDID for this monitor.".into())
        });
        assert!(e[0].view.is_none());
        assert_eq!(e[0].current_hz, Some(60.0));
        assert!(e[0].note.as_deref().unwrap().contains("EDID"));
    }

    #[test]
    fn junk_bytes_are_refused_with_a_note() {
        let m = Monitor {
            width: 1920,
            height: 1080,
            refresh_millihz: None,
            max_refresh_millihz: None,
            hdr: Hdr::Unknown,
            device_path: "x".into(),
        };
        let e = entries(vec![m], |_| Ok(vec![7u8; 128]));
        assert!(e[0].view.is_none() && e[0].note.is_some() && e[0].current_hz.is_none());
    }
}
