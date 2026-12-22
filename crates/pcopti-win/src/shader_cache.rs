//! Measures the driver shader caches. Read-only: nothing is opened for writing and nothing is deleted.

use pcopti_core::shader_cache::{report, CacheLocation, ShaderCacheReport, PLACES};
use std::path::Path;

/// At most this many entries are visited per folder, so a huge or odd folder cannot hang the screen.
const MAX_ENTRIES: usize = 200_000;

fn is_link(m: &std::fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        m.file_attributes() & 0x400 != 0
    }
    #[cfg(not(windows))]
    {
        m.file_type().is_symlink()
    }
}

/// Total size of the files below `dir` (links are not followed). The flag is true when the walk stopped early.
pub fn dir_size(dir: &Path) -> (u64, bool) {
    let mut total = 0u64;
    let mut seen = 0usize;
    let mut stack = vec![dir.to_path_buf()];
    while let Some(d) = stack.pop() {
        let Ok(rd) = std::fs::read_dir(&d) else { continue };
        for e in rd.flatten() {
            seen += 1;
            if seen > MAX_ENTRIES {
                return (total, true);
            }
            let Ok(m) = std::fs::symlink_metadata(e.path()) else { continue };
            if is_link(&m) {
                continue;
            }
            if m.is_dir() {
                stack.push(e.path());
            } else {
                total += m.len();
            }
        }
    }
    (total, false)
}

/// Sizes of the usual shader caches under `local_app_data`, and the Windows part of shader-delivery readiness.
pub fn measure(local_app_data: &Path, windows_build: Option<&str>) -> ShaderCacheReport {
    let locations = PLACES
        .iter()
        .map(|p| {
            let path = p.rel.split('\\').fold(local_app_data.to_path_buf(), |a, c| a.join(c));
            let exists = path.is_dir();
            let (bytes, partial) = if exists { dir_size(&path) } else { (0, false) };
            CacheLocation { name: p.name, path: path.to_string_lossy().into_owned(), exists, bytes, partial }
        })
        .collect();
    report(locations, windows_build)
}

/// The report for this PC.
pub fn scan() -> ShaderCacheReport {
    let base = std::env::var_os("LOCALAPPDATA").map(std::path::PathBuf::from).unwrap_or_default();
    let cv = r"SOFTWARE\Microsoft\Windows NT\CurrentVersion";
    let build = crate::winreg_impl::read_string(cv, "CurrentBuildNumber");
    let build = if build.is_empty() { None } else { Some(build) };
    measure(&base, build.as_deref())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-shader-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn sizes_add_up_across_nested_folders_and_missing_places_are_zero() {
        let d = temp("sizes");
        std::fs::create_dir_all(d.join("NVIDIA/DXCache/sub")).unwrap();
        std::fs::write(d.join("NVIDIA/DXCache/a.bin"), vec![0u8; 1000]).unwrap();
        std::fs::write(d.join("NVIDIA/DXCache/sub/b.bin"), vec![0u8; 500]).unwrap();
        let r = measure(&d, Some("26100.1"));
        let nv = &r.locations[0];
        assert!(nv.exists && nv.bytes == 1500 && !nv.partial);
        assert!(!r.locations[2].exists && r.locations[2].bytes == 0);
        assert_eq!(r.total_bytes, 1500);
        assert_eq!(r.asd.windows_ok, Some(true));
        std::fs::remove_dir_all(&d).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_link_is_not_followed_out_of_the_cache() {
        let d = temp("link");
        let outside = temp("link-outside");
        std::fs::write(outside.join("big.bin"), vec![0u8; 5000]).unwrap();
        std::fs::create_dir_all(d.join("D3DSCache")).unwrap();
        std::os::unix::fs::symlink(&outside, d.join("D3DSCache/out")).unwrap();
        assert_eq!(dir_size(&d.join("D3DSCache")), (0, false));
        std::fs::remove_dir_all(&d).unwrap();
        std::fs::remove_dir_all(&outside).unwrap();
    }

    #[test]
    fn nothing_is_deleted() {
        let d = temp("keep");
        std::fs::create_dir_all(d.join("AMD/DxCache")).unwrap();
        std::fs::write(d.join("AMD/DxCache/x.bin"), b"x").unwrap();
        let _ = measure(&d, None);
        assert!(d.join("AMD/DxCache/x.bin").exists());
        std::fs::remove_dir_all(&d).unwrap();
    }
}
