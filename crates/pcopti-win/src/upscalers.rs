//! Upgrade swapper, Windows side of the read-only part: finds the upscaler files inside each game's folder,
//! reads their versions and signatures with PowerShell, hashes them, and hands everything to the planner in
//! `pcopti_core::upscaler_view`. Nothing is changed here.

use pcopti_core::games::FoundGame;
use pcopti_core::upscaler_view::{build_upgrades, FoundFile, GameFiles, GameUpgrade};
use pcopti_core::upscalers::{kind_of, parse_file_info, parse_known, FileInfo};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};

/// The list of files Lathe will accept as replacements. Empty until the release step fills it.
const KNOWN: &str = include_str!("../assets/known-upscalers.json");

/// How many folder levels below the game's folder are searched.
const DEPTH: usize = 2;
/// At most this many paths per PowerShell call, so the command line stays short.
const BATCH: usize = 25;

/// Files and folders found below a game's folder, not following links or junctions.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Walked {
    /// Every file and folder name seen.
    pub names: Vec<String>,
    /// Upscaler files: (path inside the game folder, full path).
    pub files: Vec<(String, PathBuf)>,
}

/// A link, junction or other reparse point must not be followed: it could lead out of the game's folder.
fn is_link(meta: &std::fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        meta.file_attributes() & 0x400 != 0
    }
    #[cfg(not(windows))]
    {
        meta.file_type().is_symlink()
    }
}

pub fn walk(root: &Path) -> Walked {
    let mut out = Walked::default();
    walk_into(root, root, 0, &mut out);
    out
}

fn walk_into(root: &Path, dir: &Path, depth: usize, out: &mut Walked) {
    let Ok(entries) = std::fs::read_dir(dir) else { return };
    for e in entries.flatten() {
        let Ok(meta) = std::fs::symlink_metadata(e.path()) else { continue };
        if is_link(&meta) {
            continue;
        }
        let name = e.file_name().to_string_lossy().into_owned();
        out.names.push(name.clone());
        if meta.is_dir() {
            if depth + 1 < DEPTH {
                walk_into(root, &e.path(), depth + 1, out);
            }
        } else if meta.is_file() && kind_of(&name).is_some() {
            let rel = e.path().strip_prefix(root).map(|p| p.to_string_lossy().into_owned()).unwrap_or(name);
            out.files.push((rel, e.path()));
        }
    }
}

fn sha256_of(path: &Path) -> Result<String, String> {
    use std::io::Read;
    let mut f = std::fs::File::open(path).map_err(|e| e.to_string())?;
    let mut h = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        h.update(&buf[..n]);
    }
    Ok(h.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Version text and signature of each file, from Windows itself.
fn file_infos(paths: &[String]) -> Result<Vec<FileInfo>, String> {
    let mut all = Vec::new();
    for chunk in paths.chunks(BATCH) {
        let list = chunk.iter().map(|p| crate::powershell::quote(p)).collect::<Vec<_>>().join(",");
        let script = format!(
            "@({list}) | ForEach-Object {{ $s = Get-AuthenticodeSignature -LiteralPath $_; \
             [pscustomobject]@{{ path = $_; version = (Get-Item -LiteralPath $_).VersionInfo.FileVersion; status = [string]$s.Status; \
             subject = $(if ($s.SignerCertificate) {{ $s.SignerCertificate.Subject }}) }} }} | ConvertTo-Json -Compress"
        );
        all.extend(parse_file_info(&crate::powershell::run(&script)?)?);
    }
    Ok(all)
}

/// Where backups of replaced files go.
pub fn backup_root() -> String {
    let base = std::env::var("LOCALAPPDATA").unwrap_or_else(|_| "C:\\ProgramData".into());
    format!("{}\\Lathe\\dll-backups", base.trim_end_matches('\\'))
}

/// Reads every game's files, versions, signatures and hashes. Games with no upscaler file are left out.
pub fn gather(games: &[FoundGame]) -> Result<Vec<GameFiles>, String> {
    let walked: Vec<(&FoundGame, Walked)> = games.iter().map(|g| (g, walk(Path::new(&g.install_dir)))).collect();
    let paths: Vec<String> = walked.iter().flat_map(|(_, w)| w.files.iter().map(|(_, p)| p.to_string_lossy().into_owned())).collect();
    let infos = if paths.is_empty() { vec![] } else { file_infos(&paths)? };
    let games: Vec<GameFiles> = walked
        .into_iter()
        .map(|(g, w)| GameFiles {
            game_id: g.id.clone(),
            name: g.name.clone(),
            exe: g.exe.clone(),
            names: w.names,
            files: w
                .files
                .into_iter()
                .filter_map(|(rel, abs)| {
                    let abs_s = abs.to_string_lossy().into_owned();
                    // A file that cannot be hashed is skipped: nothing is shown about a file Lathe cannot vouch for.
                    let sha256 = sha256_of(&abs).ok()?;
                    let info = infos.iter().find(|i| i.path.eq_ignore_ascii_case(&abs_s)).cloned();
                    Some(FoundFile { rel_path: rel, abs_path: abs_s, sha256, info })
                })
                .collect(),
        })
        // Games with no upscaler file have nothing to show.
        .filter(|g| !g.files.is_empty())
        .collect();
    Ok(games)
}

pub fn known_files() -> Result<Vec<pcopti_core::upscalers::KnownFile>, String> {
    parse_known(KNOWN)
}

/// Reads every game's upscaler files and plans the offers. `running_exes` are lower-case names of running programs.
pub fn scan(games: &[FoundGame], running_exes: &std::collections::HashSet<String>) -> Result<Vec<GameUpgrade>, String> {
    Ok(build_upgrades(&gather(games)?, &known_files()?, running_exes, &backup_root()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-test-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn the_walk_finds_upscaler_files_two_levels_down_and_lists_names() {
        let d = temp("walk");
        std::fs::create_dir_all(d.join("bin/deep/deeper")).unwrap();
        std::fs::create_dir_all(d.join("EasyAntiCheat")).unwrap();
        std::fs::write(d.join("game.exe"), b"x").unwrap();
        std::fs::write(d.join("bin/NVNGX_DLSS.dll"), b"x").unwrap();
        std::fs::write(d.join("bin/deep/libxess.dll"), b"x").unwrap();
        std::fs::write(d.join("bin/deep/deeper/nvngx_dlssg.dll"), b"x").unwrap();
        let w = walk(&d);
        let mut rel: Vec<String> = w.files.iter().map(|(r, _)| r.replace('\\', "/")).collect();
        rel.sort();
        assert_eq!(rel, ["bin/NVNGX_DLSS.dll"], "only two levels are searched");
        assert!(w.names.iter().any(|n| n == "EasyAntiCheat"));
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn links_are_not_followed() {
        let d = temp("link");
        let outside = temp("outside");
        std::fs::write(outside.join("nvngx_dlss.dll"), b"x").unwrap();
        std::os::unix::fs::symlink(&outside, d.join("out")).unwrap();
        assert!(walk(&d).files.is_empty());
        std::fs::remove_dir_all(&d).unwrap();
        std::fs::remove_dir_all(&outside).unwrap();
    }

    #[test]
    fn the_hash_is_sha256_in_lower_hex() {
        let d = temp("hash");
        std::fs::write(d.join("a"), b"abc").unwrap();
        assert_eq!(sha256_of(&d.join("a")).unwrap(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn the_shipped_known_list_parses() {
        assert!(parse_known(KNOWN).is_ok());
    }

    #[test]
    fn off_windows_the_scan_with_no_files_is_empty_not_an_error() {
        let g = FoundGame { id: "g".into(), name: "G".into(), store: "Steam".into(), exe: "g.exe".into(), install_dir: "/definitely/not/here".into(), last_played: 0, launch_uri: String::new() };
        assert_eq!(scan(&[g], &Default::default()).unwrap(), vec![]);
    }
}
