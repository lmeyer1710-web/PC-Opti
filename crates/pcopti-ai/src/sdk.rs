use crate::run::{CallError, Model, RawReply, Request, Stop, Transport, Usage};
use anthropic::types::messages::{ContentBlock, EffortLevel, JsonOutputFormat, MessageCreateParams, MessageParam, Model as SdkModel, OutputConfig, StopReason};
use anthropic::{CallError as SdkError, Client};
use pcopti_core::scan::Diagnosis;
use std::time::Duration;

/// Talks to the real service. The key is read by the caller (from Windows Credential Manager) and handed in;
/// it is never put in an environment variable, never logged, and the client is built per call and dropped.
pub struct AnthropicTransport {
    api_key: String,
}

impl AnthropicTransport {
    pub fn new(api_key: String) -> Self {
        // `ring` is the only crypto provider in the tree; installing it by name guards against a second one
        // arriving later, which would make rustls panic on first use. Already installed is fine.
        #[allow(deprecated)] // the only provider in the tree; the newer one adds algorithms we do not build
        let _ = rustls::crypto::ring::default_provider().install_default();
        AnthropicTransport { api_key }
    }
}

// No Debug: it would print the key.
impl Transport for AnthropicTransport {
    async fn send(&self, request: &Request) -> Result<RawReply, CallError> {
        let client = Client::builder()
            .api_key(self.api_key.clone())
            .timeout(Duration::from_secs(150))
            .build()
            .map_err(|_| CallError::Other("could not set up the client".into()))?;
        let model = match request.model {
            Model::Opus => SdkModel::ClaudeOpus5_6,
            Model::Sonnet => SdkModel::ClaudeSonnet5_6,
        };
        // Format and effort in one call: a second output_config() replaces the first. No temperature, tools,
        // prefill or thinking setting: the 5.x models reject them or have no use for them.
        let params = MessageCreateParams::new(model, [MessageParam::user(request.user.clone())], i64::from(request.max_tokens))
            .system(request.system)
            .output_config(OutputConfig::new().format(JsonOutputFormat::for_type::<Diagnosis>()).effort(EffortLevel::Medium));
        let reply = client.messages().create(&params).await.map_err(map_error)?;
        let text = reply
            .content
            .iter()
            .rev()
            .find_map(|b| match b {
                ContentBlock::Text(t) => Some(t.text.clone()),
                _ => None,
            })
            .unwrap_or_default();
        let stop = match &reply.stop_reason {
            Some(StopReason::EndTurn) => Stop::EndTurn,
            Some(StopReason::MaxTokens) => Stop::MaxTokens,
            Some(StopReason::Refusal) => Stop::Refusal(None),
            Some(StopReason::SchemaEnforcementFailed) => Stop::SchemaEnforcementFailed,
            Some(other) => Stop::Other(format!("{other:?}")),
            None => Stop::Other("none".into()),
        };
        Ok(RawReply {
            stop,
            text,
            usage: Usage { input_tokens: reply.usage.input_tokens.max(0) as u64, output_tokens: reply.usage.output_tokens.max(0) as u64 },
            request_id: reply.request_id().map(str::to_string),
        })
    }
}

fn map_error(e: SdkError) -> CallError {
    match e {
        SdkError::Api(a) => match a.status().as_u16() {
            401 => CallError::KeyRejected,
            400 => CallError::BadRequest("the service refused the request".into()),
            429 | 529 => CallError::Busy,
            s => CallError::Other(format!("HTTP {s}")),
        },
        SdkError::Timeout(_) => CallError::Timeout,
        SdkError::Connection(_) => CallError::Unreachable,
        // The text of other errors can hold request details; keep only the kind.
        _ => CallError::Other("the call failed".into()),
    }
}
