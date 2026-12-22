//! Everything except the AI call and the update / manifest checks must work with the network blocked. The core
//! crate is where the scan, the rules, the views and the report live, so it must not be able to reach the network
//! at all: no HTTP or socket crate in its dependencies, and no network API in its source.
use pcopti_core::scan::{build_input, evaluate, parse_time, view, Catalog, FactFile};
use std::path::{Path, PathBuf};

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).to_path_buf()
}

#[test]
fn the_core_crate_has_no_way_to_reach_the_network() {
    let cargo = std::fs::read_to_string(root().join("Cargo.toml")).unwrap();
    let deps = cargo.split("[dev-dependencies]").next().unwrap();
    for net in ["ureq", "reqwest", "hyper", "isahc", "surf", "curl", "attohttpc", "anthropic", "tokio", "async-std", "rustls", "native-tls", "openssl", "socket2", "tungstenite"] {
        assert!(!deps.lines().any(|l| l.trim_start().starts_with(net)), "pcopti-core depends on {net}");
    }
    let mut checked = 0;
    let mut stack = vec![root().join("src")];
    while let Some(dir) = stack.pop() {
        for e in std::fs::read_dir(dir).unwrap() {
            let p = e.unwrap().path();
            if p.is_dir() {
                stack.push(p);
            } else if p.extension().is_some_and(|x| x == "rs") {
                let text = std::fs::read_to_string(&p).unwrap();
                // Split so this very check is not in the source it reads.
                for api in ["std::net::", "TcpStream", "UdpSocket", "TcpListener", "ToSocketAddrs"] {
                    assert!(!text.contains(api), "{} uses {api}", p.display());
                }
                checked += 1;
            }
        }
    }
    assert!(checked > 20);
}

#[test]
fn every_fixture_scan_gives_findings_and_a_report_without_any_network_step() {
    let dir = root().join("tests/fixtures/pcs");
    let mut n = 0;
    for e in std::fs::read_dir(dir).unwrap() {
        let p = e.unwrap().path();
        let name = p.file_name().unwrap().to_string_lossy().to_string();
        if !name.ends_with(".json") || name.ends_with(".expect.json") || name.ends_with(".ai.json") {
            continue;
        }
        let file: FactFile = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
        let exp: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
        let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
        let report = evaluate(&file, now);
        let input = build_input(&file, &report, now, &Catalog::default(), "");
        // No AI call was made: the view is built with no sent text and says the AI part is off.
        let v = view(&file, &report, input.as_ref(), now, String::new());
        assert_eq!(v.claude, "off", "{name}");
        n += 1;
    }
    assert!(n > 10);
}
