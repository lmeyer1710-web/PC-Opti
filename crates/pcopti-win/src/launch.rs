//! Starting a game and reading its icon. Both take a game the scanner found; what to run is
//! decided by pcopti_core::games::launch_target, never by text from the UI.

use pcopti_core::games::{self, FoundGame, LaunchTarget};

#[cfg(windows)]
mod sys {
    #[link(name = "shell32")]
    extern "system" {
        pub fn ShellExecuteW(hwnd: isize, op: *const u16, file: *const u16, params: *const u16, dir: *const u16, show: i32) -> isize;
    }
    #[link(name = "kernel32")]
    extern "system" {
        pub fn GetDriveTypeW(root: *const u16) -> u32;
    }
    /// DRIVE_REMOTE: a network drive.
    pub const DRIVE_REMOTE: u32 = 4;
    pub fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }
}

/// Why an exe could not be used.
#[derive(Debug, PartialEq, Eq)]
#[cfg_attr(not(windows), allow(dead_code))]
enum ExeProblem {
    Missing,
    /// It resolves (through a link or junction) to a place outside the game's folder.
    Outside,
}

#[cfg_attr(not(windows), allow(dead_code))]
const OUTSIDE_TEXT: &str = "The game's program is a link that leads outside its folder, so Lathe will not start it.";

/// The final path of `path` if it is a file that really lies inside `base`, after following every link and junction.
/// A link inside the game's folder that leads outside it is `Outside`. The returned path is the resolved one, so
/// what was checked is what gets started. (On Windows the `\\?\` prefix of a resolved drive path is dropped.)
fn contained_file(base: &std::path::Path, path: &std::path::Path) -> Result<std::path::PathBuf, ExeProblem> {
    let base = std::fs::canonicalize(base).map_err(|_| ExeProblem::Missing)?;
    let real = std::fs::canonicalize(path).map_err(|_| ExeProblem::Missing)?;
    if !real.starts_with(&base) {
        return Err(ExeProblem::Outside);
    }
    if !real.is_file() {
        return Err(ExeProblem::Missing);
    }
    let text = real.to_string_lossy();
    Ok(match text.strip_prefix(r"\\?\") {
        Some(rest) if rest.as_bytes().get(1) == Some(&b':') => std::path::PathBuf::from(rest),
        _ => real,
    })
}

/// The game's exe inside its folder. Epic stores only the file name, so if it is not at the
/// top, look for it in the sub-folders the scanner looks in. Anything that resolves outside the folder is refused.
#[cfg_attr(not(windows), allow(dead_code))]
fn resolve_exe(dir: &str, exe: &str) -> Result<std::path::PathBuf, ExeProblem> {
    let base = std::path::Path::new(dir);
    let mut outside = false;
    match contained_file(base, &base.join(exe)) {
        Ok(p) => return Ok(p),
        Err(ExeProblem::Outside) => outside = true,
        Err(ExeProblem::Missing) => {}
    }
    let name = exe.rsplit(['/', '\\']).next().unwrap_or(exe);
    for (rel, _) in crate::games::exes_in(base, 4) {
        if !rel.rsplit(['/', '\\']).next().is_some_and(|f| f.eq_ignore_ascii_case(name)) {
            continue;
        }
        match contained_file(base, &base.join(rel)) {
            Ok(p) => return Ok(p),
            Err(ExeProblem::Outside) => outside = true,
            Err(ExeProblem::Missing) => {}
        }
    }
    Err(if outside { ExeProblem::Outside } else { ExeProblem::Missing })
}

#[cfg(test)]
mod containment_tests {
    use super::*;

    fn temp(name: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("lathe-contain-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn an_exe_inside_the_folder_resolves_and_one_outside_does_not() {
        let root = temp("plain");
        let game = root.join("game");
        std::fs::create_dir_all(game.join("bin")).unwrap();
        std::fs::write(game.join("bin/g.exe"), b"x").unwrap();
        std::fs::write(root.join("evil.exe"), b"x").unwrap();
        assert!(resolve_exe(game.to_str().unwrap(), "bin/g.exe").is_ok());
        assert!(resolve_exe(game.to_str().unwrap(), "G.EXE").is_ok() || cfg!(unix), "found by name in a sub-folder");
        assert_eq!(resolve_exe(game.to_str().unwrap(), "missing.exe"), Err(ExeProblem::Missing));
        assert_eq!(resolve_exe(game.to_str().unwrap(), "../evil.exe"), Err(ExeProblem::Outside));
    }

    #[cfg(unix)]
    #[test]
    fn a_link_that_leads_outside_the_folder_is_refused() {
        let root = temp("link");
        let game = root.join("game");
        let outside = root.join("outside");
        std::fs::create_dir_all(&game).unwrap();
        std::fs::create_dir_all(&outside).unwrap();
        std::fs::write(outside.join("evil.exe"), b"x").unwrap();
        // The exe itself is a link to a program elsewhere.
        std::os::unix::fs::symlink(outside.join("evil.exe"), game.join("g.exe")).unwrap();
        assert_eq!(resolve_exe(game.to_str().unwrap(), "g.exe"), Err(ExeProblem::Outside));
        // A folder inside the game folder is a link to a folder elsewhere.
        std::os::unix::fs::symlink(&outside, game.join("bin")).unwrap();
        assert!(resolve_exe(game.to_str().unwrap(), "bin/evil.exe").is_err());
        // A link that stays inside is fine.
        std::fs::write(game.join("real.exe"), b"x").unwrap();
        std::os::unix::fs::symlink(game.join("real.exe"), game.join("alias.exe")).unwrap();
        assert!(resolve_exe(game.to_str().unwrap(), "alias.exe").is_ok());
    }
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
                let path = resolve_exe(&dir, &exe).map_err(|p| match p {
                    ExeProblem::Outside => OUTSIDE_TEXT.to_string(),
                    ExeProblem::Missing => format!("Could not find {exe} in {dir}. Rescan your games."),
                })?;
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

/// Opens one of the Windows Settings pages on the fixed list in `pcopti_core::settings_links`.
/// Open-only: nothing on the page is changed. The id is looked up, never used as an address.
pub fn open_settings_page(id: &str) -> Result<(), String> {
    let page = pcopti_core::settings_links::page(id).ok_or("That is not a Windows page Lathe knows.")?;
    #[cfg(not(windows))]
    {
        let _ = page;
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        let f = sys::wide(page.uri);
        let r = unsafe { sys::ShellExecuteW(0, sys::wide("open").as_ptr(), f.as_ptr(), std::ptr::null(), std::ptr::null(), 1) };
        if r > 32 {
            Ok(())
        } else {
            Err(format!("Windows could not open {} (code {r}). Open Settings and search for it.", page.title))
        }
    }
}

/// Opens one folder in File Explorer. It only opens: nothing is moved or deleted. Used for Lathe's own data folder.
pub fn open_dir(dir: &std::path::Path) -> Result<(), String> {
    #[cfg(not(windows))]
    {
        let _ = dir;
        Err(crate::NOT_WINDOWS.into())
    }
    #[cfg(windows)]
    {
        if !dir.is_dir() {
            return Err("That folder is not there yet.".into());
        }
        let f = sys::wide(&dir.to_string_lossy());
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
        let path = resolve_exe(&game.install_dir, &game.exe).map_err(|p| if p == ExeProblem::Outside { OUTSIDE_TEXT.to_string() } else { "Exe not found.".to_string() })?;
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

/// The drive root ("C:\\") of a path that starts with a drive letter, else None (UNC and relative paths).
#[cfg_attr(not(windows), allow(dead_code))]
fn drive_root(path: &str) -> Option<String> {
    let b = path.as_bytes();
    (b.len() >= 3 && b[0].is_ascii_alphabetic() && b[1] == b':' && (b[2] == b'\\' || b[2] == b'/')).then(|| format!("{}:\\", b[0] as char))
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
        // A program on a network drive can change under you. Only local drives are started from.
        match drive_root(path) {
            Some(root) if unsafe { sys::GetDriveTypeW(sys::wide(&root).as_ptr()) } != sys::DRIVE_REMOTE => {}
            Some(_) => return Err("That tool is on a network drive. Copy it to this PC and add it again.".into()),
            None => return Err("Lathe only starts tools from a drive letter on this PC.".into()),
        }
        let dir = p.parent().map(|d| d.to_string_lossy().into_owned());
        let (f, a, d) = (sys::wide(path), sys::wide(args), dir.as_deref().map(sys::wide));
        let r = unsafe { sys::ShellExecuteW(0, sys::wide("open").as_ptr(), f.as_ptr(), if args.is_empty() { std::ptr::null() } else { a.as_ptr() }, d.as_ref().map_or(std::ptr::null(), |d| d.as_ptr()), 1) };
        if r > 32 { Ok(()) } else { Err(format!("Windows could not start the tool (code {r}).")) }
    }
}

#[cfg(test)]
mod drive_root_tests {
    use super::drive_root;

    #[test]
    fn a_drive_letter_path_gives_its_root() {
        assert_eq!(drive_root("D:\\Tools\\a.exe").as_deref(), Some("D:\\"));
        assert_eq!(drive_root("z:/x/a.exe").as_deref(), Some("z:\\"));
    }

    #[test]
    fn shares_and_relative_paths_have_no_root() {
        assert_eq!(drive_root("\\\\server\\share\\a.exe"), None);
        assert_eq!(drive_root("\\\\?\\C:\\a.exe"), None);
        assert_eq!(drive_root("tools\\a.exe"), None);
        assert_eq!(drive_root("C:a.exe"), None);
    }
}
