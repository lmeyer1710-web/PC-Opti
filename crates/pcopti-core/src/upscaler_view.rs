//! The "Game upgrades" list: what the screen gets for each game. Built from facts the Windows side has already
//! gathered (files, versions, signatures, hashes), so it is pure and tested everywhere.

use crate::upscalers::{is_online_game, kind_of, plan_swap, Candidate, FileInfo, Installed, KnownFile, Refusal, Version};
use serde::Serialize;
use std::collections::HashSet;

/// One upscaler file found in a game, with what Windows said about it.
#[derive(Clone, Debug)]
pub struct FoundFile {
    /// Path inside the game's folder, e.g. `bin\nvngx_dlss.dll`.
    pub rel_path: String,
    pub abs_path: String,
    pub sha256: String,
    /// `None` when the version or signature could not be read.
    pub info: Option<FileInfo>,
}

/// Everything gathered about one game.
#[derive(Clone, Debug)]
pub struct GameFiles {
    pub game_id: String,
    pub name: String,
    /// File name of the exe that starts the game, "" if unknown.
    pub exe: String,
    /// Every file and folder name seen in the game's folder (two levels deep), for the anti-cheat check.
    pub names: Vec<String>,
    pub files: Vec<FoundFile>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Offer {
    pub new_version: String,
    pub new_sha256: String,
    pub source: String,
    pub backup_dir: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpscalerFile {
    pub kind: &'static str,
    pub file: String,
    pub version: String,
    pub sha256: String,
    pub offer: Option<Offer>,
    pub refusal: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GameUpgrade {
    pub game_id: String,
    pub name: String,
    pub online: bool,
    pub running: bool,
    pub files: Vec<UpscalerFile>,
}

/// The screen's name for a file's kind. FSR is split by graphics API, which the planner does not care about.
fn ui_kind(file_name: &str) -> &'static str {
    match file_name.to_ascii_lowercase().as_str() {
        "nvngx_dlss.dll" => "dlss",
        "nvngx_dlssg.dll" => "dlss-fg",
        "nvngx_dlssd.dll" => "dlss-rr",
        "amd_fidelityfx_dx12.dll" => "fsr-dx12",
        "amd_fidelityfx_vk.dll" => "fsr-vk",
        _ => "xess",
    }
}

fn file_name(rel: &str) -> &str {
    rel.rsplit(['\\', '/']).next().unwrap_or(rel)
}

/// Builds the list. Candidates for a swap are the files of every other game on the PC; a file is never its own
/// candidate. `backup_root` is where backups for any game go; the game's id is added to it.
pub fn build_upgrades(games: &[GameFiles], known: &[KnownFile], running_exes: &HashSet<String>, backup_root: &str) -> Vec<GameUpgrade> {
    let candidates: Vec<(String, Candidate)> = games
        .iter()
        .flat_map(|g| {
            g.files.iter().filter_map(move |f| {
                let info = f.info.as_ref()?;
                let kind = kind_of(file_name(&f.rel_path))?;
                let version = Version::parse_loose(info.version.as_deref()?)?;
                Some((
                    g.game_id.clone(),
                    Candidate { source_path: f.abs_path.clone(), kind, version, sha256: f.sha256.clone(), signature_valid: info.signature_valid(), signer: info.signer() },
                ))
            })
        })
        .collect();
    games
        .iter()
        .map(|g| {
            let online = is_online_game(&g.names);
            let running = !g.exe.is_empty() && running_exes.contains(&g.exe.to_ascii_lowercase());
            // If it is not known which program starts the game, "not running" cannot be shown.
            let exe_unknown = g.exe.is_empty();
            let others: Vec<Candidate> = candidates.iter().filter(|(id, c)| id != &g.game_id && !g.files.iter().any(|f| f.abs_path == c.source_path)).map(|(_, c)| c.clone()).collect();
            let files = g
                .files
                .iter()
                .map(|f| {
                    let name = file_name(&f.rel_path).to_string();
                    let ver = f.info.as_ref().and_then(|i| i.version.as_deref()).and_then(Version::parse_loose);
                    let (offer, refusal) = match (kind_of(&name), ver.clone()) {
                        (Some(kind), Some(version)) if !exe_unknown => {
                            let inst = Installed { game_id: g.game_id.clone(), rel_path: f.rel_path.clone(), kind, version, sha256: f.sha256.clone() };
                            match plan_swap(&inst, online, running, &others, known) {
                                Ok(p) => (
                                    Some(Offer {
                                        new_version: String::from(p.to_version),
                                        new_sha256: p.to_sha256,
                                        source: "A newer copy from another game on this PC".into(),
                                        backup_dir: format!("{}\\{}", backup_root.trim_end_matches('\\'), g.game_id),
                                    }),
                                    None,
                                ),
                                Err(Refusal::NoNewerTrustedFile) => (None, None),
                                Err(r) => (None, Some(r.text().to_string())),
                            }
                        }
                        (Some(_), Some(_)) => (None, Some("Lathe could not tell which program starts this game, so it cannot check that the game is closed.".to_string())),
                        _ => (None, Some("Lathe could not read this file's version.".to_string())),
                    };
                    UpscalerFile { kind: ui_kind(&name), file: name, version: ver.map(String::from).unwrap_or_default(), sha256: f.sha256.clone(), offer, refusal }
                })
                .collect();
            GameUpgrade { game_id: g.game_id.clone(), name: g.name.clone(), online, running, files }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::upscalers::Kind;

    const OLD: &str = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const NEW: &str = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    fn info(ver: &str, status: &str, cn: &str) -> Option<FileInfo> {
        Some(FileInfo { path: "x".into(), version: Some(ver.into()), status: status.into(), subject: Some(format!("CN={cn}, C=US")) })
    }
    fn game(id: &str, exe: &str, names: &[&str], ver: &str, sha: &str, status: &str) -> GameFiles {
        GameFiles {
            game_id: id.into(),
            name: format!("Game {id}"),
            exe: exe.into(),
            names: names.iter().map(|s| s.to_string()).collect(),
            files: vec![FoundFile { rel_path: "bin\\nvngx_dlss.dll".into(), abs_path: format!("D:\\{id}\\bin\\nvngx_dlss.dll"), sha256: sha.into(), info: info(ver, status, "NVIDIA Corporation") }],
        }
    }
    fn known() -> Vec<KnownFile> {
        vec![KnownFile { kind: Kind::DlssSuperResolution, version: Version::parse("310.2.1.0").unwrap(), sha256: NEW.into() }]
    }
    fn none() -> HashSet<String> {
        HashSet::new()
    }

    #[test]
    fn an_old_file_gets_an_offer_from_another_games_newer_trusted_copy() {
        let g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let v = build_upgrades(&g, &known(), &none(), "C:\\Lathe\\dll-backups");
        let o = v[0].files[0].offer.as_ref().unwrap();
        assert_eq!((o.new_version.as_str(), o.new_sha256.as_str()), ("310.2.1.0", NEW));
        assert_eq!(o.backup_dir, "C:\\Lathe\\dll-backups\\old");
        assert_eq!(v[0].files[0].kind, "dlss");
        assert_eq!(v[0].files[0].version, "3.7.0.0");
        assert!(v[1].files[0].offer.is_none() && v[1].files[0].refusal.is_none(), "the newest copy has nothing to upgrade to");
    }

    #[test]
    fn nothing_is_offered_when_the_newer_copy_is_unsigned_or_unknown() {
        let g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "NotSigned")];
        assert!(build_upgrades(&g, &known(), &none(), "C:\\b")[0].files[0].offer.is_none());
        let g2 = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        assert!(build_upgrades(&g2, &[], &none(), "C:\\b")[0].files[0].offer.is_none(), "an empty known list offers nothing");
    }

    #[test]
    fn online_and_running_games_get_a_reason_and_no_offer() {
        let g = [game("old", "old.exe", &["EasyAntiCheat"], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let v = build_upgrades(&g, &known(), &none(), "C:\\b");
        assert!(v[0].online && v[0].files[0].offer.is_none());
        assert!(v[0].files[0].refusal.as_deref().unwrap().contains("anti-cheat"));
        let g = [game("old", "Old.EXE", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let run: HashSet<String> = ["old.exe".to_string()].into();
        let v = build_upgrades(&g, &known(), &run, "C:\\b");
        assert!(v[0].running && v[0].files[0].offer.is_none());
        assert!(v[0].files[0].refusal.as_deref().unwrap().contains("Close the game"));
    }

    #[test]
    fn an_unreadable_version_or_unknown_exe_is_explained_not_offered() {
        let mut g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        g[0].files[0].info = None;
        let f = &build_upgrades(&g, &known(), &none(), "C:\\b")[0].files[0];
        assert!(f.offer.is_none() && f.refusal.as_deref().unwrap().contains("version"));
        assert_eq!(f.version, "");
        let mut g = [game("old", "", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        g[0].exe = String::new();
        let f = &build_upgrades(&g, &known(), &none(), "C:\\b")[0].files[0];
        assert!(f.offer.is_none() && f.refusal.as_deref().unwrap().contains("which program"));
    }

    #[test]
    fn a_game_is_never_offered_its_own_other_files() {
        let mut g = game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid");
        g.files.push(FoundFile { rel_path: "alt\\nvngx_dlss.dll".into(), abs_path: "D:\\old\\alt\\nvngx_dlss.dll".into(), sha256: NEW.into(), info: info("310.2.1.0", "Valid", "NVIDIA Corporation") });
        let v = build_upgrades(&[g], &known(), &none(), "C:\\b");
        assert!(v[0].files[0].offer.is_none());
    }

    #[test]
    fn the_screen_json_is_camel_case_with_the_agreed_names() {
        let g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let j = serde_json::to_value(build_upgrades(&g, &known(), &none(), "C:\\b")).unwrap();
        for k in ["gameId", "name", "online", "running", "files"] {
            assert!(j[0].get(k).is_some(), "{k}");
        }
        for k in ["kind", "file", "version", "sha256", "offer", "refusal"] {
            assert!(j[0]["files"][0].get(k).is_some(), "{k}");
        }
        for k in ["newVersion", "newSha256", "source", "backupDir"] {
            assert!(j[0]["files"][0]["offer"].get(k).is_some(), "{k}");
        }
    }
}
