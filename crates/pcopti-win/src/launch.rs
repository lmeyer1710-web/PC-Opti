//! Starting a game and reading its icon. Both take a game the scanner found; what to run is
//! decided by pcopti_core::games::launch_target, never by text from the UI.

use pcopti_core::games::{self, FoundGame, LaunchTarget};

#[cfg(windows)]
mod sys {
    #[link(name = "shell32")]
    extern "system" {
        pub fn ShellExecuteW(hwnd: isize, op: *const u16, file: *const u16, params: *const u16, dir: *const u16, show: i32) -> isize;
    }
    pub fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }
}

/// The game's exe inside its folder. Epic stores only the file name, so if it is not at the
/// top, look for it in the sub-folders the scanner looks in.
#[cfg(windows)]
fn resolve_exe(dir: &str, exe: &str) -> Option<std::path::PathBuf> {
    let base = std::path::Path::new(dir);
    let direct = base.join(exe);
    if direct.is_file() {
        return Some(direct);
    }
    let name = exe.rsplit(['/', '\\']).next().unwrap_or(exe);
    crate::games::exes_in(base, 4).into_iter().find(|(rel, _)| rel.rsplit(['/', '\\']).next().is_some_and(|f| f.eq_ignore_ascii_case(name))).map(|(rel, _)| base.join(rel))
}

/// Starts the game the way its store would: through the launcher URI, else the .exe from its own folder.
pub fn launch(game: &FoundGame) -> Result<(), String> {
    #[cfg(not(windows))]
    {
        let _ = game;
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        let target = games::launch_target(game).ok_or_else(|| format!("{} has no way to start it that PC-Opti trusts.", game.name))?;
        let (file, dir) = match target {
            LaunchTarget::Uri(uri) => (uri, None),
            LaunchTarget::Exe { dir, exe } => {
                let path = resolve_exe(&dir, &exe).ok_or_else(|| format!("Could not find {exe} in {dir}. Rescan your games."))?;
                (path.to_string_lossy().into_owned(), Some(dir))
            }
        };
        let (f, d) = (sys::wide(&file), dir.as_deref().map(sys::wide));
        // ShellExecute handles protocol URIs and programs that ask for administrator rights.
        let r = unsafe { sys::ShellExecuteW(0, sys::wide("open").as_ptr(), f.as_ptr(), std::ptr::null(), d.as_ref().map_or(std::ptr::null(), |d| d.as_ptr()), 1) };
        if r > 32 {
            Ok(())
        } else {
            Err(format!("Windows could not start {} (code {r}).", game.name))
        }
    }
}

/// Opens the game's own folder in File Explorer. Only the folder the scanner found is opened, and only if it exists.
pub fn open_folder(game: &FoundGame) -> Result<(), String> {
    #[cfg(not(windows))]
    {
        let _ = game;
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        if !std::path::Path::new(&game.install_dir).is_dir() {
            return Err(format!("The folder for {} is not there any more. Rescan your games.", game.name));
        }
        let f = sys::wide(&game.install_dir);
        let r = unsafe { sys::ShellExecuteW(0, sys::wide("open").as_ptr(), f.as_ptr(), std::ptr::null(), std::ptr::null(), 1) };
        if r > 32 {
            Ok(())
        } else {
            Err(format!("Windows could not open the folder (code {r})."))
        }
    }
}

/// The game's icon as a "data:image/png;base64,..." URL, taken from its .exe.
pub fn icon_data_url(game: &FoundGame) -> Result<String, String> {
    #[cfg(not(windows))]
    {
        let _ = game;
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        if !games::is_safe_exe_rel(&game.exe) {
            return Err("No exe to read an icon from.".into());
        }
        let path = resolve_exe(&game.install_dir, &game.exe).ok_or("Exe not found.")?;
        let script = format!(
            "Add-Type -AssemblyName System.Drawing; $i=[System.Drawing.Icon]::ExtractAssociatedIcon({}); if(-not $i){{exit 1}}; $ms=New-Object IO.MemoryStream; $i.ToBitmap().Save($ms,[System.Drawing.Imaging.ImageFormat]::Png); [Convert]::ToBase64String($ms.ToArray())",
            crate::powershell::quote(&path.to_string_lossy())
        );
        let b64 = crate::powershell::run(&script)?;
        if b64.is_empty() || !b64.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=')) {
            return Err("No icon in the exe.".into());
        }
        Ok(format!("data:image/png;base64,{b64}"))
    }
}

/// Starts a program the person added. The program and its arguments come from Lathe's own saved list, never
/// from the screen. It is started as the person would start it: no injection, no change to the program.
pub fn launch_tool(path: &str, args: &str) -> Result<(), String> {
    #[cfg(not(windows))]
    {
        let _ = (path, args);
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        let p = std::path::Path::new(path);
        if !p.is_file() {
            return Err("The tool is no longer at the place you added it from. Remove it and add it again.".into());
        }
        let dir = p.parent().map(|d| d.to_string_lossy().into_owned());
        let (f, a, d) = (sys::wide(path), sys::wide(args), dir.as_deref().map(sys::wide));
        let r = unsafe { sys::ShellExecuteW(0, sys::wide("open").as_ptr(), f.as_ptr(), if args.is_empty() { std::ptr::null() } else { a.as_ptr() }, d.as_ref().map_or(std::ptr::null(), |d| d.as_ptr()), 1) };
        if r > 32 { Ok(()) } else { Err(format!("Windows could not start the tool (code {r}).")) }
    }
}
