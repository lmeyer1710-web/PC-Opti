//! Property-style tests for redaction: many generated and hostile inputs, and in every one the personal value
//! must be gone from the support report, the AI payload and the log. A fixed seed keeps a failure reproducible;
//! the failing input is in the assertion message.
use pcopti_core::failure_log;
use pcopti_core::scan::{build_input, evaluate, parse_time, redact, support_report, Catalog, ChangeView, FactFile, FindingView, NoteView, ScanReportView};

use serde_json::json;

struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
    fn below(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
    fn pick<'a>(&mut self, items: &[&'a str]) -> &'a str {
        items[self.below(items.len())]
    }
}

/// Text that sits in front of a value in real logs, or is used to hide it.
const BEFORE: &[&str] = &["", " ", "ip=", "gateway:", "addr ", "(", "[", "'", "\"", "to ", "host=", "\\\\", "İ ", "ẞ ", "ß and ", "\t", "mac=", "from ", "\u{feff}", "a-"];
const AFTER: &[&str] = &["", " ", ":8080", "/24", ")", "]", "'", "\"", ",", ";", ".", " and more", "\\share", "\n", "\u{200b}", "-x"];

fn octet(r: &mut Rng) -> u32 {
    r.below(256) as u32
}

fn ipv4(r: &mut Rng) -> String {
    // Not a 4-part version-looking value with a leading zero-only shape; real addresses.
    format!("{}.{}.{}.{}", 1 + r.below(254), octet(r), octet(r), 1 + r.below(254))
}

fn ipv6(r: &mut Rng) -> String {
    let g = |r: &mut Rng| format!("{:x}", r.below(0xffff) + 1);
    match r.below(3) {
        0 => format!("fe80::{}:{}:{}:{}", g(r), g(r), g(r), g(r)),
        1 => format!("2001:db8:{}::{}:{}", g(r), g(r), g(r)),
        _ => format!("{}:{}:{}:{}:{}:{}:{}:{}", g(r), g(r), g(r), g(r), g(r), g(r), g(r), g(r)),
    }
}

fn mac(r: &mut Rng) -> String {
    let mut b: Vec<String> = (0..6).map(|_| format!("{:02x}", r.below(256))).collect();
    // Make sure it has a letter and a digit, like a real one.
    b[0] = "a1".into();
    let up = r.below(2) == 0;
    let s = match r.below(4) {
        0 => b.join(":"),
        1 => b.join("-"),
        2 => format!("{}{}.{}{}.{}{}", b[0], b[1], b[2], b[3], b[4], b[5]),
        _ => b.concat(),
    };
    if up { s.to_uppercase() } else { s }
}

const NAMES: &[&str] = &["Louis", "Meyer", "LOUIS-PC", "Desktop-7K3Q", "Zoë-Laptop", "Ünal", "Jürgen", "HomeNet-5G", "Fritz!Box 7590", "SN-4F9A22C1", "WD-WCC7K1234567", "Łukasz", "Müller-PC", "ПК-Иван", "李小龍"];

fn around(r: &mut Rng, value: &str) -> String {
    format!("{}{}{}{}{}", r.pick(BEFORE), r.pick(BEFORE), value, r.pick(AFTER), r.pick(AFTER))
}

fn view_with(text: &str) -> ScanReportView {
    ScanReportView {
        scanned_at: "2026-12-22 10:00:00".into(),
        findings: vec![FindingView {
            id: "x".into(),
            area: "Network",
            severity: "problem",
            title: "t",
            line: "l",
            why: "w",
            evidence: vec![text.to_string(), format!("second {text}")],
            handling: "manual",
            state: "open",
            changes: vec![],
            restart: false,
            work: pcopti_core::scan::WorkView { rule: "x".into(), trigger: "", evidence_tier: "", facts: vec![] },
        }],
        opinions: vec![],
        claude: "off",
        unchecked: vec![NoteView { what: text.to_string(), reason: "could not be read" }],
        changes: vec![ChangeView { when: "2026-12-22 09:00:00".into(), what: text.to_string() }],
        passed: 1,
        not_evaluated: 0,
        wifi_drops: None,
        blue_screens: None,
        outcomes: vec![],
        sent_text: String::new(),
        partial: false,
        game_running: false,
    }
}

#[test]
fn addresses_never_survive_the_support_report() {
    let mut r = Rng(0x9E3779B97F4A7C15);
    for i in 0..4000 {
        let (value, check): (String, String) = match r.below(4) {
            0 => { let v = ipv4(&mut r); (v.clone(), v) }
            1 => { let v = ipv6(&mut r); (v.clone(), v) }
            2 => { let v = mac(&mut r); (v.clone(), v.to_lowercase()) }
            _ => { let u = format!("user{}", r.below(1000)); let v = format!("{u}@mail{}.example.org", r.below(50)); (v.clone(), v) }
        };
        let text = around(&mut r, &value);
        let report = support_report(&view_with(&text), "0.0.0", &[]).to_lowercase();
        assert!(!report.contains(&check.to_lowercase()), "#{i} {value:?} survived in {text:?}");
        assert!(!redact(&text).to_lowercase().contains(&check.to_lowercase()), "#{i} redact left {value:?} in {text:?}");
    }
}

#[test]
fn profile_paths_and_known_names_never_survive_the_support_report() {
    let mut r = Rng(0xD1B54A32D192ED03);
    for i in 0..4000 {
        let name = NAMES[r.below(NAMES.len())];
        let text = match r.below(6) {
            0 => format!(r"C:\Users\{name}\AppData\x.log"),
            1 => format!(r"C:\\Users\\{name}\\x"),
            2 => format!(r"C:\Documents and Settings\{name}\x"),
            3 => format!(r"\\{name}\share\f"),
            4 => around(&mut r, name),
            _ => format!("{}{}{}", r.pick(BEFORE), name.to_uppercase(), r.pick(AFTER)),
        };
        let report = support_report(&view_with(&text), "0.0.0", &[name.to_string()]).to_lowercase();
        let n = name.to_lowercase();
        assert!(!report.contains(&n), "#{i} {name:?} survived in {text:?}\n{report}");
    }
}

#[test]
fn the_log_line_never_holds_a_user_name_or_an_address() {
    let mut r = Rng(0xA0761D6478BD642F);
    for i in 0..3000 {
        let name = NAMES[r.below(NAMES.len())];
        let ip = ipv4(&mut r);
        let text = format!("failed at {}C:\\Users\\{name}\\x\\y {} {}", r.pick(BEFORE), around(&mut r, &ip), r.pick(AFTER));
        let line = failure_log::clean(&text);
        assert!(!line.to_lowercase().contains(&name.to_lowercase()), "#{i} name survived: {line:?}");
        assert!(!line.contains(&ip), "#{i} address survived: {line:?}");
        assert!(!line.contains('\n'));
    }
}

#[test]
fn the_ai_payload_never_holds_a_field_the_allowlist_does_not_name() {
    let mut r = Rng(0xE7037ED1A0B428DB);
    let mut file: FactFile = serde_json::from_str(&std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures/pcs/gpu-and-disk.json")).unwrap()).unwrap();
    let exp: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures/pcs/gpu-and-disk.expect.json")).unwrap()).unwrap();
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let mut secrets: Vec<String> = Vec::new();
    for i in 0..60 {
        let name = NAMES[r.below(NAMES.len())];
        let (ip, m) = (ipv4(&mut r), mac(&mut r));
        let kinds = ["wifi.disconnected", "wifi.connected", "crash.bugcheck", "app.crash", "disk.event", "some.future.event"];
        let secret = format!("{name}-{i}");
        secrets.extend([secret.clone(), ip.clone(), m.clone()]);
        let fact = json!({"id": format!("{}#{i}", kinds[r.below(kinds.len())]), "state": "ok", "source": "test:invented", "readAt": "2026-12-22T12:00:00Z", "observedAt": null, "privacy": "send", "policy": null, "note": null,
            "value": {"count": 1, "truncated": false, "first": null, "last": null, "Hostile": secret,
                "records": [{"at": "2026-12-21T22:05:10Z", "eventId": 1, "data": {"SSID": secret, "InterfaceGuid": ip, "Device": m, "UserName": name, "PrimaryDeviceName": secret, "DumpFile": secret}}]}});
        file.facts.push(serde_json::from_value(fact).unwrap());
    }
    let report = evaluate(&file, now);
    let text = build_input(&file, &report, now, &Catalog::default(), "").unwrap().to_json();
    for s in &secrets {
        assert!(!text.contains(s.as_str()), "{s:?} reached the AI payload: {}", text.lines().filter(|l| l.contains(s.as_str())).collect::<Vec<_>>().join(" / "));
    }
}
