//! A monitor's EDID: the small table it hands the PC to say what it can do. Reading it is how Lathe answers "why can't I pick 144 Hz".
//!
//! Pure parsing, no Windows calls: the bytes come from the platform layer. Serial numbers are deliberately not read.
//! What the table lists is what the monitor *claims*; it says nothing about the cable, dock or GPU in between.

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Mode {
    pub width: u32,
    pub height: u32,
    pub hz: f32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Hdr {
    /// The monitor lists HDR static metadata (HDR10 or HLG).
    pub supported: bool,
    /// Brightest peak it says it can reach, in nits, if it gives one.
    pub max_nits: Option<f32>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EdidInfo {
    /// Three-letter maker code, such as "DEL".
    pub maker: String,
    pub name: Option<String>,
    pub year: u16,
    pub width_cm: u8,
    pub height_cm: u8,
    /// Every mode the table lists, largest first. Not the same as every mode the monitor can really do.
    pub modes: Vec<Mode>,
    /// Vertical refresh range from the range-limits block, in Hz.
    pub refresh_range: Option<(u16, u16)>,
    pub max_pixel_clock_mhz: Option<u32>,
    pub hdr: Hdr,
    pub checksum_ok: bool,
}

#[derive(Debug, PartialEq)]
pub enum EdidError {
    TooShort,
    BadHeader,
}

const HEADER: [u8; 8] = [0, 255, 255, 255, 255, 255, 255, 0];

/// Common video codes (CTA-861) that monitors list for 1080p and 4K at faster rates.
const VICS: &[(u8, u32, u32, f32)] = &[
    (4, 1280, 720, 60.0),
    (16, 1920, 1080, 60.0),
    (31, 1920, 1080, 50.0),
    (63, 1920, 1080, 120.0),
    (64, 1920, 1080, 100.0),
    (95, 3840, 2160, 30.0),
    (96, 3840, 2160, 50.0),
    (97, 3840, 2160, 60.0),
    (117, 3840, 2160, 100.0),
    (118, 3840, 2160, 120.0),
];

pub fn parse(b: &[u8]) -> Result<EdidInfo, EdidError> {
    if b.len() < 128 {
        return Err(EdidError::TooShort);
    }
    if b[..8] != HEADER {
        return Err(EdidError::BadHeader);
    }
    let checksum_ok = b[..128].iter().fold(0u8, |a, x| a.wrapping_add(*x)) == 0;
    let m = u16::from_be_bytes([b[8], b[9]]);
    let maker: String = [(m >> 10) & 31, (m >> 5) & 31, m & 31]
        .iter()
        .map(|c| (b'A' + (*c as u8).saturating_sub(1)) as char)
        .collect();

    let mut modes: Vec<Mode> = Vec::new();
    let mut name = None;
    let mut refresh_range = None;
    let mut max_clock = None;

    // Older fixed modes.
    let est = |bits: u8, list: [(u32, u32, f32); 8], modes: &mut Vec<Mode>| {
        for (i, (w, h, hz)) in list.iter().enumerate() {
            if bits & (0x80 >> i) != 0 && *w != 0 {
                modes.push(Mode {
                    width: *w,
                    height: *h,
                    hz: *hz,
                });
            }
        }
    };
    est(
        b[35],
        [
            (720, 400, 70.0),
            (720, 400, 88.0),
            (640, 480, 60.0),
            (640, 480, 67.0),
            (640, 480, 72.0),
            (640, 480, 75.0),
            (800, 600, 56.0),
            (800, 600, 60.0),
        ],
        &mut modes,
    );
    est(
        b[36],
        [
            (800, 600, 72.0),
            (800, 600, 75.0),
            (832, 624, 75.0),
            (1024, 768, 87.0),
            (1024, 768, 60.0),
            (1024, 768, 70.0),
            (1024, 768, 75.0),
            (1280, 1024, 75.0),
        ],
        &mut modes,
    );

    // Standard timings.
    for i in 0..8 {
        let (x, y) = (b[38 + i * 2], b[39 + i * 2]);
        if x == 1 && y == 1 {
            continue;
        }
        let w = (x as u32 + 31) * 8;
        let h = match y >> 6 {
            0 => w * 10 / 16,
            1 => w * 3 / 4,
            2 => w * 4 / 5,
            _ => w * 9 / 16,
        };
        modes.push(Mode {
            width: w,
            height: h,
            hz: ((y & 63) + 60) as f32,
        });
    }

    // Four 18-byte descriptors: detailed timings, the name, the range limits.
    for d in 0..4 {
        let o = 54 + d * 18;
        let blk = &b[o..o + 18];
        if let Some(mode) = detailed(blk) {
            modes.push(mode);
        } else if blk[0] == 0 && blk[1] == 0 {
            match blk[3] {
                0xFC => {
                    let s: String = blk[5..18]
                        .iter()
                        .take_while(|c| **c != 0x0A)
                        .map(|c| *c as char)
                        .collect::<String>()
                        .trim()
                        .to_string();
                    if !s.is_empty() {
                        name = Some(s);
                    }
                }
                0xFD => {
                    // Bits 0-1 of byte 4 add 255 to the vertical limits.
                    let add = if blk[4] & 0b10 != 0 { 255u16 } else { 0 };
                    let lo = blk[5] as u16 + if blk[4] & 0b01 != 0 { 255 } else { 0 };
                    refresh_range = Some((lo.min(1000), (blk[6] as u16 + add).min(1000)));
                    if blk[9] != 0xFF {
                        max_clock = Some(blk[9] as u32 * 10);
                    }
                }
                _ => {}
            }
        }
    }

    // CTA extension blocks: more timings and the HDR flag.
    let mut hdr = Hdr {
        supported: false,
        max_nits: None,
    };
    let ext = b[126] as usize;
    for e in 0..ext {
        let s = 128 * (e + 1);
        if b.len() < s + 128 || b[s] != 0x02 {
            continue;
        }
        let blk = &b[s..s + 128];
        let dtd = blk[2] as usize;
        let mut i = 4;
        while i < dtd.min(127) {
            let (tag, len) = (blk[i] >> 5, (blk[i] & 31) as usize);
            if i + len >= 128 {
                break;
            }
            let data = &blk[i + 1..i + 1 + len];
            match tag {
                2 => {
                    for code in data {
                        if let Some((_, w, h, hz)) = VICS.iter().find(|v| v.0 == (code & 0x7F)) {
                            modes.push(Mode {
                                width: *w,
                                height: *h,
                                hz: *hz,
                            });
                        }
                    }
                }
                7 if data.first() == Some(&6) && data.len() >= 3 => {
                    hdr.supported = data[1] & 0b1100 != 0;
                    if data.len() >= 4 && data[3] != 0 {
                        hdr.max_nits = Some(50.0 * 2f32.powf(data[3] as f32 / 32.0));
                    }
                }
                _ => {}
            }
            i += len + 1;
        }
        let mut o = dtd;
        while dtd >= 4 && o + 18 <= 127 {
            if let Some(mode) = detailed(&blk[o..o + 18]) {
                modes.push(mode);
            }
            o += 18;
        }
    }

    modes.sort_by_key(|m| std::cmp::Reverse((m.width * m.height, m.hz as u32)));
    modes.dedup_by(|a, c| a.width == c.width && a.height == c.height && (a.hz - c.hz).abs() < 0.5);
    Ok(EdidInfo {
        maker,
        name,
        year: 1990 + b[17] as u16,
        width_cm: b[21],
        height_cm: b[22],
        modes,
        refresh_range,
        max_pixel_clock_mhz: max_clock,
        hdr,
        checksum_ok,
    })
}

fn detailed(blk: &[u8]) -> Option<Mode> {
    let clock = u16::from_le_bytes([blk[0], blk[1]]) as u32 * 10_000;
    if clock == 0 {
        return None;
    }
    let ha = blk[2] as u32 | ((blk[4] as u32 & 0xF0) << 4);
    let hb = blk[3] as u32 | ((blk[4] as u32 & 0x0F) << 8);
    let va = blk[5] as u32 | ((blk[7] as u32 & 0xF0) << 4);
    let vb = blk[6] as u32 | ((blk[7] as u32 & 0x0F) << 8);
    let total = (ha + hb) * (va + vb);
    if total == 0 || ha == 0 || va == 0 {
        return None;
    }
    Some(Mode {
        width: ha,
        height: va,
        hz: clock as f32 / total as f32,
    })
}

/// The fastest listed refresh at a resolution, in Hz.
pub fn max_refresh_at(info: &EdidInfo, width: u32, height: u32) -> Option<f32> {
    info.modes
        .iter()
        .filter(|m| m.width == width && m.height == height)
        .map(|m| m.hz)
        .fold(None, |a, h| Some(a.map_or(h, |x: f32| x.max(h))))
}

/// Plain-words hints on why a wanted refresh rate may not be on offer at this resolution. A hint is a place to look, not a diagnosis.
pub fn hints_for(info: &EdidInfo, width: u32, height: u32, wanted_hz: f32) -> Vec<String> {
    let mut out = Vec::new();
    match max_refresh_at(info, width, height) {
        Some(best) if best + 0.5 >= wanted_hz => {
            out.push(format!("This monitor lists {:.0} Hz at {}x{}. If Windows doesn't offer it, look at the cable, dock or KVM, or the graphics driver.", best, width, height));
        }
        Some(best) => out.push(format!("This monitor lists at most {:.0} Hz at {}x{}, below {:.0} Hz. A different resolution, or a different cable or port on the monitor, may unlock more.", best, width, height, wanted_hz)),
        None => out.push(format!("{}x{} isn't in this monitor's table at all. Windows can still offer modes it works out itself, but the monitor hasn't said it can do them.", width, height)),
    }
    if let Some((_, max)) = info.refresh_range {
        if (max as f32) < wanted_hz {
            out.push(format!("Its range limits stop at {} Hz.", max));
        }
    }
    if info.name.is_none() {
        out.push("The monitor gave no name. If Windows calls it \"Generic PnP Monitor\", the handshake may have failed: try another cable or port, or turn off the dock or KVM.".into());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dtd(clock_10khz: u16, ha: u32, hb: u32, va: u32, vb: u32) -> [u8; 18] {
        let mut d = [0u8; 18];
        d[0..2].copy_from_slice(&clock_10khz.to_le_bytes());
        d[2] = ha as u8;
        d[3] = hb as u8;
        d[4] = (((ha >> 8) as u8) << 4) | ((hb >> 8) as u8);
        d[5] = va as u8;
        d[6] = vb as u8;
        d[7] = (((va >> 8) as u8) << 4) | ((vb >> 8) as u8);
        d
    }
    fn text(tag: u8, s: &str) -> [u8; 18] {
        let mut d = [0x20u8; 18];
        d[0] = 0;
        d[1] = 0;
        d[2] = 0;
        d[3] = tag;
        d[4] = 0;
        for (i, c) in s.bytes().enumerate() {
            d[5 + i] = c;
        }
        d[5 + s.len()] = 0x0A;
        d
    }
    fn range(min_v: u8, max_v: u8, clock_mhz_tens: u8) -> [u8; 18] {
        let mut d = [0u8; 18];
        d[3] = 0xFD;
        d[5] = min_v;
        d[6] = max_v;
        d[7] = 30;
        d[8] = 200;
        d[9] = clock_mhz_tens;
        d
    }
    fn fix(b: &mut [u8], len: usize) {
        b[len - 1] = 0;
        let s = b[..len].iter().fold(0u8, |a, x| a.wrapping_add(*x));
        b[len - 1] = 0u8.wrapping_sub(s);
    }

    /// A 1080p 144 Hz monitor called "TestView", with an HDR block in a CTA extension.
    fn monitor(with_name: bool, with_hdr: bool) -> Vec<u8> {
        let mut b = vec![0u8; 256];
        b[..8].copy_from_slice(&HEADER);
        // "DEL": D=4, E=5, L=12
        let m: u16 = (4 << 10) | (5 << 5) | 12;
        b[8..10].copy_from_slice(&m.to_be_bytes());
        b[17] = 30;
        b[21] = 53;
        b[22] = 30;
        b[35] = 0b0010_0001; // 640x480@60 and 800x600@60... bit 5 and bit 0
        for i in 0..8 {
            b[38 + i * 2] = 1;
            b[39 + i * 2] = 1;
        }
        b[38] = 0xD1;
        b[39] = 0xC0; // (209+31)*8 = 1920, 16:9, 60 Hz
                      // 1920x1080, 2200x1125 total at 144 Hz = 356.4 MHz -> 35640 (10 kHz units)
        b[54..72].copy_from_slice(&dtd(35640, 1920, 280, 1080, 45));
        if with_name {
            b[72..90].copy_from_slice(&text(0xFC, "TestView"));
        }
        b[90..108].copy_from_slice(&range(48, 144, 40));
        if with_hdr {
            b[126] = 1;
            let e = 128;
            b[e] = 0x02;
            b[e + 1] = 3;
            b[e + 2] = 4 + 3 + 5;
            // Video data block: VIC 16 (1080p60) and 63 (1080p120).
            b[e + 4] = (2 << 5) | 2;
            b[e + 5] = 16;
            b[e + 6] = 63;
            // HDR static metadata: tag 7, ext 6, flags (PQ), metadata types, max luminance code 96 => 50*2^3 = 400 nits.
            b[e + 7] = (7 << 5) | 4;
            b[e + 8] = 6;
            b[e + 9] = 0b0000_0100;
            b[e + 10] = 1;
            b[e + 11] = 96;
            fix(&mut b[e..e + 128], 128);
        }
        fix(&mut b[..128], 128);
        b
    }

    #[test]
    fn refuses_what_is_not_an_edid() {
        assert_eq!(parse(&[0u8; 64]), Err(EdidError::TooShort));
        assert_eq!(parse(&[7u8; 128]), Err(EdidError::BadHeader));
    }

    #[test]
    fn reads_maker_name_year_and_size() {
        let i = parse(&monitor(true, false)).unwrap();
        assert_eq!(i.maker, "DEL");
        assert_eq!(i.name.as_deref(), Some("TestView"));
        assert_eq!(i.year, 2020);
        assert_eq!((i.width_cm, i.height_cm), (53, 30));
        assert!(i.checksum_ok);
    }

    #[test]
    fn works_out_the_detailed_timing_refresh() {
        let i = parse(&monitor(true, false)).unwrap();
        let hz = max_refresh_at(&i, 1920, 1080).unwrap();
        assert!((hz - 144.0).abs() < 0.5, "{hz}");
    }

    #[test]
    fn lists_standard_and_older_modes_and_sorts_largest_first() {
        let i = parse(&monitor(true, false)).unwrap();
        assert!(i
            .modes
            .iter()
            .any(|m| m.width == 640 && m.height == 480 && m.hz == 60.0));
        assert!(i
            .modes
            .iter()
            .any(|m| m.width == 1920 && m.height == 1080 && m.hz == 60.0));
        assert_eq!((i.modes[0].width, i.modes[0].height), (1920, 1080));
    }

    #[test]
    fn reads_range_limits() {
        let i = parse(&monitor(true, false)).unwrap();
        assert_eq!(i.refresh_range, Some((48, 144)));
        assert_eq!(i.max_pixel_clock_mhz, Some(400));
    }

    #[test]
    fn reads_hdr_and_extra_modes_from_the_cta_block() {
        let i = parse(&monitor(true, true)).unwrap();
        assert!(i.hdr.supported);
        assert!((i.hdr.max_nits.unwrap() - 400.0).abs() < 1.0);
        assert!(i.modes.iter().any(|m| m.width == 1920 && m.hz == 120.0));
        let plain = parse(&monitor(true, false)).unwrap();
        assert!(!plain.hdr.supported);
    }

    #[test]
    fn a_bad_checksum_is_noted_not_fatal() {
        let mut b = monitor(true, false);
        b[100] ^= 0xFF;
        assert!(!parse(&b).unwrap().checksum_ok);
    }

    #[test]
    fn hints_say_what_the_monitor_lists_without_diagnosing() {
        let i = parse(&monitor(true, false)).unwrap();
        let h = hints_for(&i, 1920, 1080, 144.0);
        assert!(h[0].contains("lists 144 Hz"), "{h:?}");
        let low = hints_for(&i, 1920, 1080, 240.0);
        assert!(low[0].contains("at most 144 Hz"));
        assert!(low.iter().any(|t| t.contains("range limits stop at 144")));
        let none = hints_for(&i, 2560, 1440, 144.0);
        assert!(none[0].contains("isn't in this monitor's table"));
    }

    #[test]
    fn a_missing_name_points_at_a_failed_handshake() {
        let i = parse(&monitor(false, false)).unwrap();
        assert!(hints_for(&i, 1920, 1080, 144.0)
            .iter()
            .any(|t| t.contains("Generic PnP")));
    }
}
