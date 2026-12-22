//! Reads the graphics cards and Windows' per-app graphics preference for scanned games. Read-only.

use pcopti_core::games::FoundGame;
use pcopti_core::gpu_pref::{self, Entry, GpuPrefReport};

/// Names of the video adapters Windows lists.
fn gpu_names() -> Result<Vec<String>, String> {
    let out = crate::powershell::run("Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }")?;
    Ok(out.lines().map(|l| l.trim().to_string()).filter(|l| !l.is_empty()).collect())
}

/// The registry entry for one program's full path.
fn entry_for(exe_path: &str) -> Entry {
    let v = crate::winreg_impl::read_user_string(gpu_pref::KEY, exe_path);
    if v.is_empty() {
        Entry::Missing
    } else {
        Entry::Set(v)
    }
}

pub fn report(games: &[FoundGame]) -> Result<GpuPrefReport, String> {
    let names = gpu_names()?;
    let rows: Vec<_> = games
        .iter()
        .map(|g| {
            let exe = std::path::Path::new(&g.install_dir).join(&g.exe);
            let e = (!g.exe.is_empty() && exe.is_file()).then(|| entry_for(&exe.to_string_lossy()));
            (g.id.clone(), g.name.clone(), e)
        })
        .collect();
    Ok(gpu_pref::check(&names, &rows))
}
