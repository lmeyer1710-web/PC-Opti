//! Fetching and keeping the downloadable known-issue list. It happens only when the person asks, goes to one
//! fixed address, sends nothing about the person or the PC, and keeps a list only if its signature checks out
//! (see `pcopti_core::scan::known_download`). A refused or failed download changes nothing on disk.

use pcopti_core::scan::known_download::{self, MAX_LIST_BYTES};
use std::io::Write;
use std::path::{Path, PathBuf};

/// Where the signed list and its detached signature are published (the project's `data` folder on `main`).
pub const LIST_URL: &str = "https://raw.githubusercontent.com/lmeyer1710-web/PC-Opti/main/data/known-issues.json";
pub const SIG_URL: &str = "https://raw.githubusercontent.com/lmeyer1710-web/PC-Opti/main/data/known-issues.json.sig";

fn files(dir: &Path) -> (PathBuf, PathBuf) {
    (dir.join("known-issues.json"), dir.join("known-issues.json.sig"))
}

/// The list and signature saved earlier, if both exist.
pub fn load_cached(dir: &Path) -> Option<(Vec<u8>, Vec<u8>)> {
    let (l, s) = files(dir);
    Some((std::fs::read(l).ok()?, std::fs::read(s).ok()?))
}

fn get(url: &str, limit: u64) -> Result<Vec<u8>, String> {
    let mut resp = crate::updater::agent().get(url).call().map_err(|e| format!("Could not download the known-issue list: {e}"))?;
    resp.body_mut().with_config().limit(limit).read_to_vec().map_err(|e| format!("Could not read the known-issue list: {e}"))
}

/// Saves a verified pair. The list goes first under a temporary name, then both are renamed into place.
fn save(dir: &Path, list: &[u8], sig: &[u8]) -> Result<(), String> {
    std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let (l, s) = files(dir);
    for (path, bytes) in [(&l, list), (&s, sig)] {
        let tmp = path.with_extension("part");
        std::fs::File::create(&tmp).and_then(|mut f| f.write_all(bytes)).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, path).map_err(|e| e.to_string())?;
    }
    Ok(())
}

/// What a refresh did, in words for the screen.
#[derive(Debug, PartialEq, Eq)]
pub enum Refreshed {
    Updated,
    /// Downloaded and checked, but the list that ships is as new or newer.
    NotNewer,
}

/// Downloads the list and its signature. Only a pair that verifies and is not older than the shipped list is kept.
pub fn refresh(dir: &Path) -> Result<Refreshed, String> {
    let list = get(LIST_URL, MAX_LIST_BYTES as u64)?;
    let sig = get(SIG_URL, 1024)?;
    let chosen = known_download::choose(Some((&list, &sig)))?;
    match (chosen.from, chosen.note) {
        (known_download::From::Downloaded, _) => {
            save(dir, &list, &sig)?;
            Ok(Refreshed::Updated)
        }
        (_, Some(why)) if why.contains("older") => Ok(Refreshed::NotNewer),
        (_, Some(why)) => Err(why.to_string()),
        (_, None) => Ok(Refreshed::NotNewer),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_addresses_are_the_project_own_raw_files_over_https() {
        for u in [LIST_URL, SIG_URL] {
            assert!(u.starts_with("https://raw.githubusercontent.com/lmeyer1710-web/PC-Opti/"), "{u}");
            assert!(!u.contains('?'), "no query string, so nothing about the person can ride along");
        }
    }

    #[test]
    fn a_saved_pair_is_read_back_and_a_missing_half_means_nothing_cached() {
        let dir = std::env::temp_dir().join(format!("lathe-known-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        assert!(load_cached(&dir).is_none());
        save(&dir, b"list", b"sig").unwrap();
        assert_eq!(load_cached(&dir), Some((b"list".to_vec(), b"sig".to_vec())));
        std::fs::remove_file(dir.join("known-issues.json.sig")).unwrap();
        assert!(load_cached(&dir).is_none());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
