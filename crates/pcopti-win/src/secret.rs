//! The Claude API key, kept in Windows Credential Manager for the signed-in Windows account.
//!
//! The key goes in once from the settings screen and is never sent back to the web view: the UI can
//! only ask whether a key is saved, save a new one, or remove it. Code that calls Claude reads it with
//! [`load`] inside the Rust process.

/// The credential's name. Tests use another name, so running them can never touch a real saved key.
#[cfg(not(test))]
const TARGET: &str = "PC-Opti/claude-api-key";
#[cfg(test)]
const TARGET: &str = "PC-Opti/claude-api-key-TEST-DO-NOT-USE";

/// Cleans up what the user pasted and refuses anything that cannot be an API key.
pub fn validate_key(raw: &str) -> Result<String, String> {
    let key = raw.trim();
    if key.is_empty() {
        return Err("Paste your Claude API key first.".into());
    }
    if key.len() > 512 {
        return Err("That is too long to be an API key.".into());
    }
    if key.chars().any(|c| c.is_whitespace() || c.is_control() || !c.is_ascii()) {
        return Err("An API key has no spaces or special characters. Copy it again from the Claude Console.".into());
    }
    Ok(key.to_string())
}

#[cfg(windows)]
mod imp {
    use super::*;
    use windows_sys::Win32::Foundation::{FILETIME, ERROR_NOT_FOUND};
    use windows_sys::Win32::Security::Credentials::{CredDeleteW, CredFree, CredReadW, CredWriteW, CREDENTIALW, CRED_FLAGS, CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC};

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }
    fn last_error() -> (i32, String) {
        let e = std::io::Error::last_os_error();
        (e.raw_os_error().unwrap_or(0), e.to_string())
    }

    pub fn save(key: &str) -> Result<(), String> {
        let key = validate_key(key)?;
        let mut target = wide(TARGET);
        let mut blob = key.into_bytes();
        let cred = CREDENTIALW {
            Flags: 0 as CRED_FLAGS,
            Type: CRED_TYPE_GENERIC,
            TargetName: target.as_mut_ptr(),
            Comment: std::ptr::null_mut(),
            LastWritten: FILETIME { dwLowDateTime: 0, dwHighDateTime: 0 },
            CredentialBlobSize: blob.len() as u32,
            CredentialBlob: blob.as_mut_ptr(),
            Persist: CRED_PERSIST_LOCAL_MACHINE,
            AttributeCount: 0,
            Attributes: std::ptr::null_mut(),
            TargetAlias: std::ptr::null_mut(),
            UserName: std::ptr::null_mut(),
        };
        // SAFETY: `cred` points at buffers that live until the call returns, and CredWriteW copies them.
        let ok = unsafe { CredWriteW(&cred, 0) };
        // The copy of the key in memory is cleared whatever happened.
        blob.iter_mut().for_each(|b| *b = 0);
        if ok == 0 {
            return Err(format!("Windows would not store the key: {}", last_error().1));
        }
        Ok(())
    }

    pub fn load() -> Result<Option<String>, String> {
        let target = wide(TARGET);
        let mut out: *mut CREDENTIALW = std::ptr::null_mut();
        // SAFETY: `target` is a nul-terminated string and `out` receives a buffer that is freed below.
        let ok = unsafe { CredReadW(target.as_ptr(), CRED_TYPE_GENERIC, 0, &mut out) };
        if ok == 0 {
            let (code, text) = last_error();
            return if code == ERROR_NOT_FOUND as i32 { Ok(None) } else { Err(format!("Windows would not give the key back: {text}")) };
        }
        // SAFETY: CredReadW succeeded, so `out` points at a credential whose blob is `CredentialBlobSize` bytes.
        let key = unsafe {
            let c = &*out;
            let bytes = std::slice::from_raw_parts(c.CredentialBlob, c.CredentialBlobSize as usize);
            let s = String::from_utf8(bytes.to_vec());
            CredFree(out as *const _);
            s
        };
        key.map(Some).map_err(|_| "The saved key is damaged. Remove it and paste it again.".to_string())
    }

    pub fn clear() -> Result<(), String> {
        let target = wide(TARGET);
        // SAFETY: `target` is a nul-terminated string.
        let ok = unsafe { CredDeleteW(target.as_ptr(), CRED_TYPE_GENERIC, 0) };
        if ok == 0 {
            let (code, text) = last_error();
            if code != ERROR_NOT_FOUND as i32 {
                return Err(format!("Windows would not remove the key: {text}"));
            }
        }
        Ok(())
    }
}

#[cfg(not(windows))]
mod imp {
    use crate::NOT_WINDOWS;
    pub fn save(_: &str) -> Result<(), String> { Err(NOT_WINDOWS.into()) }
    pub fn load() -> Result<Option<String>, String> { Err(NOT_WINDOWS.into()) }
    pub fn clear() -> Result<(), String> { Err(NOT_WINDOWS.into()) }
}

/// Stores the key, replacing any earlier one.
pub fn save(key: &str) -> Result<(), String> {
    validate_key(key)?;
    imp::save(key)
}
/// The saved key, for code that calls Claude. Never hand this to the web view.
pub fn load() -> Result<Option<String>, String> {
    imp::load()
}
pub fn is_saved() -> Result<bool, String> {
    imp::load().map(|k| k.is_some())
}
/// Removes the key. Nothing saved is not an error.
pub fn clear() -> Result<(), String> {
    imp::clear()
}

#[cfg(test)]
mod tests {
    use super::validate_key;

    #[test]
    fn a_pasted_key_is_trimmed() {
        assert_eq!(validate_key("  sk-ant-abc123\r\n").unwrap(), "sk-ant-abc123");
    }

    #[test]
    fn things_that_cannot_be_a_key_are_refused() {
        assert!(validate_key("").is_err());
        assert!(validate_key("   ").is_err());
        assert!(validate_key("sk-ant abc").is_err(), "a space inside");
        assert!(validate_key("sk-ant-\u{00e9}").is_err(), "not plain text");
        assert!(validate_key(&"a".repeat(513)).is_err(), "too long");
    }

    /// Saves, reads back, replaces and removes a key through the real Credential Manager, under the test name.
    #[cfg(windows)]
    #[test]
    fn windows_round_trip_save_load_replace_clear() {
        super::clear().unwrap();
        assert_eq!(super::load().unwrap(), None);
        super::save("sk-ant-test-one").unwrap();
        assert_eq!(super::load().unwrap().as_deref(), Some("sk-ant-test-one"));
        assert!(super::is_saved().unwrap());
        super::save("sk-ant-test-two").unwrap();
        assert_eq!(super::load().unwrap().as_deref(), Some("sk-ant-test-two"));
        super::clear().unwrap();
        assert_eq!(super::load().unwrap(), None);
        super::clear().unwrap(); // removing nothing is not an error
    }

    #[cfg(not(windows))]
    #[test]
    fn off_windows_nothing_is_stored() {
        assert!(super::save("sk-ant-abc").is_err());
        assert!(super::is_saved().is_err());
    }
}
