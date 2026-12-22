//! Where graphics drivers keep compiled shaders, and whether this Windows can download them ahead of time.
//! Read-only: Lathe lists and sizes these folders and never deletes anything in them. Pure parts live here;
//! the Windows side measures the folders.

use serde::Serialize;

/// One place shaders are cached, under the person's local app data folder.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Place {
    pub name: &'static str,
    /// Path below %LOCALAPPDATA%, with backslashes.
    pub rel: &'static str,
}

/// The usual driver caches. A card normally uses one of the first three; Windows' own cache is shared.
pub const PLACES: [Place; 5] = [
    Place { name: "NVIDIA shader cache", rel: "NVIDIA\\DXCache" },
    Place { name: "NVIDIA OpenGL and Vulkan cache", rel: "NVIDIA\\GLCache" },
    Place { name: "AMD shader cache", rel: "AMD\\DxCache" },
    Place { name: "Windows Direct3D shader cache", rel: "D3DSCache" },
    Place { name: "Intel shader cache", rel: "Intel\\ShaderCache" },
];

/// The first Windows 11 version with Advanced Shader Delivery (24H2 is build 26100).
const ASD_MIN_BUILD: u32 = 26100;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AsdReadiness {
    /// `None` when the Windows build could not be read.
    pub windows_ok: Option<bool>,
    pub note: String,
}

/// Whether Windows can use Advanced Shader Delivery (shaders downloaded ahead of time for some games, which
/// reduces the first-run stutter). It needs Windows 11 24H2 or newer, a recent graphics driver and a game that
/// supports it; this checks only the Windows part and says so.
pub fn asd_readiness(windows_build: Option<&str>) -> AsdReadiness {
    let build = windows_build.and_then(|b| b.split('.').next()).and_then(|b| b.trim().parse::<u32>().ok());
    match build {
        None => AsdReadiness { windows_ok: None, note: "Lathe could not read the Windows version.".into() },
        Some(b) if b >= ASD_MIN_BUILD => AsdReadiness {
            windows_ok: Some(true),
            note: "This Windows (24H2 or newer) can download shaders ahead of time for games that support it. That also needs a recent graphics driver and the game's own support, which Lathe does not check.".into(),
        },
        Some(_) => AsdReadiness {
            windows_ok: Some(false),
            note: "Downloading shaders ahead of time needs Windows 11 24H2 or newer. This Windows is older, so it is not available here.".into(),
        },
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CacheLocation {
    pub name: &'static str,
    pub path: String,
    pub exists: bool,
    pub bytes: u64,
    /// The folder was bigger than Lathe is willing to walk, so `bytes` is a lower bound.
    pub partial: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ShaderCacheReport {
    pub locations: Vec<CacheLocation>,
    pub total_bytes: u64,
    pub asd: AsdReadiness,
    pub note: &'static str,
}

pub const NOTE: &str = "Shader caches are rebuilt by the game and driver. Deleting them is safe but the next launch of each game stutters once while shaders compile, so Lathe only shows sizes and never deletes them.";

pub fn report(locations: Vec<CacheLocation>, windows_build: Option<&str>) -> ShaderCacheReport {
    let total_bytes = locations.iter().map(|l| l.bytes).sum();
    ShaderCacheReport { locations, total_bytes, asd: asd_readiness(windows_build), note: NOTE }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn advanced_shader_delivery_needs_24h2() {
        assert_eq!(asd_readiness(Some("26100.7309")).windows_ok, Some(true));
        assert_eq!(asd_readiness(Some("26200.7309")).windows_ok, Some(true));
        assert_eq!(asd_readiness(Some("22631.4460")).windows_ok, Some(false));
        assert_eq!(asd_readiness(Some("19045")).windows_ok, Some(false));
        assert_eq!(asd_readiness(None).windows_ok, None);
        assert_eq!(asd_readiness(Some("garbage")).windows_ok, None);
        assert!(asd_readiness(Some("26100.1")).note.contains("recent graphics driver"), "the note says what is not checked");
    }

    #[test]
    fn the_report_adds_up_and_never_promises_a_gain() {
        let loc = |bytes| CacheLocation { name: "x", path: "p".into(), exists: true, bytes, partial: false };
        let r = report(vec![loc(100), loc(250)], Some("26100.1"));
        assert_eq!(r.total_bytes, 350);
        assert!(r.note.contains("never deletes"));
        assert!(!r.note.to_lowercase().contains("fps") && !r.note.contains("faster"));
        let j = serde_json::to_value(&r).unwrap();
        for k in ["locations", "totalBytes", "asd", "note"] {
            assert!(j.get(k).is_some(), "{k}");
        }
        assert_eq!(j["asd"]["windowsOk"], true);
    }

    #[test]
    fn places_are_relative_paths_that_cannot_escape() {
        for p in PLACES {
            assert!(!p.rel.contains("..") && !p.rel.starts_with('\\') && !p.rel.contains(':'), "{}", p.rel);
        }
    }
}
