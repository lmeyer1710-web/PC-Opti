//! Which programs are running right now: one ToolHelp snapshot, no PowerShell and no
//! child process, so the game watcher can poll it every few seconds for almost nothing.

use std::collections::HashSet;

/// Lower-case file names of every running process ("cyberpunk2077.exe").
#[cfg(windows)]
pub fn running_exes() -> Result<HashSet<String>, String> {
    use std::ffi::c_void;

    const TH32CS_SNAPPROCESS: u32 = 0x2;
    const INVALID_HANDLE_VALUE: isize = -1;
    const ERROR_NO_MORE_FILES: u32 = 18;

    #[repr(C)]
    struct ProcessEntry32W {
        size: u32,
        usage: u32,
        process_id: u32,
        default_heap_id: usize,
        module_id: u32,
        threads: u32,
        parent_process_id: u32,
        pri_class_base: i32,
        flags: u32,
        exe_file: [u16; 260],
    }

    extern "system" {
        fn CreateToolhelp32Snapshot(flags: u32, process_id: u32) -> isize;
        fn Process32FirstW(snapshot: isize, entry: *mut ProcessEntry32W) -> i32;
        fn Process32NextW(snapshot: isize, entry: *mut ProcessEntry32W) -> i32;
        fn CloseHandle(handle: *mut c_void) -> i32;
        fn GetLastError() -> u32;
    }

    // SAFETY: plain Win32 calls. The entry is zeroed with its size set as the API requires,
    // and the snapshot handle is closed on every path.
    unsafe {
        let snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snap == INVALID_HANDLE_VALUE || snap == 0 {
            return Err("Could not list running programs.".to_string());
        }
        let mut entry: ProcessEntry32W = std::mem::zeroed();
        entry.size = std::mem::size_of::<ProcessEntry32W>() as u32;
        let mut out = HashSet::new();
        let mut ok = Process32FirstW(snap, &mut entry);
        if ok == 0 {
            CloseHandle(snap as *mut c_void);
            return Err("Could not read the list of running programs.".to_string());
        }
        while ok != 0 {
            let len = entry.exe_file.iter().position(|&c| c == 0).unwrap_or(entry.exe_file.len());
            out.insert(String::from_utf16_lossy(&entry.exe_file[..len]).to_lowercase());
            ok = Process32NextW(snap, &mut entry);
        }
        // The list ends with ERROR_NO_MORE_FILES; anything else means it was cut short, and a
        // partial list would make running games look gone.
        let end = GetLastError();
        CloseHandle(snap as *mut c_void);
        if end != ERROR_NO_MORE_FILES || out.is_empty() {
            return Err("The list of running programs was incomplete.".to_string());
        }
        Ok(out)
    }
}

#[cfg(not(windows))]
pub fn running_exes() -> Result<HashSet<String>, String> {
    Err(crate::NOT_WINDOWS.to_string())
}

#[cfg(all(test, windows))]
mod tests {
    #[test]
    fn lists_this_test_process() {
        let exes = super::running_exes().unwrap();
        let me = std::env::current_exe().unwrap().file_name().unwrap().to_string_lossy().to_lowercase();
        assert!(exes.contains(&me), "{me} not in {} processes", exes.len());
    }
}
