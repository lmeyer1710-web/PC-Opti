//! The Claude step of the scanner.
//!
//! It reads facts and rule findings and returns an explanation. It cannot change anything: this crate does not
//! depend on `pcopti-win`, and the answer type has no field for a command, a path or a value. See
//! `pcopti_core::scan::diagnosis` for the checks that every answer goes through.

mod run;
mod sdk;

pub use run::{analyse, Analysis, Cost, CallError, Model, NotRun, RawReply, Request, Stop, Transport, Usage};
pub use sdk::AnthropicTransport;

/// The fixed instructions sent with every request. One file, so changes show up in review.
pub const SYSTEM_PROMPT: &str = include_str!("system_prompt.txt");
