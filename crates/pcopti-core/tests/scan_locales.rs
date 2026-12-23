//! Windows in French, Japanese and Russian: same findings as English, and none of the local-language text from the PC
//! reaches the screen's findings. (The text for Claude carries `send` facts as the collector wrote them, so a local
//! hardware or driver-vendor name can be in it by design; this test only checks it stays valid JSON.)
use pcopti_core::scan::{build_input, catalog, evaluate, manual_steps, parse_time, view, FactFile};
use serde_json::Value;
use std::path::Path;

/// Everything local-language that the PC wrote. Hardware names (CPU, model, maker) are `send` facts by design and may be sent.
const LOCAL_TEXT: [&str; 12] = [
    "Éclair", "Société Générale", "Processeur Intel", "réseau sans fil", "さくら", "株式会社テスト", "インテル", "ワイヤレス", "Заря", "ООО", "Процессор", "Беспроводное",
];

fn run(name: &str) -> (Value, String, Vec<String>) {
    let p = Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("tests/fixtures/pcs/{name}.json"));
    let file: FactFile = serde_json::from_str(&std::fs::read_to_string(&p).unwrap()).unwrap();
    let exp: Value = serde_json::from_str(&std::fs::read_to_string(p.with_extension("expect.json")).unwrap()).unwrap();
    let now = parse_time(exp["now"].as_str().unwrap()).unwrap();
    let r = evaluate(&file, now);
    let input = build_input(&file, &r, now, &catalog(&manual_steps()), "");
    let sent = input.as_ref().map(|i| i.to_json()).unwrap_or_default();
    let v = serde_json::to_value(view(&file, &r, input.as_ref(), now, sent.clone())).unwrap();
    (v, sent, r.findings.iter().map(|f| f.rule.to_string()).collect())
}

#[test]
fn french_japanese_and_russian_windows_give_the_same_findings_as_german() {
    let (_, _, want) = run("german-windows");
    assert!(!want.is_empty());
    for n in ["french-windows", "japanese-windows", "russian-windows"] {
        let (_, _, got) = run(n);
        assert_eq!(got, want, "{n}");
    }
}

#[test]
fn local_text_does_not_reach_the_findings_and_the_text_sent_is_valid_json() {
    for n in ["french-windows", "japanese-windows", "russian-windows"] {
        let (v, sent, _) = run(n);
        let shown = v["findings"].to_string();
        for t in LOCAL_TEXT {
            assert!(!shown.contains(t), "{n}: {t} reached a finding");
        }
        // The text that is sent is valid JSON whatever the script.
        assert!(serde_json::from_str::<Value>(&sent).is_ok(), "{n}");
    }
}
