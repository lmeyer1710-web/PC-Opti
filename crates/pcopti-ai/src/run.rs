use crate::SYSTEM_PROMPT;
use pcopti_core::scan::{check, AiInput, Checked, Diagnosis};
use std::future::Future;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Model {
    /// The plan's choice.
    Opus,
    /// The cheaper setting.
    Sonnet,
}

impl Model {
    pub fn id(self) -> &'static str {
        match self {
            Model::Opus => "claude-opus-5-6",
            Model::Sonnet => "claude-sonnet-5-6",
        }
    }
    /// Dollars per million input and output tokens (cached model table of 10 December).
    fn price(self) -> (f64, f64) {
        match self {
            Model::Opus => (4.0, 20.0),
            Model::Sonnet => (2.0, 10.0),
        }
    }
}

/// What is sent: the fixed prompt and the input document, nothing else.
#[derive(Clone, Debug)]
pub struct Request {
    pub model: Model,
    pub system: &'static str,
    pub user: String,
    pub max_tokens: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Stop {
    EndTurn,
    /// With the policy category, if the service gave one. Never log the evidence.
    Refusal(Option<String>),
    MaxTokens,
    SchemaEnforcementFailed,
    /// Anything else: tool use, pause, stop sequence, a reason this version does not know.
    Other(String),
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Usage {
    pub input_tokens: u64,
    pub output_tokens: u64,
}

#[derive(Clone, Debug)]
pub struct RawReply {
    pub stop: Stop,
    /// The text of the last text block.
    pub text: String,
    pub usage: Usage,
    pub request_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CallError {
    /// HTTP 401.
    KeyRejected,
    /// HTTP 400: a bug, the schema, or a retention setting. The text has no evidence in it.
    BadRequest(String),
    /// 429 or 529 after the SDK's own retries.
    Busy,
    Timeout,
    /// The service could not be reached at all (no network, blocked, DNS).
    Unreachable,
    Other(String),
}

/// How a request gets to the model. The real one is [`crate::AnthropicTransport`]; tests use a mock, so no test
/// makes an API call.
pub trait Transport {
    fn send(&self, request: &Request) -> impl Future<Output = Result<RawReply, CallError>> + Send;
}

/// Why the AI part did not run. The rule findings are shown either way.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum NotRun {
    NothingToAnalyse,
    Refused,
    Stopped,
    TooLong,
    BadAnswer,
    KeyRejected,
    NotAvailable,
    Busy,
    /// No connection to the service. Everything else on this PC still worked.
    Offline,
    Failed,
}

impl NotRun {
    /// The sentence for the screen.
    pub fn message(&self) -> &'static str {
        match self {
            NotRun::NothingToAnalyse => "Nothing could be read from this PC, so there was nothing to analyse.",
            NotRun::KeyRejected => "The key was rejected. Check it in Settings.",
            NotRun::NotAvailable => "The service rejected the request. This can be a setting on your account, or a fault in PC-Opti.",
            NotRun::Busy => "The service is busy. Try again later.",
            NotRun::Offline => "Lathe could not reach the AI service, so the AI part did not run. Every other check ran on this PC and is not affected.",
            _ => "The AI part didn't run. The findings above come from fixed rules and are not affected.",
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Cost {
    pub usage: Usage,
    pub dollars: f64,
}

#[derive(Debug)]
pub enum Analysis {
    /// `request_id` is for support and the log; it holds no evidence.
    Done { checked: Checked, cost: Cost, request_id: Option<String> },
    NotRun { why: NotRun, cost: Cost, request_id: Option<String> },
}

const MAX_TOKENS: u32 = 16_000;
const MAX_REPLY_BYTES: usize = 64 * 1024;

fn add(c: &mut Cost, model: Model, u: Usage) {
    c.usage.input_tokens += u.input_tokens;
    c.usage.output_tokens += u.output_tokens;
    let (i, o) = model.price();
    c.dollars += u.input_tokens as f64 / 1e6 * i + u.output_tokens as f64 / 1e6 * o;
}

/// Sends the input, reads the stop reason first, checks the answer. A refusal or an early stop is not an error
/// of the call and is never read as an answer. Only a failed schema is tried a second time, because the service
/// says a resend can succeed; it is billed, and the cost shows both.
pub async fn analyse<T: Transport>(transport: &T, model: Model, input: Option<&AiInput>) -> Analysis {
    let mut cost = Cost::default();
    let Some(input) = input else { return Analysis::NotRun { why: NotRun::NothingToAnalyse, cost, request_id: None } };
    let request = Request { model, system: SYSTEM_PROMPT, user: input.to_json(), max_tokens: MAX_TOKENS };
    for attempt in 0..2 {
        let reply = match transport.send(&request).await {
            Ok(r) => r,
            Err(e) => {
                let why = match e {
                    CallError::KeyRejected => NotRun::KeyRejected,
                    CallError::BadRequest(_) => NotRun::NotAvailable,
                    CallError::Busy => NotRun::Busy,
                    CallError::Unreachable => NotRun::Offline,
                    CallError::Timeout | CallError::Other(_) => NotRun::Failed,
                };
                return Analysis::NotRun { why, cost, request_id: None };
            }
        };
        add(&mut cost, model, reply.usage);
        match reply.stop {
            Stop::EndTurn => {
                let id = reply.request_id.clone();
                if reply.text.len() > MAX_REPLY_BYTES {
                    return Analysis::NotRun { why: NotRun::TooLong, cost, request_id: id };
                }
                return match serde_json::from_str::<Diagnosis>(reply.text.trim()) {
                    // A reply with no summary is a cut-off or empty one, not "healthy".
                    Ok(d) if d.summary.trim().is_empty() => Analysis::NotRun { why: NotRun::BadAnswer, cost, request_id: id },
                    Ok(d) => Analysis::Done { checked: check(d, input), cost, request_id: id },
                    Err(_) => Analysis::NotRun { why: NotRun::BadAnswer, cost, request_id: id },
                };
            }
            Stop::SchemaEnforcementFailed if attempt == 0 => continue,
            Stop::Refusal(_) => return Analysis::NotRun { why: NotRun::Refused, cost, request_id: reply.request_id },
            _ => return Analysis::NotRun { why: NotRun::Stopped, cost, request_id: reply.request_id },
        }
    }
    Analysis::NotRun { why: NotRun::Stopped, cost, request_id: None }
}
