//! Upgrade swapper, planning part: which upscaler files a game ships, whether a newer trusted copy may replace
//! one, and how a swap is undone. Pure functions on names, versions and hashes, so they are tested everywhere.
//! The Windows crate finds the files, reads versions and signatures, hashes, copies and runs the plan.
//!
//! The rules (see lathe/upgrade-swapper-design.md): single-player games only; a new file must have a valid
//! signature from a short list of signers and a hash on the known list; nothing changes while the game runs;
//! undo never overwrites a file the game has changed since.

use serde::{Deserialize, Serialize};
use std::cmp::Ordering;

/// Signers whose files may be offered.
/// Exact certificate subject names, no prefix matching. AMD signs some files (FidelityFX SDK 1.1.4)
/// as "Advanced Micro Devices" without ", Inc.", so both exact spellings are listed.
pub const ALLOWED_SIGNERS: [&str; 4] = ["NVIDIA Corporation", "Advanced Micro Devices, Inc.", "Advanced Micro Devices", "Intel Corporation"];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Kind {
    DlssSuperResolution,
    DlssFrameGeneration,
    DlssRayReconstruction,
    FsrDx12,
    FsrVk,
    Xess,
}

/// Which upscaler a file name is, ignoring case. `None` for any other file.
pub fn kind_of(file_name: &str) -> Option<Kind> {
    match file_name.to_ascii_lowercase().as_str() {
        "nvngx_dlss.dll" => Some(Kind::DlssSuperResolution),
        "nvngx_dlssg.dll" => Some(Kind::DlssFrameGeneration),
        "nvngx_dlssd.dll" => Some(Kind::DlssRayReconstruction),
        "amd_fidelityfx_dx12.dll" => Some(Kind::FsrDx12),
        "amd_fidelityfx_vk.dll" => Some(Kind::FsrVk),
        "libxess.dll" => Some(Kind::Xess),
        _ => None,
    }
}

/// A file version such as `310.2.1.0`, kept as four numbers (missing trailing parts are 0).
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct Version(Vec<u32>);

impl Version {
    pub fn parse(s: &str) -> Option<Version> {
        let parts: Option<Vec<u32>> = s.trim().split('.').map(|p| p.parse::<u32>().ok()).collect();
        parts.filter(|p| p.len() <= 4).map(|mut p| {
            // Always four numbers, so equal versions are equal however they were written.
            p.resize(4, 0);
            Version(p)
        })
    }
}

impl Version {
    /// File versions as Windows writes them: `310.2.1.0`, `3, 7, 10, 0` or `3.7.10.0 (extra)`. Only the leading
    /// numbers count; anything with no leading number is not a version.
    pub fn parse_loose(s: &str) -> Option<Version> {
        let head = s.trim().split(|c: char| !(c.is_ascii_digit() || c == '.' || c == ',' || c == ' ')).next()?;
        let normal = head.split(|c: char| c == '.' || c == ',' || c.is_whitespace()).filter(|p| !p.is_empty()).collect::<Vec<_>>().join(".");
        Version::parse(&normal)
    }
}

impl TryFrom<String> for Version {
    type Error = String;
    fn try_from(s: String) -> Result<Self, String> {
        Version::parse(&s).ok_or_else(|| format!("not a version: {s}"))
    }
}

impl From<Version> for String {
    fn from(v: Version) -> String {
        v.0.iter().map(|n| n.to_string()).collect::<Vec<_>>().join(".")
    }
}

impl Ord for Version {
    fn cmp(&self, other: &Self) -> Ordering {
        let n = self.0.len().max(other.0.len());
        for i in 0..n {
            let (a, b) = (self.0.get(i).copied().unwrap_or(0), other.0.get(i).copied().unwrap_or(0));
            if a != b {
                return a.cmp(&b);
            }
        }
        Ordering::Equal
    }
}

impl PartialOrd for Version {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

/// Start of a file or folder name (lower case) that marks online anti-cheat. Matching by start catches variants
/// such as `EasyAntiCheat_EOS`, `BEService_x64.exe` and `BEClient_x64.dll`. A harmless file that starts the same
/// way only makes Lathe leave that game alone, which is the safe direction.
const ONLINE_PREFIXES: [&str; 13] = [
    "easyanticheat", "beservice", "beclient", "battleye", "xigncode", "gameguard", "pnkbstr", "start_protected_game", "faceit",
    "ricochet", "nprotect", "equ8", "anybrain",
];
/// Whole names that mark it too.
const ONLINE_NAMES: [&str; 3] = ["vgc.exe", "vgk.sys", "vanguard"];

/// Whether a game folder holds anti-cheat markers. `names` is every file and folder name found in the game's
/// folder (two levels deep is enough), ignoring case. Such a game is left alone.
pub fn is_online_game<S: AsRef<str>>(names: &[S]) -> bool {
    names.iter().any(|n| {
        let n = n.as_ref().to_ascii_lowercase();
        ONLINE_NAMES.contains(&n.as_str()) || ONLINE_PREFIXES.iter().any(|p| n.starts_with(p))
    })
}

/// One entry of the known-file list that ships with the app.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct KnownFile {
    pub kind: Kind,
    pub version: Version,
    /// SHA-256, lower-case hex.
    pub sha256: String,
    /// Where the file was taken from: an https address on a vendor's own site or repository.
    pub source: String,
    /// The day the entry was added, "YYYY-MM-DD".
    pub added: String,
}

/// Places a known file may be taken from. Anything else is refused when the list is read.
const SOURCE_PREFIXES: &[&str] = &[
    "https://github.com/NVIDIA/",
    "https://github.com/GPUOpen-LibrariesAndSDKs/",
    "https://github.com/GPUOpen-Effects/",
    "https://github.com/intel/",
    "https://developer.nvidia.com/",
    "https://download.nvidia.com/",
    "https://gpuopen.com/",
];

fn plain_date(s: &str) -> bool {
    let b = s.as_bytes();
    b.len() == 10
        && b[4] == b'-'
        && b[7] == b'-'
        && b.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
        && matches!(s[5..7].parse::<u32>(), Ok(1..=12))
        && matches!(s[8..10].parse::<u32>(), Ok(1..=31))
}

fn good_source(s: &str) -> bool {
    s.len() <= 300 && SOURCE_PREFIXES.iter().any(|p| s.starts_with(p) && s.len() > p.len()) && !s.chars().any(|c| c.is_whitespace() || c.is_control())
}

/// Reads the known-file list. Anything malformed is an error: a half-read list must not become an allow-list.
pub fn parse_known(json: &str) -> Result<Vec<KnownFile>, String> {
    let mut list: Vec<KnownFile> = serde_json::from_str(json).map_err(|e| e.to_string())?;
    for k in &mut list {
        k.sha256 = k.sha256.to_ascii_lowercase();
        if k.sha256.len() != 64 || !k.sha256.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(format!("bad hash for {:?} {}", k.kind, String::from(k.version.clone())));
        }
        if !good_source(&k.source) {
            return Err(format!("{:?} {}: the source must be an https address on a vendor's own site or repository", k.kind, String::from(k.version.clone())));
        }
        if !plain_date(&k.added) {
            return Err(format!("{:?} {}: the date added must be YYYY-MM-DD", k.kind, String::from(k.version.clone())));
        }
    }
    for (i, a) in list.iter().enumerate() {
        for b in &list[i + 1..] {
            if a.sha256 == b.sha256 {
                return Err(format!("the same hash is listed twice ({})", a.sha256));
            }
            if a.kind == b.kind && a.version == b.version {
                return Err(format!("{:?} {} is listed with two different hashes", a.kind, String::from(a.version.clone())));
            }
        }
    }
    Ok(list)
}

/// An upscaler file inside a game.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Installed {
    pub game_id: String,
    /// Path relative to the game's folder.
    pub rel_path: String,
    pub kind: Kind,
    pub version: Version,
    pub sha256: String,
}

/// A file somewhere on this PC that could replace one. The Windows side fills in the signature facts.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Candidate {
    pub source_path: String,
    pub kind: Kind,
    pub version: Version,
    pub sha256: String,
    pub signature_valid: bool,
    pub signer: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    OnlineGame,
    GameRunning,
    NoNewerTrustedFile,
}

impl Refusal {
    pub fn text(self) -> &'static str {
        match self {
            Refusal::OnlineGame => "This game has online anti-cheat, so Lathe leaves its files alone.",
            Refusal::GameRunning => "Close the game first. Lathe does not change files of a running game.",
            Refusal::NoNewerTrustedFile => "There is no newer file on this PC that Lathe can verify.",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SwapPlan {
    pub game_id: String,
    pub rel_path: String,
    pub kind: Kind,
    pub from_version: Version,
    pub from_sha256: String,
    pub to_version: Version,
    pub to_sha256: String,
    pub source_path: String,
}

/// Whether a candidate may be used: valid signature, allowed signer, and a hash the app knows for that exact
/// kind and version.
fn trusted(c: &Candidate, known: &[KnownFile]) -> bool {
    c.signature_valid
        && ALLOWED_SIGNERS.contains(&c.signer.as_str())
        && known.iter().any(|k| k.kind == c.kind && k.version == c.version && k.sha256 == c.sha256.to_ascii_lowercase())
}

/// Plans replacing one installed file with the newest trusted candidate of the same kind, if it is newer.
pub fn plan_swap(installed: &Installed, online: bool, game_running: bool, candidates: &[Candidate], known: &[KnownFile]) -> Result<SwapPlan, Refusal> {
    if online {
        return Err(Refusal::OnlineGame);
    }
    if game_running {
        return Err(Refusal::GameRunning);
    }
    let best = candidates
        .iter()
        .filter(|c| c.kind == installed.kind && c.version > installed.version && trusted(c, known))
        .max_by(|a, b| a.version.cmp(&b.version))
        .ok_or(Refusal::NoNewerTrustedFile)?;
    Ok(SwapPlan {
        game_id: installed.game_id.clone(),
        rel_path: installed.rel_path.clone(),
        kind: installed.kind,
        from_version: installed.version.clone(),
        from_sha256: installed.sha256.clone(),
        to_version: best.version.clone(),
        to_sha256: best.sha256.to_ascii_lowercase(),
        source_path: best.source_path.clone(),
    })
}

/// A game id as a folder name: letters, digits, `-` and `_` only, so an id can never name a path.
pub fn safe_dir_name(id: &str) -> String {
    let s: String = id.chars().map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' }).collect();
    if s.is_empty() { "game".into() } else { s }
}

/// What the Windows side read about one file: its version text and its signature.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FileInfo {
    pub path: String,
    pub version: Option<String>,
    /// Authenticode status as Windows words it: "Valid", "NotSigned", "HashMismatch" and so on.
    pub status: String,
    /// Subject of the signing certificate, such as `CN=NVIDIA Corporation, O=NVIDIA Corporation, C=US`.
    pub subject: Option<String>,
}

impl FileInfo {
    /// A signature counts only when Windows says exactly "Valid".
    pub fn signature_valid(&self) -> bool {
        self.status == "Valid"
    }
    pub fn signer(&self) -> String {
        self.subject.as_deref().and_then(signer_cn).unwrap_or_default()
    }
}

/// The common name in a certificate subject. Handles a quoted name that holds commas.
pub fn signer_cn(subject: &str) -> Option<String> {
    // "CN=" must start a part ("CN=..." first, or after ", "), not sit inside another value such as O=ACN=x.
    let at = if subject.starts_with("CN=") { 0 } else { subject.find(", CN=").map(|i| i + 2).or_else(|| subject.find(",CN=").map(|i| i + 1))? };
    let rest = &subject[at + 3..];
    let name = if let Some(q) = rest.strip_prefix('"') {
        q.split('"').next()?.to_string()
    } else {
        rest.split(',').next()?.trim().to_string()
    };
    if name.is_empty() { None } else { Some(name) }
}

/// Reads the list the PowerShell side prints. A single object (what PowerShell prints for one file) is a list of one.
pub fn parse_file_info(json: &str) -> Result<Vec<FileInfo>, String> {
    let v: serde_json::Value = serde_json::from_str(json.trim()).map_err(|e| e.to_string())?;
    let items = match v {
        serde_json::Value::Array(a) => a,
        serde_json::Value::Null => vec![],
        other => vec![other],
    };
    items.into_iter().map(|i| serde_json::from_value(i).map_err(|e| e.to_string())).collect()
}

/// What is written next to the backup so a swap can be undone later.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupManifest {
    pub game_id: String,
    pub rel_path: String,
    pub backup_file: String,
    pub original_sha256: String,
    pub written_sha256: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum UndoRefusal {
    /// The game replaced the file after Lathe did; restoring would overwrite its newer file.
    ChangedSince,
    GameRunning,
}

/// Whether the backup may be put back: only when the file on disk is still the one Lathe wrote.
pub fn plan_undo(m: &BackupManifest, current_sha256: &str, game_running: bool) -> Result<(), UndoRefusal> {
    if game_running {
        return Err(UndoRefusal::GameRunning);
    }
    if !current_sha256.eq_ignore_ascii_case(&m.written_sha256) {
        return Err(UndoRefusal::ChangedSince);
    }
    Ok(())
}

/// Where a file stands compared with a swap Lathe made earlier.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SwapState {
    /// The file Lathe wrote is still there.
    InPlace,
    /// The game's own original file is back (Steam's "verify files", or a repair), so the swap is gone.
    BackToOriginal,
    /// Some other file is there: the game updated it, so the swap is gone.
    ReplacedByGame,
    /// The file could not be read.
    Unreadable,
}

impl SwapState {
    /// True when the swap Lathe made is no longer in the game, so the screen can offer to apply it again.
    pub fn is_reverted(self) -> bool {
        matches!(self, SwapState::BackToOriginal | SwapState::ReplacedByGame)
    }
}

/// Compares the file in the game now with the two files the manifest remembers. `current_sha256` is None when the
/// file could not be read.
pub fn swap_state(m: &BackupManifest, current_sha256: Option<&str>) -> SwapState {
    match current_sha256 {
        None => SwapState::Unreadable,
        Some(c) if c.eq_ignore_ascii_case(&m.written_sha256) => SwapState::InPlace,
        Some(c) if c.eq_ignore_ascii_case(&m.original_sha256) => SwapState::BackToOriginal,
        Some(_) => SwapState::ReplacedByGame,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const A: &str = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const B: &str = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const C: &str = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc";

    fn v(s: &str) -> Version {
        Version::parse(s).unwrap()
    }
    fn installed(ver: &str) -> Installed {
        Installed { game_id: "g1".into(), rel_path: "bin\\nvngx_dlss.dll".into(), kind: Kind::DlssSuperResolution, version: v(ver), sha256: A.into() }
    }
    fn cand(ver: &str, sha: &str) -> Candidate {
        Candidate { source_path: "D:\\Other\\nvngx_dlss.dll".into(), kind: Kind::DlssSuperResolution, version: v(ver), sha256: sha.into(), signature_valid: true, signer: "NVIDIA Corporation".into() }
    }
    fn known(ver: &str, sha: &str) -> KnownFile {
        KnownFile { kind: Kind::DlssSuperResolution, version: v(ver), sha256: sha.into(), source: "https://github.com/NVIDIA/DLSS".into(), added: "2026-12-22".into() }
    }

    #[test]
    fn file_names_map_to_kinds_ignoring_case() {
        assert_eq!(kind_of("NVNGX_DLSS.dll"), Some(Kind::DlssSuperResolution));
        assert_eq!(kind_of("libxess.dll"), Some(Kind::Xess));
        assert_eq!(kind_of("amd_fidelityfx_vk.dll"), Some(Kind::FsrVk));
        assert_ne!(kind_of("amd_fidelityfx_vk.dll"), kind_of("amd_fidelityfx_dx12.dll"), "a Vulkan file must never replace a DX12 one");
        assert_eq!(kind_of("nvngx_dlss.dll.bak"), None);
        assert_eq!(kind_of("game.exe"), None);
    }

    #[test]
    fn versions_compare_by_number_not_text() {
        assert!(v("310.2.1.0") > v("310.1.0.0"));
        assert!(v("310.10.0.0") > v("310.9.0.0"));
        assert_eq!(v("3.7"), v("3.7.0.0"));
        assert!(Version::parse("3.x").is_none());
        assert!(Version::parse("").is_none());
        assert!(Version::parse("1.2.3.4.5").is_none());
    }

    #[test]
    fn anticheat_markers_make_a_game_online() {
        assert!(is_online_game(&["Game.exe", "EasyAntiCheat", "data"]));
        assert!(is_online_game(&["BEService.exe"]));
        for n in ["EasyAntiCheat_EOS", "EasyAntiCheat_launcher.exe", "start_protected_game.exe", "BEService_x64.exe", "BEClient_x64.dll", "PnkBstrA.exe", "XIGNCODE", "GameGuard", "VGC.exe", "easyanticheat-notes.txt"] {
            assert!(is_online_game(&[n]), "{n}");
        }
        assert!(!is_online_game(&["Game.exe", "nvngx_dlss.dll", "readme.txt", "data"]));
        let none: [&str; 0] = [];
        assert!(!is_online_game(&none));
    }

    #[test]
    fn a_newer_trusted_file_is_planned() {
        let p = plan_swap(&installed("3.7.0.0"), false, false, &[cand("310.2.1.0", B)], &[known("310.2.1.0", B)]).unwrap();
        assert_eq!(p.to_version, v("310.2.1.0"));
        assert_eq!(p.from_sha256, A);
        assert_eq!(p.to_sha256, B);
    }

    #[test]
    fn the_newest_trusted_candidate_wins() {
        let c = [cand("310.1.0.0", B), cand("310.3.0.0", C)];
        let k = [known("310.1.0.0", B), known("310.3.0.0", C)];
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &c, &k).unwrap().to_sha256, C);
    }

    #[test]
    fn an_unknown_hash_is_never_used_even_with_a_good_signature() {
        let r = plan_swap(&installed("3.7.0.0"), false, false, &[cand("310.2.1.0", B)], &[known("310.2.1.0", C)]);
        assert_eq!(r, Err(Refusal::NoNewerTrustedFile));
    }

    #[test]
    fn an_empty_known_list_refuses_every_file() {
        // The list that ships before anyone has added a hash: nothing is ever swapped.
        let c = [cand("310.2.1.0", B), cand("310.3.0.0", C)];
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &c, &[]), Err(Refusal::NoNewerTrustedFile));
    }

    #[test]
    fn a_listed_hash_does_not_unlock_another_version_or_kind() {
        // The same file bytes listed for 310.1.0.0 must not be accepted as 310.2.1.0, or as another kind.
        let k = [known("310.1.0.0", B)];
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[cand("310.2.1.0", B)], &k), Err(Refusal::NoNewerTrustedFile));
        let mut other_kind = cand("310.1.0.0", B);
        other_kind.kind = Kind::Xess;
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[other_kind], &k), Err(Refusal::NoNewerTrustedFile));
        // The exact kind, version and hash is accepted, so the refusals above are about the list and not the setup.
        assert!(plan_swap(&installed("3.7.0.0"), false, false, &[cand("310.1.0.0", B)], &k).is_ok());
    }

    #[test]
    fn an_upper_case_hash_from_the_scan_still_matches_the_lower_case_list() {
        let mut c = cand("310.2.1.0", B);
        c.sha256 = c.sha256.to_ascii_uppercase();
        assert!(plan_swap(&installed("3.7.0.0"), false, false, &[c], &[known("310.2.1.0", B)]).is_ok());
    }

    #[test]
    fn a_bad_signature_or_a_stranger_signer_is_never_used() {
        let k = [known("310.2.1.0", B)];
        let mut bad = cand("310.2.1.0", B);
        bad.signature_valid = false;
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[bad], &k), Err(Refusal::NoNewerTrustedFile));
        let mut other = cand("310.2.1.0", B);
        other.signer = "Example Cheats Ltd".into();
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[other], &k), Err(Refusal::NoNewerTrustedFile));
    }

    #[test]
    fn same_or_older_files_and_other_kinds_are_not_offered() {
        let k = [known("3.7.0.0", B), known("2.0.0.0", C)];
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[cand("3.7.0.0", B)], &k), Err(Refusal::NoNewerTrustedFile));
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[cand("2.0.0.0", C)], &k), Err(Refusal::NoNewerTrustedFile));
        let mut xess = cand("310.2.1.0", B);
        xess.kind = Kind::Xess;
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, false, &[xess], &[known("310.2.1.0", B)]), Err(Refusal::NoNewerTrustedFile));
    }

    #[test]
    fn online_games_and_running_games_are_refused_first() {
        let (c, k) = ([cand("310.2.1.0", B)], [known("310.2.1.0", B)]);
        assert_eq!(plan_swap(&installed("3.7.0.0"), true, false, &c, &k), Err(Refusal::OnlineGame));
        assert_eq!(plan_swap(&installed("3.7.0.0"), false, true, &c, &k), Err(Refusal::GameRunning));
        assert_eq!(plan_swap(&installed("3.7.0.0"), true, true, &c, &k), Err(Refusal::OnlineGame));
    }

    #[test]
    fn windows_file_versions_are_read_loosely() {
        assert_eq!(Version::parse_loose("310.2.1.0"), Some(v("310.2.1.0")));
        assert_eq!(Version::parse_loose("3, 7, 10, 0"), Some(v("3.7.10.0")));
        assert_eq!(Version::parse_loose("  3.7.10.0 (release)"), Some(v("3.7.10.0")));
        assert_eq!(Version::parse_loose("v1"), None);
        assert_eq!(Version::parse_loose(""), None);
    }

    #[test]
    fn the_signer_is_the_common_name_of_the_subject() {
        assert_eq!(signer_cn("CN=NVIDIA Corporation, O=NVIDIA Corporation, L=Santa Clara, S=CA, C=US").as_deref(), Some("NVIDIA Corporation"));
        assert_eq!(signer_cn("CN=\"Advanced Micro Devices, Inc.\", O=\"Advanced Micro Devices, Inc.\", C=US").as_deref(), Some("Advanced Micro Devices, Inc."));
        assert_eq!(signer_cn("O=Nobody"), None);
        assert_eq!(signer_cn("O=ACN=NVIDIA Corporation, C=US"), None);
        assert_eq!(signer_cn("CN="), None);
    }

    #[test]
    fn a_name_that_only_contains_an_allowed_signer_does_not_pass() {
        let info = FileInfo { path: "x".into(), version: Some("1.0".into()), status: "Valid".into(), subject: Some("CN=NVIDIA Corporation Fake, O=x".into()) };
        assert!(!ALLOWED_SIGNERS.contains(&info.signer().as_str()));
        let spoof = FileInfo { path: "x".into(), version: None, status: "Valid".into(), subject: Some("O=NVIDIA Corporation, CN=Evil".into()) };
        assert_eq!(spoof.signer(), "Evil");
    }

    #[test]
    fn only_the_status_valid_counts_as_a_signature() {
        let mk = |s: &str| FileInfo { path: "x".into(), version: None, status: s.into(), subject: None };
        assert!(mk("Valid").signature_valid());
        for bad in ["NotSigned", "HashMismatch", "NotTrusted", "UnknownError", "valid", ""] {
            assert!(!mk(bad).signature_valid(), "{bad}");
        }
    }

    #[test]
    fn the_file_info_list_parses_whether_it_has_one_item_or_many() {
        let one = r#"{"path":"C:\\g\\a.dll","version":"3.7.0.0","status":"Valid","subject":"CN=NVIDIA Corporation, C=US"}"#;
        assert_eq!(parse_file_info(one).unwrap().len(), 1);
        assert_eq!(parse_file_info(&format!("[{one},{one}]")).unwrap().len(), 2);
        assert!(parse_file_info("").is_err());
        assert!(parse_file_info("null").unwrap().is_empty());
        assert!(parse_file_info(r#"[{"path":1}]"#).is_err());
    }

    #[test]
    fn a_game_id_never_becomes_a_path() {
        assert_eq!(safe_dir_name("Steam:Half-Life 2"), "Steam_Half-Life_2");
        assert_eq!(safe_dir_name("..\\..\\Windows"), "______Windows");
        assert_eq!(safe_dir_name(""), "game");
    }

    fn entry(kind: &str, ver: &str, sha: &str, source: &str, added: &str) -> String {
        format!(r#"{{"kind":"{kind}","version":"{ver}","sha256":"{sha}","source":"{source}","added":"{added}"}}"#)
    }
    const SRC: &str = "https://github.com/NVIDIA/DLSS/releases/tag/v310.2.1";

    #[test]
    fn a_malformed_known_list_is_an_error_not_a_shorter_list() {
        let good = format!("[{}]", entry("dlss-super-resolution", "310.2.1.0", &B.to_uppercase(), SRC, "2026-12-22"));
        let l = parse_known(&good).unwrap();
        assert_eq!((l[0].sha256.as_str(), l[0].added.as_str()), (B, "2026-12-22"));
        assert!(parse_known(&format!("[{}]", entry("dlss-super-resolution", "310.2.1.0", "abc", SRC, "2026-12-22"))).is_err());
        assert!(parse_known(&format!("[{}]", entry("nope", "1.0", B, SRC, "2026-12-22"))).is_err());
        assert!(parse_known("not json").is_err());
        assert!(parse_known("[]").unwrap().is_empty());
    }

    #[test]
    fn every_entry_needs_a_vendor_source_and_a_date() {
        let bad_src = ["http://github.com/NVIDIA/DLSS", "https://github.com/someone-else/DLSS", "https://github.com/NVIDIA/", "https://evil.example/github.com/NVIDIA/x", "", "https://github.com/NVIDIA/a b"];
        for s in bad_src {
            assert!(parse_known(&format!("[{}]", entry("dlss-super-resolution", "310.2.1.0", B, s, "2026-12-22"))).is_err(), "{s:?}");
        }
        for d in ["", "2026-13-01", "2026-12-32", "22-12-2026", "2026/12/22", "yesterday"] {
            assert!(parse_known(&format!("[{}]", entry("dlss-super-resolution", "310.2.1.0", B, SRC, d))).is_err(), "{d:?}");
        }
        // an entry with no source or date at all is not accepted either
        assert!(parse_known(&format!(r#"[{{"kind":"dlss-super-resolution","version":"310.2.1.0","sha256":"{B}"}}]"#)).is_err());
    }

    #[test]
    fn both_exact_amd_signer_spellings_pass_and_near_misses_do_not() {
        for ok in ["Advanced Micro Devices", "Advanced Micro Devices, Inc."] {
            assert!(ALLOWED_SIGNERS.contains(&ok), "{ok}");
        }
        for bad in ["Advanced Micro Devices Ltd", "Advanced Micro Devices, Inc", "advanced micro devices", "Advanced Micro Devices, Inc.x", "Advanced Micro", ""] {
            assert!(!ALLOWED_SIGNERS.contains(&bad), "{bad:?}");
        }
    }

    #[test]
    fn the_list_that_ships_in_the_app_follows_the_schema() {
        let shipped = include_str!("../../pcopti-win/assets/known-upscalers.json");
        parse_known(shipped).expect("crates/pcopti-win/assets/known-upscalers.json must follow the schema in docs or scripts/add-known-upscaler.py");
    }

    #[test]
    fn a_hash_or_a_version_cannot_be_listed_twice() {
        let two = |v2: &str, h2: &str| format!("[{},{}]", entry("dlss-super-resolution", "310.2.1.0", B, SRC, "2026-12-22"), entry("dlss-super-resolution", v2, h2, SRC, "2026-12-22"));
        assert!(parse_known(&two("310.3.0.0", B)).is_err(), "same hash twice");
        assert!(parse_known(&two("310.2.1", C)).is_err(), "same version, other hash");
        assert!(parse_known(&two("310.3.0.0", C)).is_ok());
    }

    #[test]
    fn a_swap_is_in_place_back_to_the_original_or_replaced() {
        let m = BackupManifest { game_id: "g1".into(), rel_path: "x.dll".into(), backup_file: "b".into(), original_sha256: A.into(), written_sha256: B.into() };
        assert_eq!(swap_state(&m, Some(B)), SwapState::InPlace);
        assert_eq!(swap_state(&m, Some(&B.to_uppercase())), SwapState::InPlace);
        assert_eq!(swap_state(&m, Some(A)), SwapState::BackToOriginal);
        assert_eq!(swap_state(&m, Some(C)), SwapState::ReplacedByGame);
        assert_eq!(swap_state(&m, None), SwapState::Unreadable);
        assert!(SwapState::BackToOriginal.is_reverted() && SwapState::ReplacedByGame.is_reverted());
        assert!(!SwapState::InPlace.is_reverted() && !SwapState::Unreadable.is_reverted());
    }

    #[test]
    fn undo_only_when_the_file_is_still_the_one_lathe_wrote() {
        let m = BackupManifest { game_id: "g1".into(), rel_path: "x.dll".into(), backup_file: "b".into(), original_sha256: A.into(), written_sha256: B.into() };
        assert_eq!(plan_undo(&m, B, false), Ok(()));
        assert_eq!(plan_undo(&m, &B.to_uppercase(), false), Ok(()));
        assert_eq!(plan_undo(&m, C, false), Err(UndoRefusal::ChangedSince));
        assert_eq!(plan_undo(&m, B, true), Err(UndoRefusal::GameRunning));
    }
}
