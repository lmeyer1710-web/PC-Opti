//! The error every command can hand to the screen: a short code the screen can branch on and one plain
//! sentence that is safe to show as it is.
//!
//! A command that turns an OS or parse error into an `AppError` gets a fixed sentence for its kind of failure;
//! the raw error text (which can hold a path with the user's name, or translated Windows wording) is never
//! passed on. Old commands that still return a plain `String` keep working: a string becomes code `failed`
//! with its text as the message, so they can be converted one at a time.

use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ErrorCode {
    /// Windows did not allow the read or change.
    Denied,
    /// The file, key or item is not there.
    NotFound,
    /// A file is there but cannot be read as what it should be (empty, cut off, not valid JSON).
    Damaged,
    /// Something else has it open or is using it; trying again later may work.
    Busy,
    /// This Windows or this hardware does not offer it.
    Unsupported,
    /// A network step could not be reached.
    Offline,
    /// It works, but only when Lathe runs as administrator.
    NeedsAdmin,
    /// Anything else.
    Failed,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct AppError {
    pub code: ErrorCode,
    pub message: String,
}

/// Longest message the screen is given.
const MAX_MESSAGE: usize = 300;

impl AppError {
    /// The message is cleaned: control characters become spaces, and it is cut to 300 characters.
    pub fn new(code: ErrorCode, message: impl AsRef<str>) -> AppError {
        let cleaned: String = message.as_ref().chars().map(|c| if c.is_control() { ' ' } else { c }).collect();
        let cleaned = cleaned.trim();
        let message = if cleaned.is_empty() { fixed_text(code).to_string() } else { cleaned.chars().take(MAX_MESSAGE).collect() };
        AppError { code, message }
    }

    /// The fixed sentence for this kind of failure.
    pub fn of(code: ErrorCode) -> AppError {
        AppError { code, message: fixed_text(code).to_string() }
    }
}

fn fixed_text(code: ErrorCode) -> &'static str {
    match code {
        ErrorCode::Denied => "Windows did not allow this.",
        ErrorCode::NotFound => "Lathe could not find it.",
        ErrorCode::Damaged => "The saved file could not be read, so Lathe left it alone.",
        ErrorCode::Busy => "Something else is using it right now. Try again in a moment.",
        ErrorCode::Unsupported => "This PC or this version of Windows does not offer it.",
        ErrorCode::Offline => "Lathe could not reach the network for this.",
        ErrorCode::NeedsAdmin => "This works only when Lathe runs as administrator.",
        ErrorCode::Failed => "Something went wrong.",
    }
}

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl From<String> for AppError {
    fn from(s: String) -> AppError {
        AppError::new(ErrorCode::Failed, s)
    }
}

impl From<&str> for AppError {
    fn from(s: &str) -> AppError {
        AppError::new(ErrorCode::Failed, s)
    }
}

impl From<std::io::Error> for AppError {
    /// Only the kind (and the Windows error number) is used, never the text.
    fn from(e: std::io::Error) -> AppError {
        use std::io::ErrorKind::*;
        // 5 access denied, 2 and 3 file or path not found, 32 and 33 sharing and lock violations.
        let code = match (e.kind(), e.raw_os_error()) {
            (PermissionDenied, _) | (_, Some(5)) => ErrorCode::Denied,
            (NotFound, _) | (_, Some(2)) | (_, Some(3)) => ErrorCode::NotFound,
            (InvalidData | UnexpectedEof, _) => ErrorCode::Damaged,
            (WouldBlock | TimedOut | Interrupted, _) | (_, Some(32)) | (_, Some(33)) => ErrorCode::Busy,
            (ConnectionRefused | ConnectionReset | ConnectionAborted | NotConnected | AddrNotAvailable | BrokenPipe, _) => ErrorCode::Offline,
            (Unsupported, _) => ErrorCode::Unsupported,
            _ => ErrorCode::Failed,
        };
        AppError::of(code)
    }
}

impl From<serde_json::Error> for AppError {
    /// A file that is not valid JSON, or is cut off, is damaged; the parser's own text (which can quote the
    /// file) is dropped.
    fn from(_: serde_json::Error) -> AppError {
        AppError::of(ErrorCode::Damaged)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Error, ErrorKind};

    #[test]
    fn denied_permission_is_denied_and_the_os_text_is_not_passed_on() {
        let e = Error::new(ErrorKind::PermissionDenied, r"Access is denied. (os error 5) C:\Users\Louis\AppData\x.json");
        let a = AppError::from(e);
        assert_eq!(a.code, ErrorCode::Denied);
        assert!(!a.message.contains("Louis") && !a.message.contains("C:"));
        assert_eq!(AppError::from(Error::from_raw_os_error(5)).code, ErrorCode::Denied);
    }

    #[test]
    fn a_missing_file_is_not_found() {
        let missing = std::fs::read_to_string("/definitely/not/here/lathe.json").unwrap_err();
        let a = AppError::from(missing);
        assert_eq!(a.code, ErrorCode::NotFound);
        assert!(!a.message.contains("definitely"));
        assert_eq!(AppError::from(Error::from_raw_os_error(2)).code, ErrorCode::NotFound);
        assert_eq!(AppError::from(Error::from_raw_os_error(3)).code, ErrorCode::NotFound);
    }

    #[test]
    fn bad_json_empty_or_cut_off_is_damaged_and_never_quotes_the_file() {
        for text in ["", "{", r#"{"secret":"hunter2""#, "not json at all", "[1, 2,"] {
            let err = serde_json::from_str::<serde_json::Value>(text).unwrap_err();
            let a = AppError::from(err);
            assert_eq!(a.code, ErrorCode::Damaged, "{text}");
            assert!(!a.message.contains("hunter2") && !a.message.contains("line"));
        }
    }

    #[test]
    fn locked_files_are_busy_and_other_kinds_are_mapped() {
        assert_eq!(AppError::from(Error::from_raw_os_error(32)).code, ErrorCode::Busy);
        assert_eq!(AppError::from(Error::from_raw_os_error(33)).code, ErrorCode::Busy);
        assert_eq!(AppError::from(Error::new(ErrorKind::TimedOut, "x")).code, ErrorCode::Busy);
        assert_eq!(AppError::from(Error::new(ErrorKind::ConnectionRefused, "x")).code, ErrorCode::Offline);
        assert_eq!(AppError::from(Error::new(ErrorKind::InvalidData, "x")).code, ErrorCode::Damaged);
        assert_eq!(AppError::from(Error::new(ErrorKind::Other, "x")).code, ErrorCode::Failed);
    }

    #[test]
    fn a_plain_string_stays_a_failed_error_with_its_text_cleaned() {
        let a = AppError::from("Run a scan first.".to_string());
        assert_eq!((a.code, a.message.as_str()), (ErrorCode::Failed, "Run a scan first."));
        let long = AppError::from("x".repeat(1000));
        assert_eq!(long.message.chars().count(), 300);
        let ctl = AppError::from("a\u{0}b\nc\u{1b}[31m");
        assert!(!ctl.message.chars().any(|c| c.is_control()));
        let empty = AppError::from("   ");
        assert_eq!(empty.message, "Something went wrong.");
    }

    #[test]
    fn it_serializes_as_a_code_and_a_message() {
        let v = serde_json::to_value(AppError::of(ErrorCode::NeedsAdmin)).unwrap();
        assert_eq!(v["code"], "needs_admin");
        assert!(v["message"].as_str().unwrap().contains("administrator"));
        let all = [ErrorCode::Denied, ErrorCode::NotFound, ErrorCode::Damaged, ErrorCode::Busy, ErrorCode::Unsupported, ErrorCode::Offline, ErrorCode::NeedsAdmin, ErrorCode::Failed];
        for c in all {
            let v = serde_json::to_value(AppError::of(c)).unwrap();
            assert!(v["code"].as_str().unwrap().chars().all(|ch| ch.is_ascii_lowercase() || ch == '_'));
            assert!(!v["message"].as_str().unwrap().is_empty());
        }
    }
}
