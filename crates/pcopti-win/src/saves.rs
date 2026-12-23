//! The Windows side of save backup: where this PC's folders are, and downloading the Ludusavi
//! manifest (the list of where games keep their saves). The download happens only when the user
//! asks for it, goes to one fixed address, and sends nothing about the user or the PC.

use pcopti_core::saves_manifest::{Env, Manifest};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

/// Where the manifest is published (the repository's `data` branch, as its README says).
pub const MANIFEST_URL: &str = "https://raw.githubusercontent.com/mtkennerly/ludusavi-manifest/refs/heads/data/data/manifest.yaml";
/// The manifest is about 18 MB; anything past this is not it.
const MAX_BYTES: u64 = 64 * 1024 * 1024;

/// The folders placeholders stand for, from this user's environment.
pub fn env() -> Env {
    let var = |n: &str| std::env::var_os(n).map(PathBuf::from).unwrap_or_default();
    let home = var("USERPROFILE");
    // Documents may be moved (OneDrive, another drive): ask Windows, fall back to the usual place.
    let documents = {
        let moved = crate::winreg_impl::read_user_string(r"Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders", "Personal");
        if moved.trim().is_empty() { home.join("Documents") } else { PathBuf::from(moved) }
    };
    Env {
        win_documents: documents,
        win_app_data: var("APPDATA"),
        win_local_app_data: var("LOCALAPPDATA"),
        win_local_app_data_low: home.join("AppData").join("LocalLow"),
        win_public: var("PUBLIC"),
        win_program_data: var("PROGRAMDATA"),
        win_dir: var("WINDIR"),
        user_name: std::env::var("USERNAME").unwrap_or_default(),
        home,
    }
}

#[allow(deprecated)] // the ring provider has no post-quantum key exchange; that is fine for a public file
fn agent() -> ureq::Agent {
    use ureq::tls::{RootCerts, TlsConfig, TlsProvider};
    let tls = TlsConfig::builder().provider(TlsProvider::Rustls).root_certs(RootCerts::WebPki).unversioned_rustls_crypto_provider(Arc::new(rustls::crypto::ring::default_provider())).build();
    ureq::Agent::config_builder()
        .tls_config(tls)
        .https_only(true)
        .max_redirects(5)
        .timeout_connect(Some(Duration::from_secs(10)))
        .timeout_global(Some(Duration::from_secs(5 * 60)))
        .user_agent(format!("Lathe/{}", env!("CARGO_PKG_VERSION")))
        .build()
        .into()
}

/// What a refresh did.
#[derive(Debug, PartialEq, Eq)]
pub enum Refreshed {
    /// A newer list was downloaded and replaced the old one.
    Updated,
    /// GitHub said the list we have is still the latest.
    UpToDate,
}

fn etag_file(manifest: &Path) -> PathBuf {
    manifest.with_extension("etag")
}

/// Downloads the manifest to `manifest_path` unless the copy there is current (an `If-None-Match`
/// request with the saved ETag). The new file is read as a manifest *before* it replaces the old one,
/// so a bad download never destroys a good list.
pub fn refresh(manifest_path: &Path) -> Result<Refreshed, String> {
    let have = manifest_path.exists();
    let etag = if have { std::fs::read_to_string(etag_file(manifest_path)).ok().map(|s| s.trim().to_string()).filter(|s| !s.is_empty()) } else { None };
    let mut req = agent().get(MANIFEST_URL);
    if let Some(e) = &etag {
        req = req.header("If-None-Match", e);
    }
    let mut resp = req.call().map_err(|e| format!("Could not download the save-location list: {e}"))?;
    if resp.status().as_u16() == 304 {
        return Ok(Refreshed::UpToDate);
    }
    let new_etag = resp.headers().get("etag").and_then(|v| v.to_str().ok()).map(str::to_string);
    let text = resp.body_mut().with_config().limit(MAX_BYTES).read_to_string().map_err(|e| format!("Could not read the save-location list: {e}"))?;
    Manifest::parse(&text)?;
    if let Some(dir) = manifest_path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = manifest_path.with_extension("yaml.part");
    std::fs::File::create(&tmp).and_then(|mut f| f.write_all(text.as_bytes())).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, manifest_path).map_err(|e| e.to_string())?;
    // The new list is already in place. A saved tag is only a shortcut for next time, so failing to write
    // it is not a failed refresh: without it the next check just downloads the list again.
    match new_etag {
        Some(e) => {
            let _ = std::fs::write(etag_file(manifest_path), e);
        }
        None => {
            let _ = std::fs::remove_file(etag_file(manifest_path));
        }
    }
    Ok(Refreshed::Updated)
}
