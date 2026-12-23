//! Talking to GitHub for updates: list releases, fetch release notes, download an installer
//! and start it. Every decision (which release, which file, is it trustworthy) is made in
//! pcopti_core::updates; this file only does the network and the files.
//!
//! Nothing about the user or the PC is sent: a plain GET with a User-Agent that names the app
//! and its version, which GitHub requires.

use pcopti_core::updates::{self, InstallPlan, Release};
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

const API: &str = "https://api.github.com/repos/lmeyer1710-web/PC-Opti";
/// The release list and notes are small; a larger answer is not what we asked for.
const MAX_JSON_BYTES: u64 = 4 * 1024 * 1024;

/// The only client identity an update request carries: a generic name and this version.
pub fn user_agent() -> String {
    format!("PC-Opti-updater/{}", env!("CARGO_PKG_VERSION"))
}

#[allow(deprecated)] // the ring provider has no post-quantum key exchange; that is fine for plain downloads
pub(crate) fn agent() -> ureq::Agent {
    use ureq::tls::{RootCerts, TlsConfig, TlsProvider};
    let tls = TlsConfig::builder()
        .provider(TlsProvider::Rustls)
        .root_certs(RootCerts::WebPki)
        .unversioned_rustls_crypto_provider(Arc::new(rustls::crypto::ring::default_provider()))
        .build();
    ureq::Agent::config_builder()
        .tls_config(tls)
        .https_only(true) // a redirect to plain http is refused
        .max_redirects(5)
        .timeout_connect(Some(Duration::from_secs(10)))
        .timeout_global(Some(Duration::from_secs(20 * 60)))
        .user_agent(user_agent())
        .build()
        .into()
}

fn get_json(path: &str) -> Result<String, String> {
    let url = format!("{API}{path}");
    let mut resp = agent()
        .get(&url)
        .header("Accept", "application/vnd.github+json")
        .header("X-GitHub-Api-Version", "2022-11-28")
        .config()
        .timeout_global(Some(Duration::from_secs(20)))
        .build()
        .call()
        .map_err(|e| format!("Could not reach GitHub: {e}"))?;
    resp.body_mut().with_config().limit(MAX_JSON_BYTES).read_to_string().map_err(|e| format!("Could not read GitHub's answer: {e}"))
}

/// The newest releases, drafts excluded by GitHub for unauthenticated callers anyway.
pub fn fetch_releases() -> Result<Vec<Release>, String> {
    updates::parse_releases(&get_json("/releases?per_page=30")?)
}

/// One release by tag, for its notes.
pub fn fetch_release(tag: &str) -> Result<Release, String> {
    if !updates::is_safe_tag(tag) {
        return Err("Not a release tag".into());
    }
    updates::parse_release(&get_json(&format!("/releases/tags/{tag}"))?)
}

/// Where the installer is saved: a folder of its own under the user's temp folder.
pub fn download_dir() -> PathBuf {
    std::env::temp_dir().join("PC-Opti-update")
}

/// File name used on disk. Built from the version, never from the asset name GitHub sent.
fn local_name(plan: &InstallPlan) -> String {
    let v: String = plan.version.chars().filter(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-')).collect();
    format!("PC-Opti-{v}-setup.exe")
}

/// SHA-256 of a file as lower-case hex.
pub fn sha256_file(path: &Path) -> Result<(u64, String), String> {
    let mut f = std::fs::File::open(path).map_err(|e| e.to_string())?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    let mut total = 0u64;
    loop {
        let n = f.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total += n as u64;
    }
    Ok((total, hex(&hasher.finalize())))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Downloads the installer for `plan` and checks it. Returns its path only when the size (and
/// the SHA-256, when GitHub gave one) match. A bad file is deleted.
pub fn download(plan: &InstallPlan) -> Result<PathBuf, String> {
    // The caller got the plan from updates::decide, but check again where it matters.
    if !updates::is_release_download_url(&plan.url, &plan.tag) {
        return Err("Refusing to download from an unofficial address".into());
    }
    let dir = download_dir();
    std::fs::create_dir_all(&dir).map_err(|e| format!("Could not create the download folder: {e}"))?;
    // Remove older installers so the folder never grows.
    if let Ok(rd) = std::fs::read_dir(&dir) {
        for e in rd.flatten() {
            let _ = std::fs::remove_file(e.path());
        }
    }
    let dest = dir.join(local_name(plan));
    let part = dir.join("download.part");
    let result = (|| -> Result<(), String> {
        let mut resp = agent().get(&plan.url).header("Accept", "application/octet-stream").call().map_err(|e| format!("Download failed: {e}"))?;
        let mut body = resp.body_mut().as_reader();
        let mut out = std::fs::File::create(&part).map_err(|e| e.to_string())?;
        let mut buf = vec![0u8; 64 * 1024];
        let mut total = 0u64;
        loop {
            let n = body.read(&mut buf).map_err(|e| format!("Download interrupted: {e}"))?;
            if n == 0 {
                break;
            }
            total += n as u64;
            if total > plan.size {
                return Err("The download is larger than GitHub lists".into());
            }
            out.write_all(&buf[..n]).map_err(|e| e.to_string())?;
        }
        out.flush().map_err(|e| e.to_string())?;
        drop(out);
        let (size, sum) = sha256_file(&part)?;
        updates::verify_download(plan, size, &sum)?;
        // Signed update: fetch the detached signature and check it against the built-in key(s) before keeping the file.
        let sig = fetch_signature(plan)?;
        updates::verify_signature(plan, &sum, sig.as_deref())?;
        if let Some(sig) = &sig {
            std::fs::write(sig_path(&dest), sig).map_err(|e| e.to_string())?;
        }
        std::fs::rename(&part, &dest).map_err(|e| e.to_string())
    })();
    if let Err(e) = result {
        let _ = std::fs::remove_file(&part);
        return Err(e);
    }
    Ok(dest)
}

fn sig_path(installer: &Path) -> PathBuf {
    let mut s = installer.as_os_str().to_owned();
    s.push(".sig");
    PathBuf::from(s)
}

/// The detached signature for `plan`, a few bytes. None when the release has none (allowed only while no key is built in).
fn fetch_signature(plan: &InstallPlan) -> Result<Option<Vec<u8>>, String> {
    let Some(url) = &plan.sig_url else { return Ok(None) };
    if !updates::is_release_download_url(url, &plan.tag) {
        return Err("Refusing to download a signature from an unofficial address".into());
    }
    let mut resp = agent().get(url).header("Accept", "application/octet-stream").call().map_err(|e| format!("Could not download the signature: {e}"))?;
    let bytes = resp.body_mut().with_config().limit(updates::MAX_SIGNATURE_BYTES as u64).read_to_vec().map_err(|e| format!("Could not read the signature: {e}"))?;
    Ok(Some(bytes))
}

/// Runs the NSIS installer silently and detached, then starts PC-Opti again if the installer
/// has not. It waits for the installer process itself only (`Start-Process -Wait` would also
/// wait for the app the installer starts, and then relaunch it after the user closed it). The caller must exit the app right after, so the installer can replace its files.
///
/// The installer is per user (Tauri's default `currentUser` mode, installing to
/// %LOCALAPPDATA%\PC-Opti), so `/S` needs no administrator prompt. `/UPDATE` tells Tauri's
/// installer it is replacing an existing install.
#[cfg(windows)]
pub fn run_installer(installer: &Path, plan: &InstallPlan, relaunch: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;
    // Re-check the file right before running it.
    let (size, sum) = sha256_file(installer)?;
    updates::verify_download(plan, size, &sum)?;
    // The signature is checked again on the bytes about to run, not trusted from the download step.
    updates::verify_signature(plan, &sum, std::fs::read(sig_path(installer)).ok().as_deref())?;
    let q = crate::powershell::quote;
    let name = relaunch.file_stem().and_then(|s| s.to_str()).unwrap_or("pc-opti");
    let script = format!(
        "$p = Start-Process -FilePath {inst} -ArgumentList '/S','/UPDATE' -PassThru; \
         $p.WaitForExit(); \
         Start-Sleep -Seconds 4; \
         if (-not (Get-Process -Name {name} -ErrorAction SilentlyContinue)) {{ if (Test-Path -LiteralPath {exe}) {{ Start-Process -FilePath {exe} }} }}",
        inst = q(&installer.to_string_lossy()),
        name = q(name),
        exe = q(&relaunch.to_string_lossy()),
    );
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const DETACHED_PROCESS: u32 = 0x0000_0008;
    const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
    std::process::Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", &script])
        .creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("Could not start the installer: {e}"))
}

#[cfg(not(windows))]
pub fn run_installer(_installer: &Path, _plan: &InstallPlan, _relaunch: &Path) -> Result<(), String> {
    Err(crate::NOT_WINDOWS.into())
}

/// Opens a release's page on GitHub in the default browser. Only this project's own release
/// pages can be opened, whatever the caller passes.
pub fn open_release_page(tag: &str) -> Result<(), String> {
    if !updates::is_safe_tag(tag) {
        return Err("Not a release tag".into());
    }
    let url = format!("https://github.com/lmeyer1710-web/PC-Opti/releases/tag/{tag}");
    crate::powershell::run(&format!("Start-Process {}", crate::powershell::quote(&url))).map(|_| ())
}

#[cfg(test)]
mod tests {

    #[test]
    fn update_requests_carry_only_a_generic_client_name_and_version() {
        let ua = user_agent();
        let (name, ver) = ua.split_once('/').expect("name/version");
        assert_eq!(name, "PC-Opti-updater");
        assert!(ver.split('.').count() == 3 && ver.split('.').all(|p| !p.is_empty() && p.chars().all(|c| c.is_ascii_digit())), "{ua}");
    }

    #[test]
    fn no_update_request_adds_an_identifier() {
        // The production half of this file (before the tests) may set only these headers and must not read the
        // environment, the machine or the user, nor add a query string, a cookie or a credential.
        let src = include_str!("updater.rs");
        let prod = src.split("#[cfg(test)]").next().unwrap();
        for part in prod.split(".header(").skip(1) {
            let name = part.split('"').nth(1).unwrap();
            assert!(["Accept", "X-GitHub-Api-Version"].contains(&name), "header {name} is not on the list");
        }
        for banned in [".query(", "Authorization", "Cookie", "Referer", "X-Forwarded", "env::var", "USERNAME", "COMPUTERNAME", "hostname", "machine_id", "MachineGuid", "now_local", ".send_form(", ".send_json(", ".post("] {
            assert!(!prod.contains(banned), "the updater mentions {banned}");
        }
        // Every address it can ask for is the project's release API, or a download the API named and
        // `refuses_an_unofficial_download_address` limits to the project's own release assets.
        assert!(prod.contains("const API: &str = \"https://api.github.com/repos/"));
    }
    use super::*;

    #[test]
    fn hashes_a_file() {
        let p = std::env::temp_dir().join(format!("pcopti-sha-{}.bin", std::process::id()));
        std::fs::write(&p, b"abc").unwrap();
        let (n, h) = sha256_file(&p).unwrap();
        let _ = std::fs::remove_file(&p);
        assert_eq!(n, 3);
        assert_eq!(h, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    }

    #[test]
    fn local_name_ignores_the_asset_name() {
        let plan = InstallPlan { version: "0.7.0-beta.1".into(), tag: "v0.7.0-beta.1".into(), name: "..\\evil.exe".into(), url: String::new(), size: 0, sha256: None, sig_url: None };
        assert_eq!(local_name(&plan), "PC-Opti-0.7.0-beta.1-setup.exe");
    }

    #[test]
    fn refuses_an_unofficial_download_address() {
        let plan = InstallPlan { version: "0.7.0".into(), tag: "v0.7.0".into(), name: "a".into(), url: "https://example.com/a.exe".into(), size: 5_000_000, sha256: None, sig_url: None };
        assert!(download(&plan).is_err());
    }
}

#[cfg(test)]
mod live {
    /// Real request to GitHub. Run by hand: cargo test live -- --ignored --nocapture
    #[test]
    #[ignore]
    fn lists_real_releases() {
        let list = super::fetch_releases().expect("releases");
        println!("{} releases", list.len());
        for r in &list {
            println!("{} draft={} pre={} assets={:?}", r.tag_name, r.draft, r.prerelease, r.assets.iter().map(|a| (&a.name, a.size, a.digest.is_some())).collect::<Vec<_>>());
        }
        println!("decision: {:?}", pcopti_core::updates::decide("0.0.1", &list));
        if let Some(r) = pcopti_core::updates::latest_release(&list) {
            let one = super::fetch_release(&r.tag_name).expect("by tag");
            println!("notes {} chars", one.body.unwrap_or_default().len());
        }
    }

    /// Downloads the real 0.6.0 installer and checks it against GitHub's digest (not run).
    #[test]
    #[ignore]
    fn downloads_and_verifies_real_installer() {
        let list = super::fetch_releases().unwrap();
        match pcopti_core::updates::decide("0.0.1", &list) {
            pcopti_core::updates::Decision::Install(mut plan) => {
                let p = super::download(&plan).expect("download");
                println!("ok {p:?}");
                plan.sha256 = Some("0".repeat(64));
                assert!(super::download(&plan).is_err(), "wrong digest must fail");
                assert!(!super::download_dir().join("download.part").exists());
                let _ = std::fs::remove_dir_all(super::download_dir());
            }
            other => panic!("{other:?}"),
        }
    }
}
