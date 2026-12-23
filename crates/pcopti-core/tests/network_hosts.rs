//! Every address in the code must be on one of two explicit lists. A new host fails this test until someone adds
//! it here on purpose, with the reason, so a data-sending address cannot arrive unnoticed.
//!
//! `ALLOWED` is the hosts Lathe may contact (and the links and test names that have always lived there); a new host here needs
//! the product manager's approval. `CITATION_ONLY` is hosts that appear only as source links shown to the person, such as
//! the source of a known-issue entry: a host and a reason are enough, and the test checks that no file that makes web requests
//! names one of them, so they can never be fetched by accident.
use std::path::{Path, PathBuf};

/// Hosts the product may contact, and why. Anything else fails.
const ALLOWED: &[(&str, &str)] = &[
    ("github.com", "release downloads and the project's own links"),
    ("api.github.com", "update check (generic client name and version only)"),
    ("raw.githubusercontent.com", "Ludusavi manifest (save locations), downloaded when the user asks"),
    ("api.anthropic.com", "the AI step, only when the user turned it on and saved a key"),
    // Vendor download pages the swapper and driver views link to (links the user clicks, never fetched by Lathe).
    ("www.nvidia.com", "vendor driver page link"),
    ("www.amd.com", "vendor driver page link"),
    ("www.intel.com", "vendor driver page link"),
    ("www.asus.com", "vendor support link"),
    ("www.msi.com", "vendor support link"),
    ("www.gigabyte.com", "vendor support link"),
    ("www.asrock.com", "vendor support link"),
    ("www.dell.com", "vendor support link"),
    ("support.lenovo.com", "vendor support link"),
    ("support.hp.com", "vendor support link"),
    ("learn.microsoft.com", "Microsoft help page link in \"What you can do\" (the user clicks it; never fetched by Lathe)"),
    ("support.microsoft.com", "Microsoft help page link in \"What you can do\" (the user clicks it; never fetched by Lathe)"),
    ("pawnio.eu", "driver the fan feature needs (link / pinned download)"),
    ("api.nuget.org", "pinned fan-service package download"),
    // Not network hosts: local IPC, a schema reference, and invented names used by tests.
    ("localhost", "local only"),
    ("ipc.localhost", "Tauri IPC"),
    ("schema.tauri.app", "JSON schema reference in the config, never fetched at run time"),
    ("example.com", "tests"),
    ("example.invalid", "tests"),
    ("example", "tests"),
    ("evil.example", "tests"),
    ("github.com.evil.com", "a hostile name used to test host checks"),
    ("x", "tests"),
    ("x.y", "tests"),
    ("x.test", "tests"),
];

/// Hosts that are only ever shown as a link the person may click. Lathe never requests them.
const CITATION_ONLY: &[(&str, &str)] = &[
    ("www.tomshardware.com", "press article cited as a secondary source for a known issue"),
    ("pcper.com", "press article cited as a secondary source for a known issue"),
    ("developer.nvidia.com", "NVIDIA documentation cited as a source"),
    ("download.nvidia.com", "NVIDIA download page cited as a source; a download from it would belong in ALLOWED with a hash pin"),
    ("gpuopen.com", "AMD GPUOpen documentation cited as a source"),
];

fn repo() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn files() -> Vec<PathBuf> {
    let mut out = Vec::new();
    let mut stack = vec![repo().join("crates"), repo().join("src-tauri/src"), repo().join("src"), repo().join("src-tauri/tauri.conf.json"), repo().join("src-tauri/capabilities")];
    while let Some(p) = stack.pop() {
        if p.is_dir() {
            let name = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
            if name == "target" || name == "node_modules" || name == "fixtures" {
                continue;
            }
            for e in std::fs::read_dir(&p).into_iter().flatten().flatten() {
                stack.push(e.path());
            }
        } else if p.extension().is_some_and(|x| ["rs", "ts", "tsx", "json", "ps1"].contains(&x.to_string_lossy().as_ref())) && !p.ends_with("network_hosts.rs") {
            out.push(p);
        }
    }
    out
}

fn hosts_in(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    for scheme in ["https://", "http://", "wss://", "ws://"] {
        let mut rest = text;
        while let Some(i) = rest.find(scheme) {
            let tail = &rest[i + scheme.len()..];
            let end = tail.find(|c: char| !(c.is_ascii_alphanumeric() || c == '.' || c == '-' || c == '*')).unwrap_or(tail.len());
            // A bare scheme (`starts_with("https://")`) names no host.
            if end > 0 {
                out.push(tail[..end].to_ascii_lowercase());
            }
            rest = &tail[end..];
        }
    }
    out
}

#[test]
fn every_address_in_the_code_is_on_the_explicit_list() {
    let mut bad = Vec::new();
    let mut seen = 0;
    for f in files() {
        let Ok(text) = std::fs::read_to_string(&f) else { continue };
        for h in hosts_in(&text) {
            seen += 1;
            if !ALLOWED.iter().chain(CITATION_ONLY.iter()).any(|(a, _)| *a == h) {
                bad.push(format!("{}: {h}", f.strip_prefix(repo()).unwrap_or(&f).display()));
            }
        }
    }
    assert!(seen > 10, "the scan looked at the code ({seen} addresses)");
    assert!(bad.is_empty(), "addresses not on the list (add them to ALLOWED with a reason, or remove them):\n{}", bad.join("\n"));
}

/// Text that marks a file as one that makes web requests.
const REQUEST_MARKS: &[&str] = &["ureq", "reqwest", "hyper::", "invoke-webrequest", "invoke-restmethod", "net.webclient", "start-bitstransfer", "fetch("];

#[test]
fn a_file_that_makes_web_requests_never_names_a_citation_only_host() {
    let mut bad = Vec::new();
    let mut requesters = 0;
    for f in files() {
        let Ok(text) = std::fs::read_to_string(&f) else { continue };
        let lower = text.to_ascii_lowercase();
        if !REQUEST_MARKS.iter().any(|m| lower.contains(m)) {
            continue;
        }
        requesters += 1;
        for h in hosts_in(&text) {
            if CITATION_ONLY.iter().any(|(a, _)| *a == h) {
                bad.push(format!("{}: {h}", f.strip_prefix(repo()).unwrap_or(&f).display()));
            }
        }
    }
    assert!(requesters >= 2, "the scan found the files that make requests ({requesters})");
    assert!(bad.is_empty(), "a citation-only host is named in a file that makes web requests (move it to ALLOWED with approval if Lathe must fetch it):\n{}", bad.join("\n"));
}

#[test]
fn no_host_is_on_both_lists() {
    for (h, why) in CITATION_ONLY {
        assert!(!why.is_empty() && !ALLOWED.iter().any(|(a, _)| a == h), "{h} is on both lists or has no reason");
    }
}

#[test]
fn the_window_may_only_connect_to_itself() {
    let conf = std::fs::read_to_string(repo().join("src-tauri/tauri.conf.json")).unwrap();
    let csp = conf.split("\"csp\"").nth(1).expect("the config has a CSP");
    let connect = csp.split("connect-src").nth(1).expect("connect-src is set").split(';').next().unwrap();
    for part in connect.split_whitespace() {
        assert!(["'self'", "ipc:", "http://ipc.localhost"].contains(&part), "connect-src allows {part}");
    }
}

#[test]
fn the_collector_script_has_no_way_to_send_anything() {
    let ps = std::fs::read_to_string(repo().join("crates/pcopti-win/assets/collect.ps1")).unwrap().to_ascii_lowercase();
    for net in ["invoke-webrequest", "invoke-restmethod", "net.webclient", "system.net.", "start-bitstransfer", "curl ", "wget ", "test-connection", "test-netconnection", "send-mailmessage", "http://", "https://"] {
        assert!(!ps.contains(net), "collect.ps1 contains {net}");
    }
}

#[test]
fn the_scanner_finds_hosts_and_a_new_one_would_fail() {
    assert_eq!(hosts_in(r#"get("https://Telemetry.Example.NET/p?x=1") and wss://a-b.io:443/"#), vec!["telemetry.example.net", "a-b.io"]);
    assert!(!ALLOWED.iter().any(|(a, _)| *a == "telemetry.example.net"));
    assert!(hosts_in("starts_with(\"https://\")").is_empty());
}
