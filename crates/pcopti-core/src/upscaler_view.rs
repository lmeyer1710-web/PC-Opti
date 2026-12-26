//! The "Game upgrades" list: what the screen gets for each game. Built from facts the Windows side has already
//! gathered (files, versions, signatures, hashes), so it is pure and tested everywhere.

use crate::upscalers::{is_online_game, kind_of, plan_swap, safe_dir_name, Candidate, FileInfo, Installed, KnownFile, Refusal, SwapPlan, Version};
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

/// Every readable upscaler file of every game as a swap candidate, with the id of the game it sits in.
fn all_candidates(games: &[GameFiles]) -> Vec<(String, Candidate)> {
    games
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
        .collect()
}

/// Why a file has no plan: `Ok(None)` is "nothing newer", not a problem; `Err` is a reason in plain words.
fn plan_one(g: &GameFiles, f: &FoundFile, candidates: &[(String, Candidate)], known: &[KnownFile], running_exes: &HashSet<String>) -> Result<Option<SwapPlan>, String> {
    let online = is_online_game(&g.names);
    let running = !g.exe.is_empty() && running_exes.contains(&g.exe.to_ascii_lowercase());
    let name = file_name(&f.rel_path);
    let ver = f.info.as_ref().and_then(|i| i.version.as_deref()).and_then(Version::parse_loose);
    let (Some(kind), Some(version)) = (kind_of(name), ver) else { return Err("Lathe could not read this file's version.".into()) };
    // If it is not known which program starts the game, "not running" cannot be shown.
    if g.exe.is_empty() {
        return Err("Lathe could not tell which program starts this game, so it cannot check that the game is closed.".into());
    }
    // A mod manager may present a virtual folder to the game or track its files: not while it runs.
    if !online {
        if let Some(w) = crate::conflicts::warning(crate::conflicts::Action::GameFiles, running_exes) {
            return Err(w);
        }
    }
    let others: Vec<Candidate> = candidates.iter().filter(|(id, c)| id != &g.game_id && !g.files.iter().any(|x| x.abs_path == c.source_path)).map(|(_, c)| c.clone()).collect();
    let inst = Installed { game_id: g.game_id.clone(), rel_path: f.rel_path.clone(), kind, version, sha256: f.sha256.clone() };
    match plan_swap(&inst, online, running, &others, known) {
        Ok(p) => Ok(Some(p)),
        Err(Refusal::NoNewerTrustedFile) => Ok(None),
        Err(r) => Err(r.text().to_string()),
    }
}

/// Builds the list. Candidates for a swap are the files of every other game on the PC; a file is never its own
/// candidate. `backup_root` is where backups for any game go; the game's id is added to it.
pub fn build_upgrades(games: &[GameFiles], known: &[KnownFile], running_exes: &HashSet<String>, backup_root: &str) -> Vec<GameUpgrade> {
    let candidates = all_candidates(games);
    games
        .iter()
        .map(|g| {
            let online = is_online_game(&g.names);
            let running = !g.exe.is_empty() && running_exes.contains(&g.exe.to_ascii_lowercase());
            let files = g
                .files
                .iter()
                .map(|f| {
                    let name = file_name(&f.rel_path).to_string();
                    let ver = f.info.as_ref().and_then(|i| i.version.as_deref()).and_then(Version::parse_loose);
                    let (offer, refusal) = match plan_one(g, f, &candidates, known, running_exes) {
                        Ok(Some(p)) => (
                            Some(Offer {
                                new_version: String::from(p.to_version),
                                new_sha256: p.to_sha256,
                                source: "A newer copy from another game on this PC".into(),
                                backup_dir: format!("{}\\{}", backup_root.trim_end_matches('\\'), safe_dir_name(&g.game_id)),
                            }),
                            None,
                        ),
                        Ok(None) => (None, None),
                        Err(why) => (None, Some(why)),
                    };
                    UpscalerFile { kind: ui_kind(&name), file: name, version: ver.map(String::from).unwrap_or_default(), sha256: f.sha256.clone(), offer, refusal }
                })
                .collect();
            GameUpgrade { game_id: g.game_id.clone(), name: g.name.clone(), online, running, files }
        })
        .collect()
}

/// The plan for one file of one game, found again from fresh facts at the moment the user clicks. If the game
/// holds two files with that name, it is ambiguous and refused.
pub fn plan_for(games: &[GameFiles], known: &[KnownFile], running_exes: &HashSet<String>, game_id: &str, file: &str) -> Result<SwapPlan, String> {
    let g = games.iter().find(|g| g.game_id == game_id).ok_or("That game is not in the scan. Scan again.")?;
    let mut matches = g.files.iter().filter(|f| file_name(&f.rel_path).eq_ignore_ascii_case(file));
    let f = matches.next().ok_or("That file is no longer in the game. Scan again.")?;
    if matches.next().is_some() {
        return Err("This game has two files with that name, so Lathe leaves them alone.".into());
    }
    plan_one(g, f, &all_candidates(games), known, running_exes)?.ok_or_else(|| "There is no newer file on this PC that Lathe can verify.".to_string())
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
        vec![KnownFile { kind: Kind::DlssSuperResolution, version: Version::parse("310.2.1.0").unwrap(), sha256: NEW.into(), source: "https://github.com/NVIDIA/DLSS".into(), added: "2026-12-22".into() }]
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
    fn a_running_mod_manager_blocks_a_swap_with_a_plain_reason() {
        let g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let run: HashSet<String> = ["vortex.exe".to_string()].into();
        let f = &build_upgrades(&g, &known(), &run, "C:\\b")[0].files[0];
        assert!(f.offer.is_none());
        assert!(f.refusal.as_deref().unwrap().starts_with("Vortex is running"));
        assert!(plan_for(&g, &known(), &run, "old", "nvngx_dlss.dll").is_err());
    }

    #[test]
    fn plan_for_gives_the_same_plan_the_list_offered_and_refuses_the_rest() {
        let g = [game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid"), game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")];
        let p = plan_for(&g, &known(), &none(), "old", "NVNGX_DLSS.dll").unwrap();
        assert_eq!((p.to_sha256.as_str(), p.from_sha256.as_str(), p.source_path.as_str()), (NEW, OLD, "D:\\new\\bin\\nvngx_dlss.dll"));
        assert!(plan_for(&g, &known(), &none(), "new", "nvngx_dlss.dll").is_err(), "nothing newer");
        assert!(plan_for(&g, &known(), &none(), "nope", "nvngx_dlss.dll").is_err());
        assert!(plan_for(&g, &known(), &none(), "old", "other.dll").is_err());
        let run: HashSet<String> = ["old.exe".to_string()].into();
        assert!(plan_for(&g, &known(), &run, "old", "nvngx_dlss.dll").unwrap_err().contains("Close the game"));
        let mut twice = game("old", "old.exe", &[], "3.7.0.0", OLD, "Valid");
        twice.files.push(FoundFile { rel_path: "alt\\nvngx_dlss.dll".into(), abs_path: "D:\\old\\alt\\x.dll".into(), sha256: OLD.into(), info: info("3.7.0.0", "Valid", "NVIDIA Corporation") });
        assert!(plan_for(&[twice, game("new", "new.exe", &[], "310.2.1.0", NEW, "Valid")], &known(), &none(), "old", "nvngx_dlss.dll").unwrap_err().contains("two files"));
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
