//! Lists every running process with its parent, memory and CPU time, for the "what Lathe costs" figure.
//! One ToolHelp snapshot plus two cheap queries per process; no PowerShell and no child process. Processes
//! that cannot be opened (other users', protected) are skipped: they are never Lathe's own.

use pcopti_core::selfcost::Proc;

#[cfg(windows)]
pub fn processes() -> Result<Vec<Proc>, String> {
    use std::ffi::c_void;
    use windows_sys::Win32::Foundation::{CloseHandle, FILETIME};
    use windows_sys::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows_sys::Win32::System::Threading::{GetProcessTimes, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION};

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
        fn GetLastError() -> u32;
    }

    let ft = |f: FILETIME| ((f.dwHighDateTime as u64) << 32 | f.dwLowDateTime as u64) / 10_000; // 100 ns to ms

    // SAFETY: plain Win32 calls. Structures are zeroed with their size set as the API requires, and
    // every handle is closed on every path.
    unsafe {
        let snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snap == INVALID_HANDLE_VALUE || snap == 0 {
            return Err("Could not list running programs.".to_string());
        }
        let mut entry: ProcessEntry32W = std::mem::zeroed();
        entry.size = std::mem::size_of::<ProcessEntry32W>() as u32;
        let mut out = Vec::new();
        let mut ok = Process32FirstW(snap, &mut entry);
        while ok != 0 {
            let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, entry.process_id);
            if !h.is_null() {
                let mut mem: PROCESS_MEMORY_COUNTERS = std::mem::zeroed();
                mem.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
                let (mut c, mut e, mut k, mut u): (FILETIME, FILETIME, FILETIME, FILETIME) = std::mem::zeroed();
                let mem_ok = GetProcessMemoryInfo(h, &mut mem, mem.cb) != 0;
                let cpu_ok = GetProcessTimes(h, &mut c, &mut e, &mut k, &mut u) != 0;
                if mem_ok && cpu_ok {
                    out.push(Proc { pid: entry.process_id, parent: entry.parent_process_id, working_set_bytes: mem.WorkingSetSize as u64, cpu_ms: ft(k) + ft(u) });
                }
                CloseHandle(h);
            }
            ok = Process32NextW(snap, &mut entry);
        }
        let end = GetLastError();
        CloseHandle(snap as *mut c_void);
        if end != ERROR_NO_MORE_FILES || out.is_empty() {
            return Err("The list of running programs was incomplete.".to_string());
        }
        Ok(out)
    }
}

#[cfg(not(windows))]
pub fn processes() -> Result<Vec<Proc>, String> {
    Err(crate::NOT_WINDOWS.to_string())
}

#[cfg(all(test, windows))]
mod tests {
    #[test]
    fn this_test_process_is_listed_with_memory() {
        let me = std::process::id();
        let procs = super::processes().unwrap();
        let mine = procs.iter().find(|p| p.pid == me).expect("own process listed");
        assert!(mine.working_set_bytes > 1024 * 1024);
    }

    #[test]
    fn a_child_process_counts_toward_its_parent() {
        let mut child = std::process::Command::new("ping").args(["-n", "3", "127.0.0.1"]).stdout(std::process::Stdio::null()).spawn().unwrap();
        let v = pcopti_core::selfcost::family(&super::processes().unwrap(), std::process::id()).len();
        let _ = child.kill();
        assert!(v >= 2, "expected this test and its child, got {v}");
    }
}
