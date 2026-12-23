//! "Who woke my PC": reads what `powercfg` says about the last wake, the wake timers, the devices allowed to wake the PC and the
//! programs asking it to stay awake, and says in plain words what that points at.
//!
//! Pure text parsing. The platform layer runs `powercfg` (it needs administrator rights, so it must ask, never do it silently) and
//! hands the text here. `powercfg` prints in the language of the PC, so these parsers read English output only; anything else comes
//! back empty and the raw text is still shown. What Lathe says about causes is a guess from this evidence, labelled as one.

#[derive(Debug, Clone, PartialEq)]
pub struct WakeSource {
    /// "Device", "Fixed Feature", "Wake Timer" and so on, as powercfg names it.
    pub kind: String,
    pub name: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct WakeTimer {
    pub owner: String,
    pub expires: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Request {
    /// DISPLAY, SYSTEM, AWAYMODE, EXECUTION, PERFBOOST, ACTIVELOCKSCREEN.
    pub category: String,
    pub who: String,
}

fn value<'a>(line: &'a str, key: &str) -> Option<&'a str> {
    let t = line.trim();
    t.strip_prefix(key).map(|r| r.trim())
}

/// `powercfg /lastwake`: the sources of the most recent wake.
pub fn parse_lastwake(text: &str) -> Vec<WakeSource> {
    let mut out: Vec<WakeSource> = Vec::new();
    let mut kind: Option<String> = None;
    let mut name: Option<String> = None;
    let mut instance: Option<String> = None;
    let flush = |kind: &mut Option<String>,
                 name: &mut Option<String>,
                 instance: &mut Option<String>,
                 out: &mut Vec<WakeSource>| {
        if let Some(k) = kind.take() {
            let n = name
                .take()
                .or_else(|| instance.take())
                .unwrap_or_else(|| "unknown".to_string());
            out.push(WakeSource { kind: k, name: n });
        }
        *name = None;
        *instance = None;
    };
    for line in text.lines() {
        let t = line.trim();
        if t.starts_with("Wake Source [") || t.starts_with("Wake History [") {
            flush(&mut kind, &mut name, &mut instance, &mut out);
        } else if let Some(v) = value(line, "Type:") {
            kind = Some(v.to_string());
        } else if let Some(v) = value(line, "Friendly Name:") {
            name = Some(v.to_string());
        } else if let Some(v) = value(line, "Instance Path:") {
            instance = Some(v.to_string());
        } else if let Some(v) = value(line, "Wake Source:") {
            // Older Windows prints one line: "Wake Source: Unknown".
            kind.get_or_insert_with(|| v.to_string());
        }
    }
    flush(&mut kind, &mut name, &mut instance, &mut out);
    out
}

/// `powercfg /devicequery wake_armed`: one device name a line, or "NONE".
pub fn parse_wake_armed(text: &str) -> Vec<String> {
    text.lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty() && !l.eq_ignore_ascii_case("none"))
        .map(|l| l.to_string())
        .collect()
}

/// `powercfg /waketimers`.
pub fn parse_waketimers(text: &str) -> Vec<WakeTimer> {
    let mut out = Vec::new();
    let mut lines = text.lines().peekable();
    while let Some(line) = lines.next() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("Timer set by ") {
            let (owner, mut expires) = match rest.find(" expires at ") {
                Some(pos) => (
                    rest[..pos].trim().to_string(),
                    rest[pos + 12..].trim_end_matches('.').to_string(),
                ),
                None => (rest.trim_end_matches('.').to_string(), String::new()),
            };
            while expires.is_empty() {
                let Some(next) = lines.peek() else { break };
                let n = next.trim();
                if let Some(pos) = n.find("expires at ") {
                    expires = n[pos + 11..].trim_end_matches('.').to_string();
                    lines.next();
                    break;
                }
                if n.starts_with("Timer set by ") {
                    break;
                }
                lines.next();
            }
            out.push(WakeTimer { owner, expires });
        }
    }
    out
}

/// `powercfg /requests`: who is asking the PC to stay awake, by category. "None." lines are left out.
pub fn parse_requests(text: &str) -> Vec<Request> {
    let mut out = Vec::new();
    let mut cat: Option<String> = None;
    for line in text.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        if t.ends_with(':')
            && t.chars()
                .all(|c| c.is_ascii_uppercase() || c == ':' || c == '_')
        {
            cat = Some(t.trim_end_matches(':').to_string());
        } else if t.eq_ignore_ascii_case("none.") || t.eq_ignore_ascii_case("none") {
            continue;
        } else if let Some(c) = &cat {
            out.push(Request {
                category: c.clone(),
                who: t.to_string(),
            });
        }
    }
    out
}

/// Whether any word is in the text. Short words must match a whole word, so "hid" doesn't match "hidden".
fn mentions(s: &str, words: &[&str]) -> bool {
    let l = s.to_ascii_lowercase();
    let tokens: Vec<&str> = l
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|t| !t.is_empty())
        .collect();
    words.iter().any(|w| {
        if w.len() <= 4 {
            tokens.contains(w)
        } else {
            l.contains(w)
        }
    })
}

/// What the "Who woke my PC" card shows. The raw text is kept so the guess can be checked against it.
#[derive(Debug, Clone, PartialEq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WakeView {
    /// "ok", "needsAdmin" or "unavailable".
    pub state: &'static str,
    /// Guesses from the evidence, each one a place to look, not a diagnosis.
    pub points: Vec<String>,
    pub last_wake: String,
    pub timers: String,
    pub note: Option<String>,
}

/// Cap on each raw text so a strange answer cannot fill the screen.
const RAW_MAX: usize = 6000;

fn cap(s: &str) -> String {
    s.chars().take(RAW_MAX).collect()
}

/// True when powercfg refused for lack of administrator rights. It prints this in the PC's language, so only the English wording is recognised;
/// any other refusal comes back as "unavailable" with the reason, never as "ok".
pub fn needs_admin(text: &str) -> bool {
    let l = text.to_lowercase();
    l.contains("administrator") || l.contains("access is denied") || l.contains("access denied")
}

/// Build the card from the two outputs, or from why one could not be read. `cl` is `/lastwake`, `wt` is `/waketimers`; each is the text or the
/// refusal. The raw texts go through `clean` first, so a profile path or address in them never reaches the screen.
pub fn build_view(lastwake: Result<&str, &str>, waketimers: Result<&str, &str>, clean: &dyn Fn(&str) -> String) -> WakeView {
    let refused = |r: &Result<&str, &str>| match r {
        Ok(t) => needs_admin(t),
        Err(e) => needs_admin(e),
    };
    if refused(&lastwake) || refused(&waketimers) {
        return WakeView { state: "needsAdmin", points: vec![], last_wake: String::new(), timers: String::new(), note: Some("Windows only answers this for an administrator. Lathe did not ask for more rights; close it and start it as administrator to read this.".into()) };
    }
    let (Ok(lw), wt) = (lastwake, waketimers) else {
        let why = lastwake.err().unwrap_or("powercfg did not answer.");
        return WakeView { state: "unavailable", points: vec![], last_wake: String::new(), timers: String::new(), note: Some(clean(why)) };
    };
    let timers_text = wt.unwrap_or("");
    let points = explain(&parse_lastwake(lw), &[], &parse_waketimers(timers_text), &[]);
    let note = wt.err().map(|e| format!("The wake timers could not be read: {}", clean(e)));
    WakeView { state: "ok", points, last_wake: cap(&clean(lw)), timers: cap(&clean(timers_text)), note }
}

/// Plain-words points from the evidence. Each is a guess for the user to check, not a diagnosis.
pub fn explain(
    last: &[WakeSource],
    armed: &[String],
    timers: &[WakeTimer],
    requests: &[Request],
) -> Vec<String> {
    let mut out = Vec::new();
    for s in last {
        let n = s.name.as_str();
        if mentions(&s.kind, &["power button", "fixed feature"])
            || mentions(n, &["power button", "sleep button"])
        {
            out.push(format!("Possibly: the last wake came from a button ({}). Someone, or something pressing it, woke the PC.", n));
        } else if mentions(
            n,
            &[
                "ethernet",
                "network",
                "wi-fi",
                "wifi",
                "wireless",
                "realtek",
                "intel(r) ethernet",
            ],
        ) {
            out.push(format!("Possibly: the last wake came from the network adapter ({}). A network message can wake it when \"Wake on LAN\" or \"Allow this device to wake the computer\" is on: turn that off for the adapter in Device Manager, Power Management, if you don't use it.", n));
        } else if mentions(n, &["mouse", "keyboard", "hid", "usb"]) {
            out.push(format!("Possibly: the last wake came from an input device ({}). A bumped mouse or a keyboard can wake the PC; \"Allow this device to wake the computer\" in Device Manager controls it.", n));
        } else if mentions(&s.kind, &["timer"]) {
            out.push(format!("Possibly: the last wake was a scheduled timer ({}). See the wake timers below for what set it.", n));
        } else {
            out.push(format!(
                "The last wake came from: {} ({}). powercfg doesn't say more than that.",
                n, s.kind
            ));
        }
    }
    if last.is_empty() {
        out.push("powercfg named no source for the last wake. That happens when the PC hasn't slept since it started, or when Windows can't tell.".to_string());
    }
    for t in timers {
        out.push(format!("A wake timer set by {} is due {}. Disabling \"Allow wake timers\" in the power plan stops timers waking the PC.", t.owner, if t.expires.is_empty() { "at an unknown time" } else { &t.expires }));
    }
    let wake_devices: Vec<&String> = armed
        .iter()
        .filter(|d| !mentions(d, &["power button"]))
        .collect();
    if !wake_devices.is_empty() {
        out.push(format!(
            "{} device{} can wake this PC: {}.",
            wake_devices.len(),
            if wake_devices.len() == 1 { "" } else { "s" },
            wake_devices
                .iter()
                .map(|d| d.as_str())
                .collect::<Vec<_>>()
                .join(", ")
        ));
    }
    for r in requests {
        if r.category == "SYSTEM" {
            out.push(format!(
                "{} is asking the PC not to sleep right now.",
                r.who
            ));
        }
    }
    out
}

#[cfg(test)]
mod view_tests {
    use super::*;
    fn id(s: &str) -> String { s.to_string() }
    #[test]
    fn admin_refusal_is_its_own_state_and_never_ok() {
        let v = build_view(Err("You must be an administrator"), Ok(""), &id);
        assert_eq!(v.state, "needsAdmin");
        assert!(v.points.is_empty() && v.last_wake.is_empty());
        let v = build_view(Ok("Access is denied."), Ok(""), &id);
        assert_eq!(v.state, "needsAdmin");
    }
    #[test]
    fn another_failure_is_unavailable_with_its_reason() {
        let v = build_view(Err("powercfg did not answer."), Ok(""), &id);
        assert_eq!(v.state, "unavailable");
        assert!(v.note.unwrap().contains("did not answer"));
    }
    #[test]
    fn raw_text_is_cleaned_and_capped() {
        let big = "x".repeat(20000);
        let v = build_view(Ok(&big), Ok("Timer set by app"), &|s| s.replace("x", "y"));
        assert_eq!(v.state, "ok");
        assert_eq!(v.last_wake.len(), 6000);
        assert!(v.last_wake.starts_with('y'));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LASTWAKE: &str = "Wake History Count - 1\nWake History [0]\n  Wake Source Count - 1\n  Wake Source [0]\n    Type: Device\n    Instance Path: PCI\\VEN_10EC&DEV_8168\\4&1\n    Friendly Name: Realtek PCIe GbE Family Controller\n    Description: Realtek PCIe GbE Family Controller\n    Manufacturer: Realtek\n";
    const NONE: &str = "Wake History Count - 0\n";

    #[test]
    fn reads_the_last_wake_source() {
        let w = parse_lastwake(LASTWAKE);
        assert_eq!(
            w,
            vec![WakeSource {
                kind: "Device".into(),
                name: "Realtek PCIe GbE Family Controller".into()
            }]
        );
        assert!(parse_lastwake(NONE).is_empty());
    }

    #[test]
    fn falls_back_to_the_instance_path_without_a_friendly_name() {
        let w = parse_lastwake(
            "Wake Source [0]\n    Type: Device\n    Instance Path: ACPI\\PNP0C0E\\1\n",
        );
        assert_eq!(w[0].name, "ACPI\\PNP0C0E\\1");
    }

    #[test]
    fn reads_armed_devices_and_none() {
        assert_eq!(
            parse_wake_armed("HID Keyboard Device\r\nRealtek PCIe GbE Family Controller\r\n"),
            vec!["HID Keyboard Device", "Realtek PCIe GbE Family Controller"]
        );
        assert!(parse_wake_armed("NONE\n").is_empty());
    }

    #[test]
    fn reads_wake_timers_and_the_empty_case() {
        let t = parse_waketimers("Timer set by [SERVICE] \\Device\\HarddiskVolume3\\Windows\\System32\\svchost.exe (UsoSvc) expires at 3:00:00 AM on 12/24/2026.\n");
        assert_eq!(t.len(), 1);
        assert!(t[0].owner.contains("UsoSvc"));
        assert_eq!(t[0].expires, "3:00:00 AM on 12/24/2026");
        assert!(
            parse_waketimers("There are no active wake timers in the current power scheme.\n")
                .is_empty()
        );
    }

    #[test]
    fn reads_requests_by_category_and_skips_none() {
        let r = parse_requests("DISPLAY:\nNone.\n\nSYSTEM:\n[PROCESS] \\Device\\HarddiskVolume3\\Program Files\\App\\app.exe\n\nAWAYMODE:\nNone.\n");
        assert_eq!(r.len(), 1);
        assert_eq!(r[0].category, "SYSTEM");
        assert!(r[0].who.contains("app.exe"));
    }

    #[test]
    fn explains_a_network_wake_and_names_the_setting_to_look_at() {
        let e = explain(&parse_lastwake(LASTWAKE), &[], &[], &[]);
        assert!(e[0].contains("network adapter") && e[0].contains("Device Manager"));
    }

    #[test]
    fn short_words_match_whole_words_only() {
        // "hidden" is not "hid", and "usbhub" is not "usb".
        let e = explain(
            &[WakeSource {
                kind: "Device".into(),
                name: "Hidden Service Host".into(),
            }],
            &[],
            &[],
            &[],
        );
        assert!(e[0].contains("doesn't say more"), "{e:?}");
        let e = explain(
            &[WakeSource {
                kind: "Device".into(),
                name: "USB Input Device".into(),
            }],
            &[],
            &[],
            &[],
        );
        assert!(e[0].contains("input device"), "{e:?}");
    }

    #[test]
    fn guesses_are_worded_as_guesses() {
        let e = explain(&parse_lastwake(LASTWAKE), &[], &[], &[]);
        assert!(e[0].starts_with("Possibly"), "{e:?}");
    }

    #[test]
    fn explains_timers_armed_devices_and_stay_awake_requests() {
        let timers = parse_waketimers(
            "Timer set by [SERVICE] svchost.exe (UsoSvc) expires at 3:00:00 AM on 12/24/2026.\n",
        );
        let e = explain(
            &[],
            &["HID Keyboard Device".to_string()],
            &timers,
            &parse_requests("SYSTEM:\n[PROCESS] app.exe\n"),
        );
        assert!(e.iter().any(|t| t.contains("no source")));
        assert!(e
            .iter()
            .any(|t| t.contains("wake timer") && t.contains("Allow wake timers")));
        assert!(e.iter().any(|t| t.contains("1 device can wake this PC")));
        assert!(e.iter().any(|t| t.contains("app.exe is asking")));
    }
}
