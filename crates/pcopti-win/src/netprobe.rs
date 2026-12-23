//! One probe round for the network quality log: ping the PC's own gateway (the router) and one
//! fixed outside address, and say what came back. Nothing is stored here and nothing but the
//! two echo requests leaves the PC. Needs no administrator rights (ICMP echo through the
//! Windows IP helper, not raw sockets).

use pcopti_core::netlog::{Probe, Sample};

/// The one outside address probed: Cloudflare's public resolver. A ping to it shows the PC's
/// internet address to Cloudflare, like any ping; the user is told so where they turn this on.
pub const OUTSIDE: [u8; 4] = [1, 1, 1, 1];

/// How long to wait for each answer.
pub const TIMEOUT_MS: u32 = 1000;

/// Both probes now, stamped with `unix_secs`.
pub fn sample(unix_secs: u64) -> Sample {
    imp::sample(unix_secs)
}

#[cfg(windows)]
mod imp {
    use super::*;
    use windows_sys::Win32::Foundation::INVALID_HANDLE_VALUE;
    use windows_sys::Win32::NetworkManagement::IpHelper::{GetBestRoute, IcmpCloseHandle, IcmpCreateFile, IcmpSendEcho, ICMP_ECHO_REPLY, MIB_IPFORWARDROW};

    /// An IPv4 address as Windows wants it: the four bytes in memory order.
    fn addr(a: [u8; 4]) -> u32 {
        u32::from_ne_bytes(a)
    }

    /// The next hop Windows would use to reach the outside address: the router. `None` when the
    /// PC has no route (cable out, Wi-Fi off) or the destination is on the same link.
    fn gateway() -> Option<u32> {
        let mut row: MIB_IPFORWARDROW = unsafe { std::mem::zeroed() };
        let rc = unsafe { GetBestRoute(addr(OUTSIDE), 0, &mut row) };
        let hop = row.dwForwardNextHop;
        (rc == 0 && hop != 0 && hop != addr(OUTSIDE) && (hop & 0xFF) != 127).then_some(hop)
    }

    fn echo(dest: u32) -> Probe {
        let handle = unsafe { IcmpCreateFile() };
        if handle == INVALID_HANDLE_VALUE || handle.is_null() {
            return Probe::Skipped;
        }
        let payload = [0x61u8; 32];
        // The reply buffer holds one reply, the echoed data, and 8 spare bytes for an ICMP error.
        let mut reply = vec![0u8; std::mem::size_of::<ICMP_ECHO_REPLY>() + payload.len() + 8];
        let n = unsafe { IcmpSendEcho(handle, dest, payload.as_ptr().cast(), payload.len() as u16, std::ptr::null(), reply.as_mut_ptr().cast(), reply.len() as u32, TIMEOUT_MS) };
        unsafe { IcmpCloseHandle(handle) };
        if n == 0 {
            return Probe::Lost;
        }
        let r = unsafe { std::ptr::read_unaligned(reply.as_ptr().cast::<ICMP_ECHO_REPLY>()) };
        // Status 0 is "success"; anything else (unreachable, TTL expired) is no answer from that address.
        if r.Status == 0 {
            Probe::Reply(r.RoundTripTime.min(u16::MAX as u32) as u16)
        } else {
            Probe::Lost
        }
    }

    pub fn sample(t: u64) -> Sample {
        let router = gateway().map_or(Probe::Skipped, echo);
        Sample { t, router, internet: echo(addr(OUTSIDE)) }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::*;
    pub fn sample(t: u64) -> Sample {
        Sample { t, router: Probe::Skipped, internet: Probe::Skipped }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn off_windows_nothing_is_probed() {
        #[cfg(not(windows))]
        {
            let s = super::sample(5);
            assert_eq!((s.t, s.router, s.internet), (5, pcopti_core::netlog::Probe::Skipped, pcopti_core::netlog::Probe::Skipped));
        }
    }
}
