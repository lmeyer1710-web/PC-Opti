//! The decisions behind automatic updates, with no network and no files: reading versions,
//! choosing the newest release, choosing and vetting its installer, reading the GitHub
//! `digest` field, when to retry after a failure and when to show the changelog.
//!
//! The app fetches the JSON and downloads the file; everything it must decide about them
//! happens here so it is unit tested.

use serde::{Deserialize, Serialize};
use std::cmp::Ordering;

/// The only place an installer may be downloaded from today.
pub const RELEASE_URL_PREFIX: &str = "https://github.com/lmeyer1710-web/PC-Opti/releases/download/";
/// Every place an installer may come from: the repository under both of its names, same owner. If the repository
/// is renamed to Lathe, GitHub starts listing downloads under the new name, and installs must not stop working.
pub const RELEASE_URL_PREFIXES: [&str; 2] = [RELEASE_URL_PREFIX, "https://github.com/lmeyer1710-web/Lathe/releases/download/"];
/// Smallest and largest installer accepted. Anything outside is not a PC-Opti installer.
pub const MIN_INSTALLER_BYTES: u64 = 1_000_000;
pub const MAX_INSTALLER_BYTES: u64 = 500_000_000;

// ---------------------------------------------------------------- versions

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Version {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
    /// Dot-separated pre-release identifiers ("beta.2"); empty for a normal release.
    pub pre: Vec<String>,
}

impl Version {
    /// Reads "1.2.3", "v1.2.3", "1.2.3-beta.1" or "1.2.3+build". Anything else is None.
    pub fn parse(text: &str) -> Option<Version> {
        let t = text.trim();
        let t = t.strip_prefix('v').or_else(|| t.strip_prefix('V')).unwrap_or(t);
        let t = t.split('+').next()?; // build metadata never affects order
        let (core, pre) = match t.split_once('-') {
            Some((c, p)) => (c, Some(p)),
            None => (t, None),
        };
        let mut nums = core.split('.');
        let num = |s: Option<&str>| -> Option<u64> {
            let s = s?;
            if s.is_empty() || !s.bytes().all(|b| b.is_ascii_digit()) || (s.len() > 1 && s.starts_with('0')) {
                return None;
            }
            s.parse().ok()
        };
        let (major, minor, patch) = (num(nums.next())?, num(nums.next())?, num(nums.next())?);
        if nums.next().is_some() {
            return None;
        }
        let pre = match pre {
            None => Vec::new(),
            Some(p) => {
                let ids: Vec<String> = p.split('.').map(str::to_string).collect();
                if ids.iter().any(|i| i.is_empty() || !i.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')) {
                    return None;
                }
                ids
            }
        };
        Some(Version { major, minor, patch, pre })
    }
}

impl PartialOrd for Version {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Version {
    fn cmp(&self, o: &Self) -> Ordering {
        (self.major, self.minor, self.patch)
            .cmp(&(o.major, o.minor, o.patch))
            .then_with(|| match (self.pre.is_empty(), o.pre.is_empty()) {
                (true, true) => Ordering::Equal,
                (true, false) => Ordering::Greater, // 1.0.0 is newer than 1.0.0-rc.1
                (false, true) => Ordering::Less,
                (false, false) => cmp_pre(&self.pre, &o.pre),
            })
    }
}

fn cmp_pre(a: &[String], b: &[String]) -> Ordering {
    for (x, y) in a.iter().zip(b) {
        let ord = match (x.parse::<u64>(), y.parse::<u64>()) {
            (Ok(m), Ok(n)) => m.cmp(&n),
            (Ok(_), Err(_)) => Ordering::Less, // numbers sort before words
            (Err(_), Ok(_)) => Ordering::Greater,
            (Err(_), Err(_)) => x.cmp(y),
        };
        if ord != Ordering::Equal {
            return ord;
        }
    }
    a.len().cmp(&b.len())
}

/// True only when `latest` is strictly newer than `current`. Equal, older or unreadable
/// versions never update, so the app can never be downgraded.
pub fn is_newer(current: &str, latest: &str) -> bool {
    match (Version::parse(current), Version::parse(latest)) {
        (Some(c), Some(l)) => l > c,
        _ => false,
    }
}

// ---------------------------------------------------------------- releases

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
pub struct Asset {
    pub name: String,
    #[serde(default)]
    pub size: u64,
    #[serde(default)]
    pub browser_download_url: String,
    /// "sha256:<hex>" on assets uploaded after GitHub added digests; null before.
    #[serde(default)]
    pub digest: Option<String>,
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
pub struct Release {
    pub tag_name: String,
    #[serde(default)]
    pub draft: bool,
    #[serde(default)]
    pub prerelease: bool,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub html_url: String,
    #[serde(default)]
    pub assets: Vec<Asset>,
}

/// Reads the `/releases` list (an array) from GitHub.
pub fn parse_releases(json: &str) -> Result<Vec<Release>, String> {
    serde_json::from_str(json).map_err(|e| format!("Unexpected answer from GitHub: {e}"))
}

/// Reads one release (`/releases/tags/<tag>`).
pub fn parse_release(json: &str) -> Result<Release, String> {
    serde_json::from_str(json).map_err(|e| format!("Unexpected answer from GitHub: {e}"))
}

/// The release with the highest version. Drafts and tags that are not versions are ignored;
/// pre-releases count, because the current releases are all published as pre-releases.
pub fn latest_release(releases: &[Release]) -> Option<&Release> {
    releases.iter().filter(|r| !r.draft).filter_map(|r| Version::parse(&r.tag_name).map(|v| (v, r))).max_by(|a, b| a.0.cmp(&b.0)).map(|(_, r)| r)
}

/// Product names the installer and its install folder may carry. The product is being renamed from PC-Opti to
/// Lathe; an old copy must accept the new name and a new copy the old one, so a rename cannot strand anyone.
const PRODUCT_NAMES: [&str; 2] = ["pc-opti", "lathe"];

/// The NSIS installer among a release's files: `PC-Opti_<version>_x64-setup.exe` or `Lathe_<version>_x64-setup.exe`.
/// The name must be the product name followed by `_`, so `lathe-evil_...` or `pc-optimizer...` do not count.
pub fn select_installer(release: &Release) -> Option<&Asset> {
    release.assets.iter().find(|a| {
        let n = a.name.to_ascii_lowercase();
        PRODUCT_NAMES.iter().any(|p| n.strip_prefix(p).is_some_and(|rest| rest.starts_with('_')))
            && n.ends_with("x64-setup.exe")
            && !n.contains('/')
            && !n.contains('\\')
    })
}

/// "sha256:ABC..." as lower-case hex, or None when absent or malformed.
pub fn parse_digest(digest: Option<&str>) -> Option<String> {
    let hex = digest?.trim().strip_prefix("sha256:")?.to_ascii_lowercase();
    (hex.len() == 64 && hex.bytes().all(|b| b.is_ascii_hexdigit())).then_some(hex)
}

/// True when `url` is a file of release `tag` on this project's own GitHub releases page.
pub fn is_release_download_url(url: &str, tag: &str) -> bool {
    let Some(rest) = RELEASE_URL_PREFIXES.iter().find_map(|p| url.strip_prefix(p)) else { return false };
    let Some((t, file)) = rest.split_once('/') else { return false };
    let safe = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_' | b'+'));
    t == tag && safe(t) && safe(file) && !file.contains("..")
}

/// A tag that is safe to put in a URL path.
pub fn is_safe_tag(tag: &str) -> bool {
    !tag.is_empty() && tag.len() <= 64 && tag.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_' | b'+')) && !tag.contains("..")
}

/// What to download and how to check it.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct InstallPlan {
    pub version: String,
    pub tag: String,
    pub name: String,
    pub url: String,
    /// Exact size GitHub reports; the download must match it.
    pub size: u64,
    /// Lower-case SHA-256 from GitHub's `digest` field. When None the install relies on the
    /// official URL and the exact size alone.
    pub sha256: Option<String>,
    /// Where the detached signature (`<installer>.sig`) is, when the release has one.
    pub sig_url: Option<String>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Decision {
    Install(InstallPlan),
    UpToDate,
    /// A newer release exists but cannot be installed; the text says why.
    Refused(String),
}

/// Decides what to do about the newest release, given the running version.
pub fn decide(current: &str, releases: &[Release]) -> Decision {
    let Some(latest) = latest_release(releases) else { return Decision::UpToDate };
    if !is_newer(current, &latest.tag_name) {
        return Decision::UpToDate;
    }
    let version = Version::parse(&latest.tag_name).map(|v| render(&v)).unwrap_or_default();
    let Some(asset) = select_installer(latest) else {
        return Decision::Refused(format!("Version {version} has no installer attached yet"));
    };
    // The file must be this release's own installer, not an older one attached by mistake.
    if !asset.name.to_ascii_lowercase().contains(&format!("_{}_", version.to_ascii_lowercase())) {
        return Decision::Refused(format!("The installer attached to {version} is for a different version"));
    }
    if !is_safe_tag(&latest.tag_name) || !is_release_download_url(&asset.browser_download_url, &latest.tag_name) {
        return Decision::Refused(format!("The installer for {version} is not at the official release address"));
    }
    if !(MIN_INSTALLER_BYTES..=MAX_INSTALLER_BYTES).contains(&asset.size) {
        return Decision::Refused(format!("The installer for {version} has an unexpected size"));
    }
    let sha256 = parse_digest(asset.digest.as_deref());
    if asset.digest.as_deref().is_some_and(|d| !d.trim().is_empty()) && sha256.is_none() {
        return Decision::Refused(format!("The checksum for {version} is in a format PC-Opti does not understand"));
    }
    // A signed release carries `<installer>.sig`. Once a public key is built in, no signature means no install.
    let sig_name = format!("{}.sig", asset.name);
    let sig_url = latest
        .assets
        .iter()
        .find(|a| a.name == sig_name && a.size > 0 && a.size <= MAX_SIGNATURE_BYTES as u64)
        .map(|a| a.browser_download_url.clone())
        .filter(|u| is_release_download_url(u, &latest.tag_name));
    if sig_url.is_none() && signature_required() {
        return Decision::Refused(format!("Version {version} is not signed, so it was not installed"));
    }
    Decision::Install(InstallPlan { version, tag: latest.tag_name.clone(), name: asset.name.clone(), url: asset.browser_download_url.clone(), size: asset.size, sha256, sig_url })
}

/// "0.7.0" or "0.7.0-beta.1", without any v prefix or build part.
pub fn render(v: &Version) -> String {
    let mut s = format!("{}.{}.{}", v.major, v.minor, v.patch);
    if !v.pre.is_empty() {
        s.push('-');
        s.push_str(&v.pre.join("."));
    }
    s
}

/// Checks a finished download. `actual_sha256` is the hash of the bytes on disk.
pub fn verify_download(plan: &InstallPlan, actual_size: u64, actual_sha256: &str) -> Result<(), String> {
    if actual_size != plan.size {
        return Err(format!("The download is {actual_size} bytes but GitHub lists {}", plan.size));
    }
    if let Some(want) = &plan.sha256 {
        if !want.eq_ignore_ascii_case(actual_sha256) {
            return Err("The download does not match GitHub's checksum, so it was not installed".to_string());
        }
    }
    Ok(())
}

// ---------------------------------------------------------------- signatures

/// Ed25519 public keys whose signature makes an installer trusted. The private key is kept off GitHub
/// (see docs/signed-updates.md). While this list is empty the app does not require a signature, so
/// releases made before the first key keep installing. Several keys may be listed so a key can be
/// replaced without stranding installs: ship the new key in a release signed with the old one.
pub const UPDATE_PUBLIC_KEYS: &[[u8; 32]] = &[];

/// A signature file is 64 bytes; anything much larger is not one.
pub const MAX_SIGNATURE_BYTES: usize = 4096;

/// True once at least one public key is built in; from then on only signed installers install.
pub fn signature_required() -> bool {
    !UPDATE_PUBLIC_KEYS.is_empty()
}

/// The exact bytes that are signed. Binding the tag and file name means a valid signature cannot be moved
/// onto another release or another file, which would otherwise allow a rollback to an old, signed installer.
pub fn signed_message(tag: &str, name: &str, sha256_hex: &str) -> Vec<u8> {
    format!("lathe-update-v1\n{tag}\n{name}\n{}\n", sha256_hex.to_ascii_lowercase()).into_bytes()
}

/// Checks `sig` (raw 64 bytes, or its hex text) over the installer's tag, name and SHA-256 against `keys`.
pub fn verify_signature_with(keys: &[[u8; 32]], tag: &str, name: &str, sha256_hex: &str, sig: &[u8]) -> Result<(), String> {
    use ed25519_dalek::{Signature, VerifyingKey};
    let raw: Vec<u8> = if sig.len() == 64 {
        sig.to_vec()
    } else {
        let t = std::str::from_utf8(sig).map_err(|_| "The signature file is not valid")?.trim();
        if t.len() != 128 || !t.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err("The signature file is not valid".into());
        }
        (0..64).map(|i| u8::from_str_radix(&t[2 * i..2 * i + 2], 16).unwrap_or(0)).collect()
    };
    let sig = Signature::from_slice(&raw).map_err(|_| "The signature file is not valid".to_string())?;
    let msg = signed_message(tag, name, sha256_hex);
    for k in keys {
        if let Ok(vk) = VerifyingKey::from_bytes(k) {
            if vk.verify_strict(&msg, &sig).is_ok() {
                return Ok(());
            }
        }
    }
    Err("The installer's signature does not match, so it was not installed".into())
}

/// The check the app uses: the built-in keys. With no keys built in it passes (see `UPDATE_PUBLIC_KEYS`).
pub fn verify_signature(plan: &InstallPlan, actual_sha256: &str, sig: Option<&[u8]>) -> Result<(), String> {
    if !signature_required() {
        return Ok(());
    }
    let sig = sig.ok_or("The installer has no signature, so it was not installed")?;
    verify_signature_with(UPDATE_PUBLIC_KEYS, &plan.tag, &plan.name, actual_sha256, sig)
}

// ---------------------------------------------------------------- saved state and timing

/// Everything the updater remembers between runs. Saved as updater.json.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, rename_all = "camelCase")]
pub struct UpdateState {
    /// Install updates without asking. Default on.
    pub auto_install: bool,
    /// The last version whose release notes were shown (or skipped on a fresh install).
    pub last_seen_version: Option<String>,
    /// Failed checks or installs in a row.
    pub failures: u32,
    /// Unix seconds of the last failure.
    pub last_failure_at: u64,
    /// The version an installer was last started for, and when (unix seconds).
    pub install_attempt: Option<(String, u64)>,
    /// Unix seconds when a check last reached GitHub and read the release list (0 = never).
    pub last_checked_at: u64,
}

impl Default for UpdateState {
    fn default() -> Self {
        UpdateState { auto_install: false, last_seen_version: None, failures: 0, last_failure_at: 0, install_attempt: None, last_checked_at: 0 }
    }
}

const HOUR: u64 = 3600;

/// Seconds to wait after `failures` failures in a row: 5 min, 10, 20 ... capped at 24 hours.
pub fn backoff_secs(failures: u32) -> u64 {
    if failures == 0 {
        return 0;
    }
    (300u64.saturating_mul(1u64 << (failures - 1).min(10))).min(24 * HOUR)
}

/// A launch-time check is skipped while a recent failure is still backing off. A check the
/// user asks for is never held back.
pub fn should_check(st: &UpdateState, now: u64, user_asked: bool) -> bool {
    user_asked || now >= st.last_failure_at.saturating_add(backoff_secs(st.failures))
}

/// Do not start the installer for the same version again within a day: if it failed once
/// (user cancelled, antivirus, file locked) retrying every launch would be a loop.
pub fn may_install(st: &UpdateState, version: &str, now: u64) -> bool {
    match &st.install_attempt {
        Some((v, at)) if v == version => now >= at.saturating_add(24 * HOUR),
        _ => true,
    }
}

/// What to do about the release notes at launch.
#[derive(Debug, PartialEq, Eq)]
pub enum Changelog {
    /// The app was updated: show the notes for this version, then remember it.
    Show,
    /// Nothing to show; just remember the running version.
    Remember,
    Nothing,
}

/// `had_data` is true when PC-Opti's data folder already existed, which tells an existing
/// user updating from a version that did not track this apart from a fresh install.
pub fn changelog_action(current: &str, last_seen: Option<&str>, had_data: bool) -> Changelog {
    let Some(cur) = Version::parse(current) else { return Changelog::Nothing };
    match last_seen.and_then(Version::parse) {
        Some(seen) if cur > seen => Changelog::Show,
        Some(seen) if cur == seen => Changelog::Nothing,
        Some(_) => Changelog::Remember, // reinstalled an older build: do not show old notes
        None if last_seen.is_none() && had_data => Changelog::Show,
        None => Changelog::Remember,
    }
}

/// The app was installed by the NSIS installer (per user, under %LOCALAPPDATA%\PC-Opti or %LOCALAPPDATA%\Lathe),
/// so running that installer again replaces this very copy. A dev build, a portable copy or an MSI install is
/// left alone.
pub fn is_nsis_install(exe: &str, local_app_data: &str) -> bool {
    let norm = |s: &str| s.replace('/', "\\").trim_end_matches('\\').to_ascii_lowercase();
    let (e, base) = (norm(exe), norm(local_app_data));
    !base.is_empty() && PRODUCT_NAMES.iter().any(|p| e.starts_with(&format!("{base}\\{p}\\")))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn v(s: &str) -> Version {
        Version::parse(s).unwrap_or_else(|| panic!("{s}"))
    }

    fn asset(name: &str, size: u64, digest: Option<&str>, tag: &str) -> Asset {
        Asset { name: name.into(), size, browser_download_url: format!("{RELEASE_URL_PREFIX}{tag}/{name}"), digest: digest.map(String::from) }
    }

    fn release(tag: &str, draft: bool, assets: Vec<Asset>) -> Release {
        Release { tag_name: tag.into(), draft, prerelease: true, body: Some("notes".into()), html_url: String::new(), assets }
    }

    const HEX: &str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    #[test]
    fn refuses_an_installer_for_another_version() {
        let r = vec![release("v0.9.0", false, vec![asset("PC-Opti_0.1.0_x64-setup.exe", 5_000_000, None, "v0.9.0")])];
        assert!(matches!(decide("0.6.0", &r), Decision::Refused(_)));
    }

    #[test]
    fn parses_versions() {
        assert_eq!(v("1.2.3"), v("v1.2.3"));
        assert_eq!(v("V1.2.3"), v("1.2.3"));
        assert_eq!(v("1.2.3+abc"), v("1.2.3"));
        assert_eq!(v("1.2.3-beta.2").pre, vec!["beta", "2"]);
        for bad in ["", "1.2", "1.2.3.4", "a.b.c", "1.02.3", "1.2.3-", "1.2.3-a..b", "latest", "v"] {
            assert!(Version::parse(bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn orders_like_semver() {
        // The ordering from the semver spec, lowest first.
        let order = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0"];
        for w in order.windows(2) {
            assert!(v(w[0]) < v(w[1]), "{} < {}", w[0], w[1]);
        }
        assert!(v("0.10.0") > v("0.9.0")); // numbers, not text
        assert_eq!(v("1.0.0+a").cmp(&v("1.0.0+b")), Ordering::Equal);
    }

    #[test]
    fn newer_is_strict_and_never_downgrades() {
        assert!(is_newer("0.6.1", "v0.7.0"));
        assert!(is_newer("0.6.1", "0.6.2"));
        assert!(is_newer("0.7.0-beta.1", "0.7.0"));
        assert!(!is_newer("0.6.1", "0.6.1"));
        assert!(!is_newer("0.6.1", "0.6.0"));
        assert!(!is_newer("0.7.0", "0.7.0-rc.1"));
        assert!(!is_newer("0.6.1", "nightly"));
        assert!(!is_newer("junk", "0.7.0"));
    }

    #[test]
    fn picks_highest_tag_skipping_drafts_and_non_versions() {
        let list = vec![
            release("v0.6.1", false, vec![]),
            release("v0.7.0-beta.1", false, vec![]),
            release("v0.9.0", true, vec![]), // draft
            release("nightly", false, vec![]),
            release("v0.10.0", false, vec![]),
            release("v0.7.0", false, vec![]),
        ];
        assert_eq!(latest_release(&list).unwrap().tag_name, "v0.10.0");
        assert!(latest_release(&[]).is_none());
        assert!(latest_release(&[release("v1.0.0", true, vec![])]).is_none());
    }

    #[test]
    fn finds_the_signature_next_to_the_installer() {
        let r = release("v0.9.0", false, vec![asset("Lathe_0.9.0_x64-setup.exe", 5_000_000, None, "v0.9.0"), asset("Lathe_0.9.0_x64-setup.exe.sig", 64, None, "v0.9.0"), asset("Other_0.9.0_x64-setup.exe.sig", 64, None, "v0.9.0")]);
        match decide("0.8.0", std::slice::from_ref(&r)) {
            Decision::Install(p) => assert!(p.sig_url.unwrap().ends_with("/Lathe_0.9.0_x64-setup.exe.sig")),
            other => panic!("{other:?}"),
        }
        let unsigned = release("v0.9.0", false, vec![asset("Lathe_0.9.0_x64-setup.exe", 5_000_000, None, "v0.9.0")]);
        match decide("0.8.0", std::slice::from_ref(&unsigned)) {
            Decision::Install(p) => assert!(p.sig_url.is_none()),
            Decision::Refused(_) => assert!(signature_required()),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn selects_the_nsis_installer() {
        let r = release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64_en-US.msi", 5_000_000, None, "v0.7.0"), asset("PC-Opti_0.7.0_x64-setup.exe", 5_000_000, None, "v0.7.0")]);
        assert_eq!(select_installer(&r).unwrap().name, "PC-Opti_0.7.0_x64-setup.exe");
        // The renamed product's installer is accepted as well; look-alike names are not.
        let lathe = release("v0.8.0", false, vec![asset("Lathe_0.8.0_x64_en-US.msi", 5_000_000, None, "v0.8.0"), asset("Lathe_0.8.0_x64-setup.exe", 5_000_000, None, "v0.8.0")]);
        assert_eq!(select_installer(&lathe).unwrap().name, "Lathe_0.8.0_x64-setup.exe");
        for bad in ["Lathe-evil_0.8.0_x64-setup.exe", "lathex_0.8.0_x64-setup.exe", "PC-Optimizer_0.8.0_x64-setup.exe", "evil-Lathe_0.8.0_x64-setup.exe"] {
            assert!(select_installer(&release("v0.8.0", false, vec![asset(bad, 5_000_000, None, "v0.8.0")])).is_none(), "{bad}");
        }
        let none = release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64_en-US.msi", 5_000_000, None, "v0.7.0"), asset("other.exe", 5_000_000, None, "v0.7.0")]);
        assert!(select_installer(&none).is_none());
        assert!(select_installer(&release("v0.7.0", false, vec![])).is_none());
    }

    #[test]
    fn reads_digests() {
        assert_eq!(parse_digest(Some(&format!("sha256:{HEX}"))).as_deref(), Some(HEX));
        assert_eq!(parse_digest(Some(&format!("sha256:{}", HEX.to_uppercase()))).as_deref(), Some(HEX));
        assert!(parse_digest(None).is_none());
        assert!(parse_digest(Some("")).is_none());
        assert!(parse_digest(Some("sha1:abcd")).is_none());
        assert!(parse_digest(Some("sha256:abcd")).is_none());
        assert!(parse_digest(Some(&format!("sha256:{}z", &HEX[1..]))).is_none());
    }

    #[test]
    fn only_official_release_urls_pass() {
        let ok = format!("{RELEASE_URL_PREFIX}v0.7.0/PC-Opti_0.7.0_x64-setup.exe");
        assert!(is_release_download_url(&ok, "v0.7.0"));
        assert!(!is_release_download_url(&ok, "v0.8.0")); // another release's file
        assert!(!is_release_download_url(&ok.replace("https", "http"), "v0.7.0"));
        assert!(!is_release_download_url("https://github.com/evil/PC-Opti/releases/download/v0.7.0/a.exe", "v0.7.0"));
        assert!(!is_release_download_url("https://github.com.evil.com/lmeyer1710-web/PC-Opti/releases/download/v0.7.0/a.exe", "v0.7.0"));
        assert!(!is_release_download_url(&format!("{RELEASE_URL_PREFIX}v0.7.0/../../x.exe"), "v0.7.0"));
        assert!(!is_release_download_url(&format!("{RELEASE_URL_PREFIX}v0.7.0/a.exe?x=1"), "v0.7.0"));
        // After a rename of the repository to Lathe, its downloads are still accepted, but only under the same owner.
        assert!(is_release_download_url("https://github.com/lmeyer1710-web/Lathe/releases/download/v0.7.0/Lathe_0.7.0_x64-setup.exe", "v0.7.0"));
        assert!(!is_release_download_url("https://github.com/evil/Lathe/releases/download/v0.7.0/Lathe_0.7.0_x64-setup.exe", "v0.7.0"));
        assert!(!is_release_download_url("https://github.com/lmeyer1710-web/Lathe/releases/download/v0.8.0/Lathe_0.7.0_x64-setup.exe", "v0.7.0"));
        assert!(!is_release_download_url("https://github.com/lmeyer1710-web/Lathe2/releases/download/v0.7.0/a.exe", "v0.7.0"));
        assert!(!is_release_download_url("https://github.com/lmeyer1710-web/lathe-evil/releases/download/v0.7.0/a.exe", "v0.7.0"));
        assert!(is_safe_tag("v0.7.0-beta.1"));
        assert!(!is_safe_tag("v1/../x"));
        assert!(!is_safe_tag(""));
    }

    #[test]
    fn decides_install_with_digest() {
        let d = format!("sha256:{HEX}");
        let r = vec![release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64-setup.exe", 5_000_000, Some(&d), "v0.7.0")])];
        match decide("0.6.1", &r) {
            Decision::Install(p) => {
                assert_eq!(p.version, "0.7.0");
                assert_eq!(p.tag, "v0.7.0");
                assert_eq!(p.sha256.as_deref(), Some(HEX));
                assert_eq!(p.size, 5_000_000);
            }
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn decides_install_without_digest_on_official_url() {
        let r = vec![release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64-setup.exe", 5_000_000, None, "v0.7.0")])];
        match decide("0.6.1", &r) {
            Decision::Install(p) => assert!(p.sha256.is_none()),
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn refuses_what_cannot_be_trusted() {
        // Not at the official address.
        let mut a = asset("PC-Opti_0.7.0_x64-setup.exe", 5_000_000, None, "v0.7.0");
        a.browser_download_url = "https://example.com/PC-Opti_0.7.0_x64-setup.exe".into();
        assert!(matches!(decide("0.6.1", &[release("v0.7.0", false, vec![a])]), Decision::Refused(_)));
        // No installer.
        assert!(matches!(decide("0.6.1", &[release("v0.7.0", false, vec![])]), Decision::Refused(_)));
        // Absurd sizes.
        for size in [0, 10, MAX_INSTALLER_BYTES + 1] {
            let r = release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64-setup.exe", size, None, "v0.7.0")]);
            assert!(matches!(decide("0.6.1", &[r]), Decision::Refused(_)), "{size}");
        }
        // A digest that is present but not understood is not treated as absent.
        let r = release("v0.7.0", false, vec![asset("PC-Opti_0.7.0_x64-setup.exe", 5_000_000, Some("md5:abc"), "v0.7.0")]);
        assert!(matches!(decide("0.6.1", &[r]), Decision::Refused(_)));
    }

    #[test]
    fn up_to_date_and_downgrade_do_nothing() {
        let r = vec![release("v0.6.1", false, vec![asset("PC-Opti_0.6.1_x64-setup.exe", 5_000_000, None, "v0.6.1")])];
        assert_eq!(decide("0.6.1", &r), Decision::UpToDate);
        assert_eq!(decide("0.7.0", &r), Decision::UpToDate);
        assert_eq!(decide("0.6.1", &[]), Decision::UpToDate);
    }

    #[test]
    fn verifies_downloads() {
        let plan = InstallPlan { version: "0.7.0".into(), tag: "v0.7.0".into(), name: "x".into(), url: "u".into(), size: 100, sha256: Some(HEX.into()), sig_url: None };
        assert!(verify_download(&plan, 100, HEX).is_ok());
        assert!(verify_download(&plan, 100, &HEX.to_uppercase()).is_ok());
        assert!(verify_download(&plan, 99, HEX).is_err());
        assert!(verify_download(&plan, 100, &"0".repeat(64)).is_err());
        let no_digest = InstallPlan { sha256: None, ..plan };
        assert!(verify_download(&no_digest, 100, "anything").is_ok());
        assert!(verify_download(&no_digest, 101, "anything").is_err());
    }

    #[test]
    fn parses_github_json_with_missing_fields() {
        let json = r#"[{"tag_name":"v0.7.0","draft":false,"prerelease":true,"body":null,"html_url":"h",
            "assets":[{"name":"PC-Opti_0.7.0_x64-setup.exe","size":5000000,"browser_download_url":"u","digest":null,"extra":1}],"other":1},
            {"tag_name":"v0.6.0"}]"#;
        let list = parse_releases(json).unwrap();
        assert_eq!(list.len(), 2);
        assert!(list[0].assets[0].digest.is_none());
        assert!(list[1].assets.is_empty() && !list[1].draft);
        assert!(parse_releases("{\"message\":\"rate limited\"}").is_err());
        assert!(parse_release("not json").is_err());
    }

    #[test]
    fn backs_off_after_failures() {
        assert_eq!(backoff_secs(0), 0);
        assert_eq!(backoff_secs(1), 300);
        assert_eq!(backoff_secs(2), 600);
        assert_eq!(backoff_secs(3), 1200);
        assert_eq!(backoff_secs(40), 24 * 3600);
        let st = UpdateState { failures: 2, last_failure_at: 1000, ..Default::default() };
        assert!(!should_check(&st, 1100, false));
        assert!(should_check(&st, 1600, false));
        assert!(should_check(&st, 1100, true)); // the user asked
        assert!(should_check(&UpdateState::default(), 0, false));
    }

    #[test]
    fn does_not_loop_on_a_failing_installer() {
        let mut st = UpdateState::default();
        assert!(may_install(&st, "0.7.0", 5000));
        st.install_attempt = Some(("0.7.0".into(), 5000));
        assert!(!may_install(&st, "0.7.0", 5000 + 3600));
        assert!(may_install(&st, "0.7.0", 5000 + 24 * 3600));
        assert!(may_install(&st, "0.7.1", 5001)); // a newer release gets its own attempt
    }

    #[test]
    fn decides_about_the_changelog() {
        assert_eq!(changelog_action("0.7.0", Some("0.6.1"), true), Changelog::Show);
        assert_eq!(changelog_action("0.7.0", Some("0.7.0"), true), Changelog::Nothing);
        assert_eq!(changelog_action("0.7.0", Some("v0.7.0"), true), Changelog::Nothing);
        assert_eq!(changelog_action("0.6.1", Some("0.7.0"), true), Changelog::Remember);
        assert_eq!(changelog_action("0.7.0", Some("0.7.0-beta.1"), true), Changelog::Show);
        // Fresh install: remember, show nothing. Existing user from before tracking: show.
        assert_eq!(changelog_action("0.7.0", None, false), Changelog::Remember);
        assert_eq!(changelog_action("0.7.0", None, true), Changelog::Show);
        // A damaged value is replaced, not shown.
        assert_eq!(changelog_action("0.7.0", Some("garbage"), true), Changelog::Remember);
        assert_eq!(changelog_action("dev", Some("0.6.1"), true), Changelog::Nothing);
    }

    #[test]
    fn recognises_the_nsis_install_folder() {
        let base = r"C:\Users\me\AppData\Local";
        assert!(is_nsis_install(r"C:\Users\me\AppData\Local\PC-Opti\pc-opti.exe", base));
        assert!(is_nsis_install(r"c:/users/ME/appdata/local/pc-opti/pc-opti.exe", r"C:\Users\me\AppData\Local\"));
        assert!(!is_nsis_install(r"C:\Program Files\PC-Opti\pc-opti.exe", base));
        assert!(!is_nsis_install(r"C:\dev\PC-Opti\src-tauri\target\debug\pc-opti.exe", base));
        assert!(!is_nsis_install(r"C:\Users\me\AppData\Local\PC-Opti-evil\pc-opti.exe", base));
        assert!(!is_nsis_install(r"C:\x\pc-opti.exe", ""));
        // After the rename the per-user folder is Lathe; both count, look-alikes do not.
        assert!(is_nsis_install(r"C:\Users\me\AppData\Local\Lathe\lathe.exe", base));
        assert!(!is_nsis_install(r"C:\Users\me\AppData\Local\Lathe-evil\lathe.exe", base));
        assert!(!is_nsis_install(r"C:\Program Files\Lathe\lathe.exe", base));
    }

    #[test]
    fn old_state_files_load_with_defaults() {
        let st: UpdateState = serde_json::from_str("{}").unwrap();
        assert!(!st.auto_install);
        let st: UpdateState = serde_json::from_str(r#"{"autoInstall":true,"lastSeenVersion":"0.6.1"}"#).unwrap();
        assert!(st.auto_install);
        assert_eq!(st.last_seen_version.as_deref(), Some("0.6.1"));
    }

    #[cfg(test)]
    mod signing {
        use super::*;
        use ed25519_dalek::{Signer, SigningKey};

        fn key() -> SigningKey {
            let mut seed = [0u8; 32];
            getrandom::fill(&mut seed).unwrap();
            SigningKey::from_bytes(&seed)
        }
        const H: &str = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

        #[test]
        fn accepts_a_good_signature_raw_or_hex() {
            let k = key();
            let sig = k.sign(&signed_message("v1.0.0", "Lathe_1.0.0_x64-setup.exe", H)).to_bytes();
            let keys = [k.verifying_key().to_bytes()];
            assert!(verify_signature_with(&keys, "v1.0.0", "Lathe_1.0.0_x64-setup.exe", H, &sig).is_ok());
            let hex: String = sig.iter().map(|b| format!("{b:02x}")).collect();
            assert!(verify_signature_with(&keys, "v1.0.0", "Lathe_1.0.0_x64-setup.exe", &H.to_uppercase(), format!("{hex}\n").as_bytes()).is_ok());
        }

        #[test]
        fn refuses_anything_that_differs() {
            let k = key();
            let keys = [k.verifying_key().to_bytes()];
            let sig = k.sign(&signed_message("v1.0.0", "a-setup.exe", H)).to_bytes();
            assert!(verify_signature_with(&keys, "v1.0.1", "a-setup.exe", H, &sig).is_err(), "moved to another tag");
            assert!(verify_signature_with(&keys, "v1.0.0", "b-setup.exe", H, &sig).is_err(), "moved to another file");
            assert!(verify_signature_with(&keys, "v1.0.0", "a-setup.exe", &"0".repeat(64), &sig).is_err(), "different bytes");
            assert!(verify_signature_with(&[key().verifying_key().to_bytes()], "v1.0.0", "a-setup.exe", H, &sig).is_err(), "other key");
            assert!(verify_signature_with(&[], "v1.0.0", "a-setup.exe", H, &sig).is_err(), "no keys never passes here");
            assert!(verify_signature_with(&keys, "v1.0.0", "a-setup.exe", H, b"junk").is_err());
            assert!(verify_signature_with(&keys, "v1.0.0", "a-setup.exe", H, &[0u8; 64]).is_err());
        }

        #[test]
        fn a_second_key_allows_rotation() {
            let (old, new) = (key(), key());
            let sig = new.sign(&signed_message("v2", "a-setup.exe", H)).to_bytes();
            let keys = [old.verifying_key().to_bytes(), new.verifying_key().to_bytes()];
            assert!(verify_signature_with(&keys, "v2", "a-setup.exe", H, &sig).is_ok());
        }

        #[test]
        fn no_built_in_key_means_not_required_yet() {
            assert_eq!(signature_required(), !UPDATE_PUBLIC_KEYS.is_empty());
        }
    }
}
