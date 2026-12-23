//! A faster DNS server, offered only when it times faster on this PC, with the old setting saved so it can be put back.
//! DNS speed is the time to look a name up (a web page or a game launcher opening). It does not change ping inside a
//! game, and nothing here says otherwise. This file holds the choice and the rules; running the lookups and changing the
//! setting is done on the Windows side.

use serde::{Deserialize, Serialize};

/// The only servers Lathe will ever set. A request for anything else is refused.
pub const CANDIDATES: &[(&str, &str, [&str; 2])] = &[
    ("cloudflare", "Cloudflare (1.1.1.1)", ["1.1.1.1", "1.0.0.1"]),
    ("google", "Google (8.8.8.8)", ["8.8.8.8", "8.8.4.4"]),
    ("quad9", "Quad9 (9.9.9.9)", ["9.9.9.9", "149.112.112.112"]),
];

/// Names looked up for timing: large, neutral sites, not anything from this PC's history.
pub const TEST_NAMES: &[&str] = &["example.com", "wikipedia.org", "microsoft.com", "cloudflare.com", "github.com", "mozilla.org"];

pub fn candidate(id: &str) -> Option<(&'static str, [&'static str; 2])> {
    CANDIDATES.iter().find(|c| c.0 == id).map(|c| (c.1, c.2))
}

/// Looking each name up this many times against each server.
pub const ROUNDS: usize = 3;

/// One server's timings in milliseconds; `None` is a lookup that failed or timed out.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Timing {
    pub id: String,
    pub ms: Vec<Option<f64>>,
}

pub fn median(values: &[f64]) -> Option<f64> {
    if values.is_empty() {
        return None;
    }
    let mut v = values.to_vec();
    v.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let n = v.len();
    Some(if n % 2 == 1 { v[n / 2] } else { (v[n / 2 - 1] + v[n / 2]) / 2.0 })
}

fn good(ms: &[Option<f64>]) -> Vec<f64> {
    ms.iter().flatten().copied().filter(|m| m.is_finite() && *m >= 0.0).collect()
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Offer {
    pub id: String,
    pub name: String,
    pub servers: Vec<String>,
    pub current_ms: f64,
    pub new_ms: f64,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum Verdict {
    /// A server that is clearly faster on this PC.
    Offer(Offer),
    /// Measured, and the current setting is as fast or close enough: nothing to change.
    NoGain { current_ms: f64 },
    /// Not enough good lookups on the current setting to compare.
    CannotCompare { reason: String },
}

/// Offer a server only if its median is at least 20% and 5 ms lower than the current one, with at most one failed lookup.
/// The current setting needs at least 6 good lookups, or nothing is compared.
pub fn decide(current: &[Option<f64>], tried: &[Timing]) -> Verdict {
    let cur = good(current);
    if cur.len() < 6 {
        return Verdict::CannotCompare { reason: "The current DNS server did not answer enough lookups to compare.".into() };
    }
    let cur_ms = median(&cur).unwrap_or(0.0);
    let mut best: Option<Offer> = None;
    for t in tried {
        let Some((name, servers)) = candidate(&t.id) else { continue };
        let ok = good(&t.ms);
        let failed = t.ms.len() - ok.len();
        if t.ms.len() < 6 || failed > 1 {
            continue;
        }
        let Some(m) = median(&ok) else { continue };
        if m <= cur_ms * 0.8 && cur_ms - m >= 5.0 && best.as_ref().is_none_or(|b| m < b.new_ms) {
            best = Some(Offer { id: t.id.clone(), name: name.to_string(), servers: servers.iter().map(|s| s.to_string()).collect(), current_ms: cur_ms, new_ms: m });
        }
    }
    match best {
        Some(o) => Verdict::Offer(o),
        None => Verdict::NoGain { current_ms: cur_ms },
    }
}

/// The setting as it was before Lathe changed it, kept so it can be put back exactly.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DnsBackup {
    pub interface_index: u32,
    pub interface_name: String,
    /// The adapter's GUID: restoring refuses to write to any adapter that does not still have this GUID and name.
    pub interface_guid: String,
    /// Empty means "obtain automatically" (DHCP).
    pub servers: Vec<String>,
    pub taken: String,
}

/// A plain IPv4 or IPv6 address: nothing a script could read as anything else.
pub fn valid_address(s: &str) -> bool {
    // Checked by hand: this crate must not be able to touch the network API at all (tests/offline.rs), and the
    // address standard library type lives in it. Only the plain forms are accepted; no zone ids, no ports.
    valid_ipv4(s) || valid_ipv6(s)
}

fn valid_ipv4(s: &str) -> bool {
    let p: Vec<&str> = s.split('.').collect();
    p.len() == 4
        && p.iter().all(|x| {
            !x.is_empty() && x.len() <= 3 && x.bytes().all(|b| b.is_ascii_digit()) && (x.len() == 1 || !x.starts_with('0')) && x.parse::<u16>().is_ok_and(|n| n <= 255)
        })
}

fn valid_ipv6(s: &str) -> bool {
    if !s.contains(':') || !s.bytes().all(|b| b.is_ascii_hexdigit() || b == b':') {
        return false;
    }
    let doubled = s.matches("::").count();
    if doubled > 1 || s.contains(":::") {
        return false;
    }
    let group = |x: &str| !x.is_empty() && x.len() <= 4;
    if doubled == 1 {
        let (head, tail) = s.split_once("::").unwrap_or((s, ""));
        let side = |t: &str| -> Option<usize> {
            if t.is_empty() {
                return Some(0);
            }
            let g: Vec<&str> = t.split(':').collect();
            g.iter().all(|x| group(x)).then_some(g.len())
        };
        // "::" stands for at least one group of zeros, so the rest is at most seven groups.
        matches!((side(head), side(tail)), (Some(a), Some(b)) if a + b <= 7)
    } else {
        let g: Vec<&str> = s.split(':').collect();
        g.len() == 8 && g.iter().all(|x| group(x))
    }
}

fn is_guid(s: &str) -> bool {
    let p: Vec<&str> = s.trim_matches(|c| c == '{' || c == '}').split('-').collect();
    p.len() == 5 && [8, 4, 4, 4, 12].iter().zip(&p).all(|(n, x)| x.len() == *n && x.chars().all(|c| c.is_ascii_hexdigit()))
}

/// Whether the adapter that Windows now reports at the saved index is the one the backup was taken from.
pub fn same_adapter(b: &DnsBackup, now_name: &str, now_guid: &str) -> bool {
    b.interface_name == now_name && b.interface_guid.trim_matches(|c| c == '{' || c == '}').eq_ignore_ascii_case(now_guid.trim_matches(|c| c == '{' || c == '}'))
}

/// What on this PC makes public DNS the wrong choice: names that only an office, school or VPN server knows would stop
/// working. Returns the reason to show, or None when it is fine to measure and change.
pub fn blocker(domain_joined: bool, vpn_up: bool, connection_suffix: &str) -> Option<&'static str> {
    if domain_joined {
        Some("This PC is joined to a work or school domain, where its own DNS server resolves internal names. Lathe will not change it.")
    } else if vpn_up {
        Some("A VPN adapter is active. Its DNS settings matter for the VPN, so Lathe will not change DNS while it is on.")
    } else if !connection_suffix.trim().is_empty() {
        Some("This connection has its own DNS suffix, which usually means a managed network. Lathe will not change it.")
    } else {
        None
    }
}

impl DnsBackup {
    /// A backup read from disk is only used if every part is sound.
    pub fn is_sound(&self) -> bool {
        self.interface_index > 0
            && self.servers.len() <= 4
            && self.servers.iter().all(|s| valid_address(s))
            && self.interface_name.chars().count() <= 200
            && !self.interface_name.chars().any(|c| c.is_control())
            && is_guid(&self.interface_guid)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn t(id: &str, ms: &[f64]) -> Timing {
        Timing { id: id.into(), ms: ms.iter().map(|m| Some(*m)).collect() }
    }
    fn some(ms: &[f64]) -> Vec<Option<f64>> {
        ms.iter().map(|m| Some(*m)).collect()
    }
    const SLOW: [f64; 6] = [40.0, 42.0, 38.0, 41.0, 39.0, 40.0];

    #[test]
    fn a_clearly_faster_server_is_offered_with_both_medians() {
        let v = decide(&some(&SLOW), &[t("cloudflare", &[10.0; 6]), t("google", &[30.0; 6])]);
        let Verdict::Offer(o) = v else { panic!("{v:?}") };
        assert_eq!((o.id.as_str(), o.servers.clone()), ("cloudflare", vec!["1.1.1.1".to_string(), "1.0.0.1".to_string()]));
        assert!((o.current_ms - 40.0).abs() < 0.01 && (o.new_ms - 10.0).abs() < 0.01);
    }

    #[test]
    fn the_fastest_of_several_is_chosen() {
        let Verdict::Offer(o) = decide(&some(&SLOW), &[t("google", &[20.0; 6]), t("quad9", &[12.0; 6])]) else { panic!() };
        assert_eq!(o.id, "quad9");
    }

    #[test]
    fn a_small_or_short_gain_is_not_offered() {
        // 19% faster, not enough
        assert!(matches!(decide(&some(&[10.0; 6]), &[t("cloudflare", &[8.1; 6])]), Verdict::NoGain { .. }));
        // 80% of the time but under 5 ms better
        assert!(matches!(decide(&some(&[4.0; 6]), &[t("cloudflare", &[2.0; 6])]), Verdict::NoGain { .. }));
    }

    #[test]
    fn a_server_that_fails_lookups_is_not_offered() {
        let mut flaky = t("cloudflare", &[5.0; 6]);
        flaky.ms[0] = None;
        flaky.ms[1] = None;
        assert!(matches!(decide(&some(&SLOW), &[flaky.clone()]), Verdict::NoGain { .. }));
        flaky.ms[1] = Some(5.0);
        assert!(matches!(decide(&some(&SLOW), &[flaky]), Verdict::Offer(_)), "one failure is allowed");
    }

    #[test]
    fn nothing_is_compared_without_enough_good_lookups_on_the_current_setting() {
        let cur = vec![Some(40.0), None, None, Some(40.0), Some(40.0), Some(40.0)];
        assert!(matches!(decide(&cur, &[t("cloudflare", &[1.0; 6])]), Verdict::CannotCompare { .. }));
    }

    #[test]
    fn unknown_server_ids_are_ignored() {
        assert!(matches!(decide(&some(&SLOW), &[t("evil", &[1.0; 6])]), Verdict::NoGain { .. }));
        assert!(candidate("evil").is_none() && candidate("quad9").is_some());
    }

    #[test]
    fn medians_ignore_outliers_and_even_counts_average() {
        assert_eq!(median(&[1.0, 100.0, 3.0]), Some(3.0));
        assert_eq!(median(&[1.0, 2.0, 3.0, 4.0]), Some(2.5));
        assert_eq!(median(&[]), None);
    }

    #[test]
    fn a_backup_is_only_used_if_sound() {
        let ok = DnsBackup { interface_index: 12, interface_name: "Ethernet".into(), interface_guid: "{3F2504E0-4F89-11D3-9A0C-0305E82C3301}".into(), servers: vec!["192.168.1.1".into(), "fe80::1".into()], taken: "x".into() };
        assert!(ok.is_sound());
        assert!(DnsBackup { servers: vec![], ..ok.clone() }.is_sound(), "automatic is a valid previous setting");
        assert!(!DnsBackup { servers: vec!["1.1.1.1; calc".into()], ..ok.clone() }.is_sound());
        assert!(!DnsBackup { interface_index: 0, ..ok.clone() }.is_sound());
        assert!(!DnsBackup { interface_name: "a\nb".into(), ..ok.clone() }.is_sound());
        assert!(!DnsBackup { interface_guid: "not a guid".into(), ..ok }.is_sound());
    }

    #[test]
    fn a_backup_is_only_restored_to_the_same_adapter() {
        let b = DnsBackup { interface_index: 12, interface_name: "Ethernet".into(), interface_guid: "{3F2504E0-4F89-11D3-9A0C-0305E82C3301}".into(), servers: vec![], taken: "x".into() };
        assert!(same_adapter(&b, "Ethernet", "3f2504e0-4f89-11d3-9a0c-0305e82c3301"));
        assert!(!same_adapter(&b, "Wi-Fi", "3f2504e0-4f89-11d3-9a0c-0305e82c3301"), "index now points at another adapter");
        assert!(!same_adapter(&b, "Ethernet", "00000000-4f89-11d3-9a0c-0305e82c3301"));
    }

    #[test]
    fn domains_vpns_and_managed_suffixes_block_the_change() {
        assert!(blocker(true, false, "").is_some());
        assert!(blocker(false, true, "").is_some());
        assert!(blocker(false, false, "corp.example.com").is_some());
        assert!(blocker(false, false, "  ").is_none());
    }

    #[test]
    fn the_verdict_json_names_its_kind() {
        let j = serde_json::to_value(decide(&some(&SLOW), &[t("cloudflare", &[10.0; 6])])).unwrap();
        assert_eq!(j["kind"], "offer");
        assert!(j.get("currentMs").is_some());
    }
}

#[cfg(test)]
mod address_tests {
    use super::valid_address;

    #[test]
    fn plain_addresses_pass_and_anything_else_does_not() {
        for ok in ["1.1.1.1", "8.8.4.4", "192.168.0.1", "0.0.0.0", "255.255.255.255", "2606:4700:4700::1111", "::1", "::", "fe80::1", "2001:db8:0:0:0:0:0:1", "1::"] {
            assert!(valid_address(ok), "{ok}");
        }
        for bad in ["", "1.1.1", "1.1.1.1.1", "256.1.1.1", "01.1.1.1", "1.1.1.-1", " 1.1.1.1", "1.1.1.1 ", "1.1.1.1;calc", "1.1.1.1:53", "dns.example", "::g", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", ":::", "1::2::3", "12345::1", "fe80::1%eth0", "1,1,1,1", "$(x)", "1.1.1.1\n8.8.8.8", "::1.2.3.4", "1:2:3:4:5:6:7::8"] {
            assert!(!valid_address(bad), "{bad:?}");
        }
    }
}
