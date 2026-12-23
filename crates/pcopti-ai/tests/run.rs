//! The call flow with a mock transport: every row of the spec's table, with no API call and no key.
use pcopti_ai::{analyse, Analysis, CallError, Model, NotRun, RawReply, Request, Stop, Transport, Usage, SYSTEM_PROMPT};
use pcopti_core::scan::{build_input, evaluate, parse_time, AiInput, Catalog, Diagnosis, FactFile};
use std::sync::Mutex;

struct Mock {
    replies: Mutex<Vec<Result<RawReply, CallError>>>,
    sent: Mutex<Vec<(String, String)>>,
}

impl Mock {
    fn new(mut r: Vec<Result<RawReply, CallError>>) -> Mock {
        r.reverse();
        Mock { replies: Mutex::new(r), sent: Mutex::new(vec![]) }
    }
}

impl Transport for Mock {
    async fn send(&self, request: &Request) -> Result<RawReply, CallError> {
        self.sent.lock().unwrap().push((request.system.to_string(), request.user.clone()));
        self.replies.lock().unwrap().pop().expect("more calls than replies")
    }
}

fn input() -> AiInput {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../pcopti-core/tests/fixtures/pcs/crash-power");
    let file: FactFile = serde_json::from_str(&std::fs::read_to_string(root.with_extension("json")).unwrap()).unwrap();
    let now = parse_time("2026-12-22T12:00:00Z").unwrap();
    build_input(&file, &evaluate(&file, now), now, &Catalog::default(), "").unwrap()
}

const GOOD: &str = r#"{"summary":"Two restarts with no crash record.","problems":[{"title":"Power loss or hang","confidence":"Likely",
 "explanation":"The PC restarted twice without a crash record.","evidence_ids":["crash.unclean_restart@0","crash.unclean_restart@1"],
 "against_ids":[],"fix_ids":[],"manual_step_ids":[],"confirm_by":"No more restarts for a week."}],"next_checks":[]}"#;

fn reply(stop: Stop, text: &str) -> Result<RawReply, CallError> {
    Ok(RawReply { stop, text: text.into(), usage: Usage { input_tokens: 1_000_000, output_tokens: 100_000 }, request_id: None })
}

async fn run(replies: Vec<Result<RawReply, CallError>>) -> (Analysis, Mock) {
    let m = Mock::new(replies);
    let a = analyse(&m, Model::Opus, Some(&input())).await;
    (a, m)
}

fn not_run(a: &Analysis) -> &NotRun {
    match a {
        Analysis::NotRun { why, .. } => why,
        Analysis::Done { .. } => panic!("expected the AI part not to run"),
    }
}

#[tokio::test]
async fn a_good_answer_is_checked_and_costed() {
    let (a, m) = run(vec![reply(Stop::EndTurn, GOOD)]).await;
    let Analysis::Done { checked, cost, .. } = a else { panic!() };
    assert_eq!(checked.diagnosis.problems.len(), 1);
    // 1M input at $4 and 0.1M output at $20 on Opus.
    assert!((cost.dollars - 6.0).abs() < 1e-9, "{}", cost.dollars);
    let sent = m.sent.lock().unwrap();
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].0, SYSTEM_PROMPT);
    assert_eq!(sent[0].1, input().to_json(), "the preview is what is sent");
}

#[tokio::test]
async fn nothing_to_analyse_makes_no_call() {
    let m = Mock::new(vec![]);
    let a = analyse(&m, Model::Opus, None).await;
    assert_eq!(not_run(&a), &NotRun::NothingToAnalyse);
    assert!(m.sent.lock().unwrap().is_empty());
}

#[tokio::test]
async fn refusal_and_early_stops_are_never_read_as_answers() {
    for stop in [Stop::Refusal(Some("x".into())), Stop::MaxTokens, Stop::Other("tool_use".into())] {
        // The text is a perfectly good answer; it must still be ignored.
        let (a, m) = run(vec![reply(stop, GOOD)]).await;
        assert!(matches!(not_run(&a), NotRun::Refused | NotRun::Stopped));
        assert_eq!(m.sent.lock().unwrap().len(), 1, "no retry");
    }
}

#[tokio::test]
async fn a_failed_schema_is_tried_once_more_and_both_are_billed() {
    let (a, m) = run(vec![reply(Stop::SchemaEnforcementFailed, "{}"), reply(Stop::EndTurn, GOOD)]).await;
    let Analysis::Done { cost, .. } = a else { panic!() };
    assert_eq!(m.sent.lock().unwrap().len(), 2);
    assert!((cost.dollars - 12.0).abs() < 1e-9);
    let (a, m) = run(vec![reply(Stop::SchemaEnforcementFailed, "{}"), reply(Stop::SchemaEnforcementFailed, GOOD)]).await;
    assert_eq!(not_run(&a), &NotRun::Stopped);
    assert_eq!(m.sent.lock().unwrap().len(), 2, "only one retry");
}

#[tokio::test]
async fn bad_json_and_oversized_replies_do_not_run() {
    let (a, _) = run(vec![reply(Stop::EndTurn, "not json")]).await;
    assert_eq!(not_run(&a), &NotRun::BadAnswer);
    let (a, _) = run(vec![reply(Stop::EndTurn, &GOOD.replace("Power loss or hang", "x"))]).await;
    assert!(matches!(a, Analysis::Done { .. }));
    let big = format!("{GOOD}{}", " ".repeat(1 << 20));
    let (a, _) = run(vec![reply(Stop::EndTurn, &big)]).await;
    assert_eq!(not_run(&a), &NotRun::TooLong);
    let empty = r#"{"summary":" ","problems":[],"next_checks":[]}"#;
    let (a, _) = run(vec![reply(Stop::EndTurn, empty)]).await;
    assert_eq!(not_run(&a), &NotRun::BadAnswer, "an empty summary is not a healthy answer");
    let extra = GOOD.replace("\"next_checks\":[]", "\"next_checks\":[],\"command\":\"del C:\\\\\"");
    let (a, _) = run(vec![reply(Stop::EndTurn, &extra)]).await;
    assert_eq!(not_run(&a), &NotRun::BadAnswer);
}

#[tokio::test]
async fn call_errors_map_to_their_messages_and_are_not_retried() {
    for (e, want) in [
        (CallError::KeyRejected, NotRun::KeyRejected),
        (CallError::BadRequest("x".into()), NotRun::NotAvailable),
        (CallError::Busy, NotRun::Busy),
        (CallError::Timeout, NotRun::Failed),
        (CallError::Unreachable, NotRun::Offline),
        (CallError::Other("x".into()), NotRun::Failed),
    ] {
        let (a, m) = run(vec![Err(e)]).await;
        assert_eq!(not_run(&a), &want);
        assert_eq!(m.sent.lock().unwrap().len(), 1);
        assert!(!want.message().is_empty());
    }
}

#[test]
fn the_schema_uses_only_what_the_service_accepts() {
    let schema = serde_json::to_string(&schemars::schema_for!(Diagnosis)).unwrap();
    for bad in ["oneOf", "\"not\"", "minimum", "maximum", "multipleOf", "patternProperties", "\"additionalProperties\":true"] {
        assert!(!schema.contains(bad), "schema has {bad}: {schema}");
    }
    // The SDK rewrites the schema before sending; check what it actually sends.
    let sent = serde_json::to_string(&anthropic::types::messages::JsonOutputFormat::for_type::<Diagnosis>()).unwrap();
    for bad in ["oneOf", "\"not\"", "minimum", "maximum", "multipleOf", "patternProperties", "\"additionalProperties\":true"] {
        assert!(!sent.contains(bad), "sent schema has {bad}: {sent}");
    }
    assert!(sent.contains("additionalProperties"));
}

#[test]
fn the_prompt_keeps_its_main_rules() {
    for must in ["Healthy is a valid answer", "not_checked", "untrusted", "never recommend turning off", "A single event is never Likely"] {
        assert!(SYSTEM_PROMPT.to_lowercase().contains(&must.to_lowercase()), "prompt lost: {must}");
    }
}

#[tokio::test]
async fn with_no_connection_the_answer_says_so_plainly_and_the_rule_findings_stand() {
    let (a, m) = run(vec![Err(CallError::Unreachable)]).await;
    let why = not_run(&a);
    assert_eq!(why, &NotRun::Offline);
    let text = why.message();
    assert!(text.contains("could not reach") && text.contains("Every other check ran"), "{text}");
    assert_eq!(m.sent.lock().unwrap().len(), 1, "one attempt, no retry loop");
}
