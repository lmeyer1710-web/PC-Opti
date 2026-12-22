//! The scanner's brain: facts in, findings out. No Windows calls and no AI.
//!
//! A collector (a separate program) writes a facts file in the layout of `fact-format.md`. This module reads
//! it and applies fixed rules to it. Every rule is a plain function of the facts, so the same facts always
//! give the same findings, and each finding points at the facts behind it.
//!
//! Two rules are never broken here: a fact that could not be read is "not checked", never "fine", and a
//! missing fact is treated the same way.

pub mod apply;
mod ai_input;
mod crashes;
mod diagnosis;
mod fact;
mod known_report;
pub mod known_download;
pub mod known_issues;
mod rules;
mod view;

pub use fact::{parse_time, Fact, FactFile, FactState, Facts, Privacy, Record, Time};
pub use ai_input::{build_input, fmt_time, AiInput, Catalog, CatalogItem};
pub use diagnosis::{check, Checked, Confidence, Diagnosis, NextCheck, Problem};
pub use view::{catalog, finding_title, manual_steps, opinions, view, CatalogItemFull, OpinionView, ScanReportView};
pub use known_report::{known_report, KnownIssueView, KnownReport, KnownSource};
pub use crashes::{app_crash_groups, CrashGroup};
pub use rules::{evaluate, Finding, Report};

#[cfg(test)]
mod tests;
