//! What kind of drive holds a folder: hard drive, SATA SSD, NVMe SSD or other solid state. Read-only: Windows is
//! asked about the volume (two storage property queries with no access rights) and nothing is written or opened
//! for reading. When Windows will not say, or the answer is odd (a spanned volume, a virtual disk), the answer is
//! `None`, never a guess.

use pcopti_core::game_readiness::DriveKind;
use std::path::Path;

/// STORAGE_BUS_TYPE values from winioctl.h.
const BUS_SATA: u32 = 11;
const BUS_NVME: u32 = 17;

/// The pure part: from "does the drive incur a seek penalty" and its bus type to a kind. A seek penalty means a
/// spinning disk whatever the bus; no penalty means solid state, told apart by bus.
pub fn classify(incurs_seek_penalty: Option<bool>, bus_type: Option<u32>) -> Option<DriveKind> {
    match incurs_seek_penalty? {
        true => Some(DriveKind::Hdd),
        false => Some(match bus_type {
            Some(BUS_NVME) => DriveKind::Nvme,
            Some(BUS_SATA) => DriveKind::SataSsd,
            _ => DriveKind::OtherSsd,
        }),
    }
}

/// The drive letter of a path like `D:\Games\x`, or None for a network or relative path.
pub fn drive_letter(path: &Path) -> Option<char> {
    let s = path.to_string_lossy();
    let s = s.strip_prefix(r"\\?\").unwrap_or(&s);
    let mut it = s.chars();
    let (c, colon) = (it.next()?, it.next()?);
    (c.is_ascii_alphabetic() && colon == ':').then(|| c.to_ascii_uppercase())
}

#[cfg(windows)]
pub fn kind_of(path: &Path) -> Option<DriveKind> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::Storage::FileSystem::{CreateFileW, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING};
    use windows_sys::Win32::System::Ioctl::{
        PropertyStandardQuery, StorageDeviceProperty, StorageDeviceSeekPenaltyProperty, DEVICE_SEEK_PENALTY_DESCRIPTOR, IOCTL_STORAGE_QUERY_PROPERTY, STORAGE_DEVICE_DESCRIPTOR, STORAGE_PROPERTY_QUERY,
    };
    use windows_sys::Win32::System::IO::DeviceIoControl;

    let letter = drive_letter(path)?;
    let name: Vec<u16> = std::ffi::OsString::from(format!(r"\\.\{letter}:")).encode_wide().chain(Some(0)).collect();
    // SAFETY: `name` is NUL-terminated. Access 0 asks for no rights at all, which is enough for a property query.
    let h = unsafe { CreateFileW(name.as_ptr(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE, std::ptr::null(), OPEN_EXISTING, 0, std::ptr::null_mut()) };
    if h == INVALID_HANDLE_VALUE {
        return None;
    }
    let ask = |property: i32, out: *mut u8, out_len: u32| -> bool {
        let q = STORAGE_PROPERTY_QUERY { PropertyId: property, QueryType: PropertyStandardQuery, AdditionalParameters: [0] };
        let mut got = 0u32;
        // SAFETY: `q` and `out` are valid for the sizes given, and `h` is an open handle until it is closed below.
        unsafe { DeviceIoControl(h, IOCTL_STORAGE_QUERY_PROPERTY, &q as *const _ as *const _, std::mem::size_of::<STORAGE_PROPERTY_QUERY>() as u32, out as *mut _, out_len, &mut got, std::ptr::null_mut()) != 0 }
    };
    // SAFETY: both descriptors are plain integers, so all-zero is a valid value.
    let mut penalty: DEVICE_SEEK_PENALTY_DESCRIPTOR = unsafe { std::mem::zeroed() };
    let seek = ask(StorageDeviceSeekPenaltyProperty, &mut penalty as *mut _ as *mut u8, std::mem::size_of::<DEVICE_SEEK_PENALTY_DESCRIPTOR>() as u32).then(|| penalty.IncursSeekPenalty != 0);
    let mut desc = [0u8; 1024];
    let bus = ask(StorageDeviceProperty, desc.as_mut_ptr(), desc.len() as u32).then(|| {
        // SAFETY: the buffer is at least as large as the header and Windows filled it; read without alignment demands.
        let d = unsafe { std::ptr::read_unaligned(desc.as_ptr() as *const STORAGE_DEVICE_DESCRIPTOR) };
        d.BusType as u32
    });
    // SAFETY: `h` came from CreateFileW and is closed once.
    unsafe { CloseHandle(h) };
    classify(seek, bus)
}

#[cfg(not(windows))]
pub fn kind_of(_path: &Path) -> Option<DriveKind> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_seek_penalty_is_a_hard_drive_whatever_the_bus() {
        assert_eq!(classify(Some(true), Some(BUS_SATA)), Some(DriveKind::Hdd));
        assert_eq!(classify(Some(true), None), Some(DriveKind::Hdd));
    }

    #[test]
    fn no_seek_penalty_is_solid_state_told_apart_by_bus() {
        assert_eq!(classify(Some(false), Some(BUS_NVME)), Some(DriveKind::Nvme));
        assert_eq!(classify(Some(false), Some(BUS_SATA)), Some(DriveKind::SataSsd));
        assert_eq!(classify(Some(false), Some(7)), Some(DriveKind::OtherSsd));
        assert_eq!(classify(Some(false), None), Some(DriveKind::OtherSsd));
    }

    #[test]
    fn nothing_known_is_not_a_guess() {
        assert_eq!(classify(None, Some(BUS_NVME)), None);
        assert_eq!(classify(None, None), None);
    }

    #[test]
    fn only_a_drive_letter_path_has_a_letter() {
        assert_eq!(drive_letter(Path::new(r"d:\Games\x")), Some('D'));
        assert_eq!(drive_letter(Path::new(r"\\?\C:\Games")), Some('C'));
        assert_eq!(drive_letter(Path::new(r"\\server\share\g")), None);
        assert_eq!(drive_letter(Path::new("games/x")), None);
    }
}
