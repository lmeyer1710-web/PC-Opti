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
pub const ALLOWED_SIGNERS: [&str; 3] = ["NVIDIA Corporation", "Advanced Micro Devices, Inc.", "Intel Corporation"];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Kind {
    DlssSuperResolution,
    DlssFrameGeneration,
    DlssRayReconstruction,
    Fsr,
    Xess,
}

/// Which upscaler a file name is, ignoring case. `None` for any other file.
pub fn kind_of(file_name: &str) -> Option<Kind> {
    match file_name.to_ascii_lowercase().as_str() {
        "nvngx_dlss.dll" => Some(Kind::DlssSuperResolution),
        "nvngx_dlssg.dll" => Some(Kind::DlssFrameGeneration),
        "nvngx_dlssd.dll" => Some(Kind::DlssRayReconstruction),
        "amd_fidelityfx_dx12.dll" | "amd_fidelityfx_vk.dll" => Some(Kind::Fsr),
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

/// File and folder names (lower case, no path) whose presence in a game's folder means it has online anti-cheat.
const ONLINE_MARKERS: [&str; 7] = [
    "easyanticheat", "easyanticheat_eos_setup.exe", "beservice.exe", "battleye", "vgc.exe", "faceit", "ricochet",
];

/// Whether a game folder holds anti-cheat markers. `names` is every file and folder name found in the game's
/// folder (two levels deep is enough); matching is by whole name, ignoring case. Such a game is left alone.
pub fn is_online_game<S: AsRef<str>>(names: &[S]) -> bool {
    names.iter().any(|n| ONLINE_MARKERS.contains(&n.as_ref().to_ascii_lowercase().as_str()))
}

/// One entry of the known-file list that ships with the app.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct KnownFile {
    pub kind: Kind,
    pub version: Version,
    /// SHA-256, lower-case hex.
    pub sha256: String,
}

/// Reads the known-file list. Anything malformed is an error: a half-read list must not become an allow-list.
pub fn parse_known(json: &str) -> Result<Vec<KnownFile>, String> {
    let mut list: Vec<KnownFile> = serde_json::from_str(json).map_err(|e| e.to_string())?;
    for k in &mut list {
        k.sha256 = k.sha256.to_ascii_lowercase();
        if k.sha256.len() != 64 || !k.sha256.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(format!("bad hash for {:?} {}", k.kind, String::from(k.version.clone())));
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
        KnownFile { kind: Kind::DlssSuperResolution, version: v(ver), sha256: sha.into() }
    }

    #[test]
    fn file_names_map_to_kinds_ignoring_case() {
        assert_eq!(kind_of("NVNGX_DLSS.dll"), Some(Kind::DlssSuperResolution));
        assert_eq!(kind_of("libxess.dll"), Some(Kind::Xess));
        assert_eq!(kind_of("amd_fidelityfx_vk.dll"), Some(Kind::Fsr));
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
        assert!(!is_online_game(&["Game.exe", "nvngx_dlss.dll", "easyanticheat-notes.txt"]));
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
    fn a_malformed_known_list_is_an_error_not_a_shorter_list() {
        let good = format!(r#"[{{"kind":"dlss-super-resolution","version":"310.2.1.0","sha256":"{}"}}]"#, B.to_uppercase());
        let l = parse_known(&good).unwrap();
        assert_eq!(l[0].sha256, B);
        assert!(parse_known(r#"[{"kind":"dlss-super-resolution","version":"310.2.1.0","sha256":"abc"}]"#).is_err());
        assert!(parse_known(r#"[{"kind":"nope","version":"1.0","sha256":""}]"#).is_err());
        assert!(parse_known("not json").is_err());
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
