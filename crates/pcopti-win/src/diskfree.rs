//! Free space on the drive that holds a folder (`GetDiskFreeSpaceExW`). Read-only.

use std::path::Path;

/// Bytes free for this user on the drive holding `dir`, or `None` if Windows would not say.
#[cfg(windows)]
pub fn free_bytes(dir: &Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;
    let wide: Vec<u16> = dir.as_os_str().encode_wide().chain(Some(0)).collect();
    let mut free = 0u64;
    // SAFETY: `wide` is NUL-terminated and `free` is a valid out-pointer; the other two are optional.
    let ok = unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut free, std::ptr::null_mut(), std::ptr::null_mut()) };
    (ok != 0).then_some(free)
}

#[cfg(not(windows))]
pub fn free_bytes(_dir: &Path) -> Option<u64> {
    None
}

#[cfg(test)]
mod tests {
    #[test]
    fn off_windows_the_answer_is_unknown_not_a_number() {
        #[cfg(not(windows))]
        assert_eq!(super::free_bytes(std::path::Path::new("/")), None);
    }
}
