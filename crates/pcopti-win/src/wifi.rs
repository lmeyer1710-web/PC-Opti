//! Reads the Wi-Fi radio for the radar: the connected network's live signal and the networks around.
//!
//! Uses the Windows WLAN API directly (no PowerShell, no admin). It only reads: the one thing it asks the
//! adapter to do is a fresh scan, which Windows already does by itself every minute or so. A scan is asked for
//! at most every `SCAN_EVERY` looks, because scanning briefly pauses traffic on some adapters.

use pcopti_core::radar_view::{Radar, Raw, Snapshot};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

/// Looks between two scan requests. The radar looks once a second.
pub const SCAN_EVERY: u32 = 15;

/// A gap longer than this between two looks means the radar screen was closed; the detector counts one reading
/// per second, so it starts learning again rather than treating the gap as a calm stretch.
const MAX_GAP: Duration = Duration::from_secs(3);

/// The radar for the whole app run: aliases stay stable, and looks are counted to pace the scans.
pub struct Session {
    radar: Radar,
    last: Option<Instant>,
    looks: u32,
}

impl Session {
    pub fn new() -> Session {
        Session { radar: Radar::new(), last: None, looks: 0 }
    }

    /// One look. `read` gets `true` when a fresh scan should be asked for.
    pub fn look(&mut self, now: Instant, read: impl FnOnce(bool) -> Raw, at: &str) -> Snapshot {
        if self.last.is_some_and(|l| now.duration_since(l) > MAX_GAP) {
            self.radar.calibrate();
        }
        self.last = Some(now);
        let scan = self.looks % SCAN_EVERY == 0;
        self.looks = self.looks.wrapping_add(1);
        self.radar.update(read(scan), at)
    }

    pub fn calibrate(&mut self) {
        self.radar.calibrate();
    }

    pub fn set_sensitivity(&mut self, s: u8) {
        self.radar.set_sensitivity(s);
    }
}

impl Default for Session {
    fn default() -> Self {
        Session::new()
    }
}

static SESSION: OnceLock<Mutex<Session>> = OnceLock::new();

fn session() -> std::sync::MutexGuard<'static, Session> {
    SESSION.get_or_init(|| Mutex::new(Session::new())).lock().unwrap_or_else(|e| e.into_inner())
}

/// What the Tauri commands call: one look at the real radio.
pub fn sample() -> Snapshot {
    session().look(Instant::now(), read, &crate::now_local())
}

pub fn calibrate() {
    session().calibrate()
}

pub fn set_sensitivity(s: u8) {
    session().set_sensitivity(s)
}

#[cfg(not(windows))]
pub fn read(_scan: bool) -> Raw {
    Raw::Error(crate::NOT_WINDOWS.into())
}

#[cfg(windows)]
pub fn read(scan: bool) -> Raw {
    imp::read(scan)
}

/// Turns a WLAN API error code into what the screen should say.
/// Unverified on real hardware: ERROR_ACCESS_DENIED (5) is how Windows 11 24H2 refuses network lists while
/// location access is off. Anything unknown fails closed as an error, never as "still".
pub fn classify(code: u32) -> Raw {
    match code {
        5 => Raw::NeedsLocation,
        // ERROR_SERVICE_NOT_ACTIVE: the WLAN AutoConfig service is not running (no Wi-Fi, or Wi-Fi turned off).
        1062 => Raw::NoRadio,
        other => Raw::Error(format!("WLAN error {other}")),
    }
}

#[cfg(windows)]
mod imp {
    use super::classify;
    use pcopti_core::radar_view::{Raw, RawAp};
    use std::ffi::c_void;
    use std::ptr::{null, null_mut};
    use windows_sys::Win32::Foundation::{ERROR_SUCCESS, HANDLE};
    use windows_sys::Win32::NetworkManagement::WiFi::*;

    /// Closes the WLAN handle however the function leaves.
    struct Handle(HANDLE);
    impl Drop for Handle {
        fn drop(&mut self) {
            unsafe { WlanCloseHandle(self.0, null()) };
        }
    }
    /// Frees memory the WLAN API allocated.
    struct Mem(*mut c_void);
    impl Drop for Mem {
        fn drop(&mut self) {
            if !self.0.is_null() {
                unsafe { WlanFreeMemory(self.0) };
            }
        }
    }

    pub fn read(scan: bool) -> Raw {
        match read_inner(scan) {
            Ok(r) => r,
            Err(code) => classify(code),
        }
    }

    fn read_inner(scan: bool) -> Result<Raw, u32> {
        unsafe {
            let mut negotiated = 0u32;
            let mut raw_handle: HANDLE = 0 as HANDLE;
            let rc = WlanOpenHandle(2, null(), &mut negotiated, &mut raw_handle);
            if rc != ERROR_SUCCESS {
                return Err(rc);
            }
            let handle = Handle(raw_handle);

            let mut list: *mut WLAN_INTERFACE_INFO_LIST = null_mut();
            let rc = WlanEnumInterfaces(handle.0, null(), &mut list);
            if rc != ERROR_SUCCESS {
                return Err(rc);
            }
            let _list_mem = Mem(list as *mut c_void);
            if (*list).dwNumberOfItems == 0 {
                return Ok(Raw::NoRadio);
            }
            // The first adapter is the one measured; most PCs have exactly one.
            let info = &*(*list).InterfaceInfo.as_ptr();
            let guid = info.InterfaceGuid;

            if scan {
                // Failure to start a scan (busy, throttled) is normal: the cached list is used instead.
                let rc = WlanScan(handle.0, &guid, null(), null(), null());
                if rc == 5 {
                    return Ok(Raw::NeedsLocation);
                }
            }

            let mut bss: *mut WLAN_BSS_LIST = null_mut();
            let rc = WlanGetNetworkBssList(handle.0, &guid, null(), dot11_BSS_type_any, 0, null(), &mut bss);
            if rc != ERROR_SUCCESS {
                return Err(rc);
            }
            let _bss_mem = Mem(bss as *mut c_void);
            let entries = std::slice::from_raw_parts((*bss).wlanBssEntries.as_ptr(), (*bss).dwNumberOfItems as usize);
            let nearby: Vec<RawAp> = entries.iter().map(|e| RawAp { bssid: e.dot11Bssid, dbm: e.lRssi, freq_khz: e.ulChCenterFrequency }).collect();

            // The connected access point: its address from the connection, its live signal from the RSSI query.
            let mut size = 0u32;
            let mut data: *mut c_void = null_mut();
            let rc = WlanQueryInterface(handle.0, &guid, wlan_intf_opcode_current_connection, null(), &mut size, &mut data, null_mut());
            if rc != ERROR_SUCCESS {
                // Not connected (ERROR_INVALID_STATE) is not an error: there is just no own link to measure.
                return Ok(Raw::Ok { connected: None, nearby });
            }
            let conn_mem = Mem(data);
            let conn = &*(data as *const WLAN_CONNECTION_ATTRIBUTES);
            let bssid = conn.wlanAssociationAttributes.dot11Bssid;
            drop(conn_mem);

            let from_list = nearby.iter().find(|a| a.bssid == bssid);
            let mut rssi_ptr: *mut c_void = null_mut();
            let mut rssi_size = 0u32;
            let rc = WlanQueryInterface(handle.0, &guid, wlan_intf_opcode_rssi, null(), &mut rssi_size, &mut rssi_ptr, null_mut());
            let live = if rc == ERROR_SUCCESS {
                let m = Mem(rssi_ptr);
                let v = *(m.0 as *const i32);
                Some(v)
            } else {
                None
            };
            let connected = match (live.or(from_list.map(|a| a.dbm)), from_list) {
                (Some(dbm), Some(a)) => Some(RawAp { bssid, dbm, freq_khz: a.freq_khz }),
                // Connected but the list does not show this access point yet: no frequency, so no own link this second.
                _ => None,
            };
            Ok(Raw::Ok { connected, nearby })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn known_error_codes_map_to_a_reason_and_unknown_ones_fail_closed() {
        assert_eq!(classify(5), Raw::NeedsLocation);
        assert_eq!(classify(1062), Raw::NoRadio);
        assert!(matches!(classify(1234), Raw::Error(_)));
    }

    use pcopti_core::radar_view::{Movement, RawAp};

    fn link(dbm: i32) -> Raw {
        let ap = RawAp { bssid: [0, 0, 0, 0, 0, 1], dbm, freq_khz: 5_180_000 };
        Raw::Ok { connected: Some(ap.clone()), nearby: vec![ap] }
    }

    #[test]
    fn a_scan_is_asked_for_on_the_first_look_and_then_only_every_so_often() {
        let mut s = Session::new();
        let t0 = Instant::now();
        let mut asked = vec![];
        for i in 0..(SCAN_EVERY * 2 + 1) {
            s.look(t0 + Duration::from_secs(i as u64), |scan| { asked.push(scan); link(-50) }, "t");
        }
        let n = asked.iter().filter(|a| **a).count();
        assert!(asked[0] && n == 3, "{asked:?}");
    }

    #[test]
    fn a_long_gap_between_looks_starts_learning_again() {
        let mut s = Session::new();
        let t0 = Instant::now();
        for i in 0..40 {
            s.look(t0 + Duration::from_secs(i), |_| link(-50), "t");
        }
        let still = s.look(t0 + Duration::from_secs(40), |_| link(-50), "t");
        assert_eq!(still.movement, Movement::Still);
        let after = s.look(t0 + Duration::from_secs(120), |_| link(-50), "t");
        assert_eq!(after.movement, Movement::Learning, "a closed screen is not a calm room");
    }

    #[cfg(not(windows))]
    #[test]
    fn off_windows_the_read_is_an_error_not_an_empty_room() {
        assert!(matches!(read(false), Raw::Error(_)));
    }
}
