//! The scanner's brain: facts in, findings out. No Windows calls and no AI.
//!
//! A collector (a separate program) writes a facts file in the layout of `fact-format.md`. This module reads
//! it and applies fixed rules to it. Every rule is a plain function of the facts, so the same facts always
//! give the same findings, and each finding points at the facts behind it.
//!
//! Two rules are never broken here: a fact that could not be read is "not checked", never "fine", and a
//! missing fact is treated the same way.

pub mod apply;
pub mod advice;
mod ai_input;
mod crashes;
mod boot_view;
mod startup_view;
mod devices_view;
mod reliability_view;
mod diagnosis;
mod digest;
mod fact;
mod known_report;
pub mod known_download;
pub mod known_issues;
mod rules;
mod first_scan;
mod evidence;
mod fixture_report;
mod severity;
mod self_test;
mod report_export;
mod ignore;
mod fixture_tool;
mod feedback;
mod support;
mod view;
pub mod win_support;
#[cfg(test)]
mod wording;

pub use first_scan::{first_scan_plan, PlanItem};
pub use evidence::tier_of as evidence_tier;
pub use fact::{parse_time, Fact, FactFile, FactState, Facts, Privacy, Record, Time};
pub use ai_input::{build_input, fmt_time, AiInput, Catalog, CatalogItem};
pub use diagnosis::{check, Checked, Confidence, Diagnosis, NextCheck, Problem};
pub use known_report::{known_report, KnownIssueView, KnownReport, KnownSource};
pub use digest::{error_digest, ErrorDigest, RecurringError};
pub use startup_view::{startup_entries, StartupEntry, StartupList};
pub use devices_view::{device_inventory, DeviceGroup, DeviceInventory};
pub use reliability_view::{reliability_timeline, ReliabilityDay, ReliabilityTimeline};
pub use boot_view::{boot_history, BootHistory, BootPoint};
pub use view::{catalog, finding_title, manual_steps, opinions, view, CatalogItemFull, ChangeView, FindingView, NoteView, OpinionView, ScanReportView, WorkView};
pub use crashes::{app_crash_groups, app_problem_timeline, CrashGroup, ProblemDay};
pub use rules::{evaluate, evaluate_touching, Finding, Report};
pub use severity::severity_of;
pub use fixture_report::fixture_report;
pub use self_test::{summarize as self_test, SelfTest, SelfTestStep};
pub use report_export::{html as report_html, markdown as report_markdown};
pub use ignore::{Applied, IgnoreList, Ignored, IgnoredView, ReappearedView};
pub use fixture_tool::{make_fixture, Fixture};
pub use support::{clean as redact_text, redact, redact_with, support_report};
pub use feedback::{Entry as FeedbackEntry, Feedback};

#[cfg(test)]
mod boundary;
#[cfg(test)]
mod tests;
