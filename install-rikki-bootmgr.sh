#!/usr/bin/env bash
# ==============================================================================
# Rikki — Boot Manager Script (install-rikki-bootmgr.sh)
# macOS-style Startup Manager · NVIDIA DRM/KMS + UEFI
# Generated dynamically with 6 Rust crate files.
#
# Usage:
#   chmod +x install-rikki-bootmgr.sh
#   ./install-rikki-bootmgr.sh [--dir ./rikki-bootmgr] [--build | --no-build] [--install] [--target native | x86_64-unknown-linux-musl]
# ==============================================================================
set -euo pipefail

OUT_DIR="./rikki-bootmgr"
DO_BUILD="1"
DO_INSTALL="0"
DO_REFRESH="0"
BUILD_TARGET="native"
GITHUB_REPO="RennyDemmy/rikki"
GITHUB_BRANCH="main"

usage() {
  cat <<'USAGE'
Rikki Boot Manager Script Installer (install-rikki-bootmgr.sh)

Options:
  --dir <path>        Target directory for the Rust crate (default: ./rikki-bootmgr)
  --build             Compile release binary with Cargo after extracting
  --no-build          Only write the Rust source files
  --install           Install /sbin/rikki-bootmgr into system paths (requires root)
  --target <triple>   Rust target triple (default: native; use "native" for host target)
  --refresh           Update install-rikki-bootmgr.sh directly from GitHub (pure curl/wget, no Python)
  --repo <owner/repo> GitHub repo for --refresh (default: RennyDemmy/rikki)
  --branch <branch>   Git branch for --refresh (default: main)
  -h, --help          Show this help message
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)
      if [[ $# -lt 2 ]]; then
        echo "[rikki] error: --dir requires a path argument." >&2
        exit 1
      fi
      OUT_DIR="$2"
      shift 2
      ;;
    --build)
      DO_BUILD="1"
      shift
      ;;
    --no-build)
      DO_BUILD="0"
      shift
      ;;
    --install)
      DO_INSTALL="1"
      shift
      ;;
    --target)
      if [[ $# -lt 2 ]]; then
        echo "[rikki] error: --target requires a Rust target triple or 'native'." >&2
        exit 1
      fi
      BUILD_TARGET="$2"
      shift 2
      ;;
    --uefi)
      BUILD_TARGET="x86_64-unknown-uefi"
      shift
      ;;
    --refresh)
      DO_REFRESH="1"
      shift
      ;;
    --repo)
      if [[ $# -lt 2 ]]; then
        echo "[rikki] error: --repo requires <owner/repo>." >&2
        exit 1
      fi
      GITHUB_REPO="$2"
      shift 2
      ;;
    --branch)
      if [[ $# -lt 2 ]]; then
        echo "[rikki] error: --branch requires a branch name." >&2
        exit 1
      fi
      GITHUB_BRANCH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[rikki] unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$DO_REFRESH" == "1" ]]; then
  RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/install-rikki-bootmgr.sh"
  TARGET_SCRIPT="${BASH_SOURCE[0]:-./install-rikki-bootmgr.sh}"
  TMP_SCRIPT="$(mktemp)"
  echo "[rikki] Refreshing ${TARGET_SCRIPT} from ${RAW_URL} ..."
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$RAW_URL" -o "$TMP_SCRIPT"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$TMP_SCRIPT" "$RAW_URL"
  else
    echo "[rikki] error: curl or wget is required for --refresh." >&2
    rm -f "$TMP_SCRIPT"
    exit 1
  fi
  if ! bash -n "$TMP_SCRIPT"; then
    echo "[rikki] error: downloaded script failed bash syntax check; aborting overwrite." >&2
    rm -f "$TMP_SCRIPT"
    exit 1
  fi
  chmod +x "$TMP_SCRIPT"
  mv "$TMP_SCRIPT" "$TARGET_SCRIPT"
  echo "[rikki] Refreshed ${TARGET_SCRIPT} successfully."
  exit 0
fi

echo "[rikki] Writing Boot Manager Script Rust workspace into $OUT_DIR..."
mkdir -p "$OUT_DIR/src"

cat <<'RIKKI_FILE_EOF_1' > "$OUT_DIR/Cargo.toml"
[package]
name = "rikki-bootmgr"
version = "0.6.0"
edition = "2021"
description = "macOS-inspired dark graphite Linux (NVIDIA DRM/KMS + fbdev) and bare-metal UEFI boot manager with anti-aliased graphics and mouse support."
license = "MIT OR Apache-2.0"

[[bin]]
name = "rikki-bootmgr"
path = "src/main.rs"

[target.'cfg(unix)'.dependencies]
fontdue = "0.9"
libc = "0.2"

[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
strip = "symbols"
panic = "abort"
RIKKI_FILE_EOF_1

cat <<'RIKKI_FILE_EOF_2' > "$OUT_DIR/src/fb.rs"
#![allow(dead_code)]

use std::collections::HashMap;
use std::fs::{self, File, OpenOptions};
use std::io::{Seek, SeekFrom, Write};
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::ptr;

use fontdue::{Font, FontSettings, Metrics};

// -----------------------------------------------------------------------------
// macOS Dark Graphite Palette (sRGB 0x00RRGGBB)
// -----------------------------------------------------------------------------
pub const BG_DARK_GREY: u32 = 0x0018_1A1F;
pub const BG_CENTER_GLOW: u32 = 0x0026_2933;
pub const BG_EDGE_DEEP: u32 = 0x0011_1318;
pub const GLASS_FILL: u32 = 0x002B_2F39;
pub const GLASS_HOVER: u32 = 0x0037_3C49;
pub const GLASS_ACTIVE: u32 = 0x0043_4958;
pub const HAIRLINE_LIGHT: u32 = 0x00FF_FFFF;
pub const ACCENT_MAC_BLUE: u32 = 0x000A_84FF;
pub const ACCENT_MAC_BLUE_HOVER: u32 = 0x0033_99FF;
pub const TEXT_LIGHT: u32 = 0x00F5_F7FA;
pub const TEXT_SECONDARY: u32 = 0x00B8_C0CC;
pub const TEXT_MUTED: u32 = 0x008A_93A2;
pub const STATUS_OK: u32 = 0x0030_D158;
pub const STATUS_WARN: u32 = 0x00FF_9F0A;
pub const STATUS_ERR: u32 = 0x00FF_453A;
pub const CURSOR_FILL: u32 = 0x0016_181D;
pub const CURSOR_STROKE: u32 = 0x00FF_FFFF;

// Legacy aliases kept for compatibility across crates
pub const CARD_GREY: u32 = GLASS_FILL;
pub const CARD_HOVER: u32 = GLASS_HOVER;
pub const BORDER_GREY: u32 = 0x003A_404E;
pub const BAR_TRACK: u32 = 0x0034_3944;
pub const ACCENT_COPPER: u32 = ACCENT_MAC_BLUE;
pub const ACCENT_COPPER_HOVER: u32 = ACCENT_MAC_BLUE_HOVER;

// -----------------------------------------------------------------------------
// Linux FBDev ioctls & exact kernel ABI structs (160-byte fb_var_screeninfo)
// -----------------------------------------------------------------------------
const FBIOGET_VSCREENINFO: u64 = 0x4600;
const FBIOGET_FSCREENINFO: u64 = 0x4602;

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct FbBitfield {
    offset: u32,
    length: u32,
    msb_right: u32,
}

#[repr(C)]
struct FbVarScreenInfo {
    xres: u32,
    yres: u32,
    xres_virtual: u32,
    yres_virtual: u32,
    xoffset: u32,
    yoffset: u32,
    bits_per_pixel: u32,
    grayscale: u32,
    red: FbBitfield,
    green: FbBitfield,
    blue: FbBitfield,
    transp: FbBitfield,
    _rest: [u32; 20],
}

impl Default for FbVarScreenInfo {
    fn default() -> Self {
        Self {
            xres: 0,
            yres: 0,
            xres_virtual: 0,
            yres_virtual: 0,
            xoffset: 0,
            yoffset: 0,
            bits_per_pixel: 32,
            grayscale: 0,
            red: FbBitfield { offset: 16, length: 8, msb_right: 0 },
            green: FbBitfield { offset: 8, length: 8, msb_right: 0 },
            blue: FbBitfield { offset: 0, length: 8, msb_right: 0 },
            transp: FbBitfield { offset: 24, length: 8, msb_right: 0 },
            _rest: [0u32; 20],
        }
    }
}

#[repr(C)]
struct FbFixScreenInfo {
    id: [u8; 16],
    smem_start: usize,
    smem_len: u32,
    fb_type: u32,
    type_aux: u32,
    visual: u32,
    xpanstep: u16,
    ypanstep: u16,
    ywrapstep: u16,
    _pad0: u16,
    line_length: u32,
    _rest: [u8; 32],
}

impl Default for FbFixScreenInfo {
    fn default() -> Self {
        Self {
            id: [0u8; 16],
            smem_start: 0,
            smem_len: 0,
            fb_type: 0,
            type_aux: 0,
            visual: 0,
            xpanstep: 0,
            ypanstep: 0,
            ywrapstep: 0,
            _pad0: 0,
            line_length: 0,
            _rest: [0u8; 32],
        }
    }
}

// -----------------------------------------------------------------------------
// Direct Linux DRM/KMS Dumb-Buffer ABI (Works natively with NVIDIA proprietary
// nvidia-drm.modeset=1 even when /dev/fb0 is unavailable or fbdev=0)
// -----------------------------------------------------------------------------
const fn drm_io(nr: u32) -> libc::Ioctl {
    ((0x64u32 << 8) | nr) as libc::Ioctl
}

const fn drm_iowr(nr: u32, size: usize) -> libc::Ioctl {
    ((3u32 << 30) | ((size as u32) << 16) | (0x64u32 << 8) | nr) as libc::Ioctl
}

const DRM_IOCTL_SET_MASTER: libc::Ioctl = drm_io(0x1e);
const DRM_IOCTL_DROP_MASTER: libc::Ioctl = drm_io(0x1f);

#[repr(C)]
#[derive(Default)]
struct DrmModeCardRes {
    fb_id_ptr: u64,
    crtc_id_ptr: u64,
    connector_id_ptr: u64,
    encoder_id_ptr: u64,
    count_fbs: u32,
    count_crtcs: u32,
    count_connectors: u32,
    count_encoders: u32,
    min_width: u32,
    max_width: u32,
    min_height: u32,
    max_height: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct DrmModeModeInfo {
    clock: u32,
    hdisplay: u16,
    hsync_start: u16,
    hsync_end: u16,
    htotal: u16,
    hskew: u16,
    vdisplay: u16,
    vsync_start: u16,
    vsync_end: u16,
    vtotal: u16,
    vscan: u16,
    vrefresh: u32,
    flags: u32,
    mode_type: u32,
    name: [u8; 32],
}

impl Default for DrmModeModeInfo {
    fn default() -> Self {
        Self {
            clock: 0,
            hdisplay: 0,
            hsync_start: 0,
            hsync_end: 0,
            htotal: 0,
            hskew: 0,
            vdisplay: 0,
            vsync_start: 0,
            vsync_end: 0,
            vtotal: 0,
            vscan: 0,
            vrefresh: 0,
            flags: 0,
            mode_type: 0,
            name: [0u8; 32],
        }
    }
}

#[repr(C)]
#[derive(Default)]
struct DrmModeGetConnector {
    encoders_ptr: u64,
    modes_ptr: u64,
    props_ptr: u64,
    prop_values_ptr: u64,
    count_modes: u32,
    count_props: u32,
    count_encoders: u32,
    encoder_id: u32,
    connector_id: u32,
    connector_type: u32,
    connector_type_id: u32,
    connection: u32,
    mm_width: u32,
    mm_height: u32,
    subpixel: u32,
    pad: u32,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeGetEncoder {
    encoder_id: u32,
    encoder_type: u32,
    crtc_id: u32,
    possible_crtcs: u32,
    possible_clones: u32,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeCrtc {
    set_connectors_ptr: u64,
    count_connectors: u32,
    crtc_id: u32,
    fb_id: u32,
    x: u32,
    y: u32,
    gamma_size: u32,
    mode_valid: u32,
    mode: DrmModeModeInfo,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeCreateDumb {
    height: u32,
    width: u32,
    bpp: u32,
    flags: u32,
    handle: u32,
    pitch: u32,
    size: u64,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeMapDumb {
    handle: u32,
    pad: u32,
    offset: u64,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeDestroyDumb {
    handle: u32,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeFbCmd {
    fb_id: u32,
    width: u32,
    height: u32,
    pitch: u32,
    bpp: u32,
    depth: u32,
    handle: u32,
}

#[repr(C)]
#[derive(Default)]
struct DrmModeFbDirtyCmd {
    fb_id: u32,
    flags: u32,
    color: u32,
    num_clips: u32,
    clips_ptr: u64,
}

#[derive(Debug, Clone, Copy)]
pub struct Rect {
    pub x: u32,
    pub y: u32,
    pub w: u32,
    pub h: u32,
}

impl Rect {
    pub fn contains(&self, px: i32, py: i32) -> bool {
        px >= self.x as i32
            && py >= self.y as i32
            && px < self.x.saturating_add(self.w) as i32
            && py < self.y.saturating_add(self.h) as i32
    }
}

#[derive(Debug, Clone, Copy)]
pub struct DisplayResolution {
    pub width: u32,
    pub height: u32,
    pub bpp: u32,
    pub line_length: u32,
    pub red_shift: u32,
    pub green_shift: u32,
    pub blue_shift: u32,
}

pub fn is_nvidia_present() -> bool {
    if Path::new("/sys/module/nvidia").exists()
        || Path::new("/sys/module/nvidia_drm").exists()
        || Path::new("/proc/driver/nvidia/version").exists()
    {
        return true;
    }
    if let Ok(entries) = fs::read_dir("/sys/bus/pci/devices") {
        for entry in entries.flatten() {
            if let Ok(vendor) = fs::read_to_string(entry.path().join("vendor")) {
                if vendor.trim().eq_ignore_ascii_case("0x10de") {
                    return true;
                }
            }
        }
    }
    false
}

struct FbDevBackend {
    file: File,
    map_ptr: *mut u8,
    map_len: usize,
}

impl Drop for FbDevBackend {
    fn drop(&mut self) {
        if !self.map_ptr.is_null() && self.map_len > 0 {
            unsafe {
                libc::munmap(self.map_ptr as *mut libc::c_void, self.map_len);
            }
            self.map_ptr = ptr::null_mut();
        }
    }
}

struct DrmBackend {
    file: File,
    map_ptr: *mut u8,
    map_len: usize,
    fb_id: u32,
    handle: u32,
    crtc_id: u32,
    connector_id: u32,
    saved_crtc: DrmModeCrtc,
}

impl Drop for DrmBackend {
    fn drop(&mut self) {
        let fd = self.file.as_raw_fd();
        if !self.map_ptr.is_null() && self.map_len > 0 {
            unsafe {
                libc::munmap(self.map_ptr as *mut libc::c_void, self.map_len);
            }
            self.map_ptr = ptr::null_mut();
        }
        unsafe {
            // Restore previous CRTC if it had a valid framebuffer so TTY transitions stay clean
            if self.saved_crtc.fb_id != 0 && self.saved_crtc.mode_valid != 0 {
                let mut restore = DrmModeCrtc {
                    set_connectors_ptr: (&self.connector_id as *const u32) as u64,
                    count_connectors: 1,
                    crtc_id: self.saved_crtc.crtc_id,
                    fb_id: self.saved_crtc.fb_id,
                    x: self.saved_crtc.x,
                    y: self.saved_crtc.y,
                    gamma_size: self.saved_crtc.gamma_size,
                    mode_valid: self.saved_crtc.mode_valid,
                    mode: self.saved_crtc.mode,
                };
                let _ = libc::ioctl(
                    fd,
                    drm_iowr(0xA2, std::mem::size_of::<DrmModeCrtc>()),
                    &mut restore,
                );
            }
            if self.fb_id != 0 {
                let mut fb_id = self.fb_id;
                let _ = libc::ioctl(fd, drm_iowr(0xAF, std::mem::size_of::<u32>()), &mut fb_id);
            }
            if self.handle != 0 {
                let mut destroy = DrmModeDestroyDumb { handle: self.handle };
                let _ = libc::ioctl(
                    fd,
                    drm_iowr(0xB4, std::mem::size_of::<DrmModeDestroyDumb>()),
                    &mut destroy,
                );
            }
            // Essential for NVIDIA Wayland/Xorg handoff: release DRM master cleanly
            let _ = libc::ioctl(fd, DRM_IOCTL_DROP_MASTER);
        }
    }
}

enum DisplayBackend {
    FbDev(FbDevBackend),
    Drm(DrmBackend),
}

struct FontEngine {
    regular: Option<Font>,
    cache: HashMap<(char, u16), (Metrics, Vec<u8>)>,
}

impl FontEngine {
    fn load_system() -> Self {
        let regular = Self::find_system_ttf()
            .and_then(|path| fs::read(path).ok())
            .and_then(|bytes| Font::from_bytes(bytes, FontSettings::default()).ok());
        Self {
            regular,
            cache: HashMap::with_capacity(512),
        }
    }

    fn find_system_ttf() -> Option<PathBuf> {
        const CANDIDATES: &[&str] = &[
            "/usr/share/fonts/TTF/SF-Pro-Display-Regular.otf",
            "/usr/share/fonts/opentype/SFProDisplay-Regular.otf",
            "/usr/share/fonts/truetype/inter/Inter-Regular.ttf",
            "/usr/share/fonts/TTF/Inter-Regular.ttf",
            "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
            "/usr/share/fonts/cantarell/Cantarell-Regular.otf",
            "/usr/share/fonts/noto/NotoSans-Regular.ttf",
            "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
            "/usr/share/fonts/TTF/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
            "/usr/share/fonts/liberation/LiberationSans-Regular.ttf",
            "/usr/share/fonts/truetype/ubuntu/Ubuntu-R.ttf",
            "/usr/share/fonts/gnu-free/FreeSans.ttf",
            "/usr/share/fonts/truetype/freefont/FreeSans.ttf",
        ];
        for c in CANDIDATES {
            let p = Path::new(c);
            if p.is_file() {
                return Some(p.to_path_buf());
            }
        }
        Self::scan_font_dir(Path::new("/usr/share/fonts"), 3)
    }

    fn scan_font_dir(dir: &Path, depth: u8) -> Option<PathBuf> {
        if depth == 0 {
            return None;
        }
        let entries = fs::read_dir(dir).ok()?;
        let mut subdirs = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() {
                subdirs.push(path);
                continue;
            }
            let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
            let lower = name.to_ascii_lowercase();
            if (lower.ends_with(".ttf") || lower.ends_with(".otf"))
                && !lower.contains("mono")
                && !lower.contains("emoji")
                && !lower.contains("symbol")
                && !lower.contains("bold")
                && !lower.contains("italic")
            {
                return Some(path);
            }
        }
        for sub in subdirs {
            if let Some(found) = Self::scan_font_dir(&sub, depth - 1) {
                return Some(found);
            }
        }
        None
    }

    fn measure(&mut self, text: &str, px: f32) -> f32 {
        if let Some(ref font) = self.regular {
            let mut w = 0.0f32;
            for ch in text.chars() {
                let m = font.metrics(ch, px);
                w += m.advance_width;
            }
            w
        } else {
            (text.chars().count() as f32) * (px * 0.62)
        }
    }
}

pub struct Framebuffer {
    backend: DisplayBackend,
    pub res: DisplayResolution,
    pub backend_label: String,
    pub nvidia_detected: bool,
    backbuffer: Vec<u32>,
    backdrop_cache: Vec<u32>,
    fonts: FontEngine,
}

impl Framebuffer {
    pub fn open_autodetect() -> Result<Self, std::io::Error> {
        let nvidia = is_nvidia_present();
        let force_drm = std::env::var("RIKKI_DISPLAY")
            .map(|v| v.eq_ignore_ascii_case("drm"))
            .unwrap_or(false);

        // Prefer direct DRM/KMS when forced, when /dev/fb0 is missing, or when NVIDIA DRM
        // is active without nvidia-drmfb (so we always get native monitor resolution).
        let fb0_is_nvidia_or_efi = fs::read_to_string("/sys/class/graphics/fb0/name")
            .map(|s| {
                let low = s.to_ascii_lowercase();
                low.contains("nvidia") || low.contains("simple") || low.contains("drm") || low.contains("efi")
            })
            .unwrap_or(false);

        let prefer_drm = force_drm || !Path::new("/dev/fb0").exists() || (nvidia && !fb0_is_nvidia_or_efi);

        if prefer_drm {
            if let Ok(fb) = Self::open_drm(nvidia) {
                return Ok(fb);
            }
        }

        if let Ok(fb) = Self::open_fbdev(nvidia) {
            return Ok(fb);
        }

        Self::open_drm(nvidia)
    }

    fn build_instance(
        backend: DisplayBackend,
        res: DisplayResolution,
        backend_label: String,
        nvidia_detected: bool,
    ) -> Self {
        let backdrop_cache = Self::generate_macos_backdrop(res.width, res.height);
        let backbuffer = backdrop_cache.clone();
        let fonts = FontEngine::load_system();
        Self {
            backend,
            res,
            backend_label,
            nvidia_detected,
            backbuffer,
            backdrop_cache,
            fonts,
        }
    }

    fn open_fbdev(nvidia: bool) -> Result<Self, std::io::Error> {
        let file = OpenOptions::new().read(true).write(true).open("/dev/fb0")?;
        let fd = file.as_raw_fd();
        let (res, smem_len) = Self::detect_fbdev_resolution(fd);

        let map_len = (smem_len as usize).max((res.line_length as usize).saturating_mul(res.height as usize));
        let mapped = unsafe {
            libc::mmap(
                ptr::null_mut(),
                map_len,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_SHARED,
                fd,
                0,
            )
        };
        let map_ptr = if mapped == libc::MAP_FAILED {
            ptr::null_mut()
        } else {
            mapped as *mut u8
        };

        let drv_name = fs::read_to_string("/sys/class/graphics/fb0/name")
            .map(|s| s.trim().to_string())
            .unwrap_or_else(|_| "fbdev".to_string());
        let label = if nvidia {
            format!("NVIDIA {drv_name} (mmap)")
        } else {
            format!("{drv_name} (mmap)")
        };

        Ok(Self::build_instance(
            DisplayBackend::FbDev(FbDevBackend {
                file,
                map_ptr,
                map_len: if map_ptr.is_null() { 0 } else { map_len },
            }),
            res,
            label,
            nvidia,
        ))
    }

    fn detect_fbdev_resolution(fd: i32) -> (DisplayResolution, u32) {
        let mut var_info = FbVarScreenInfo::default();
        let mut fix_info = FbFixScreenInfo::default();

        let var_ok =
            unsafe { libc::ioctl(fd, FBIOGET_VSCREENINFO as libc::Ioctl, &mut var_info) == 0 };
        let fix_ok =
            unsafe { libc::ioctl(fd, FBIOGET_FSCREENINFO as libc::Ioctl, &mut fix_info) == 0 };

        if var_ok && var_info.xres >= 640 && var_info.yres >= 480 {
            let bpp = if var_info.bits_per_pixel == 0 {
                32
            } else {
                var_info.bits_per_pixel
            };
            let bytes_per_pixel = (bpp / 8).max(2);
            let min_stride = var_info.xres.saturating_mul(bytes_per_pixel);
            let line_length = if fix_ok && fix_info.line_length >= min_stride {
                fix_info.line_length
            } else {
                min_stride
            };
            let (rs, gs, bs) = if var_info.red.length > 0 && var_info.blue.length > 0 {
                (var_info.red.offset, var_info.green.offset, var_info.blue.offset)
            } else {
                (16, 8, 0)
            };
            let smem = if fix_ok && fix_info.smem_len > 0 {
                fix_info.smem_len
            } else {
                line_length.saturating_mul(var_info.yres)
            };
            return (
                DisplayResolution {
                    width: var_info.xres,
                    height: var_info.yres,
                    bpp,
                    line_length,
                    red_shift: rs,
                    green_shift: gs,
                    blue_shift: bs,
                },
                smem,
            );
        }

        if let Ok(raw) = fs::read_to_string("/sys/class/graphics/fb0/virtual_size") {
            let parts: Vec<u32> = raw
                .trim()
                .split(',')
                .filter_map(|v| v.parse::<u32>().ok())
                .collect();
            if parts.len() == 2 && parts[0] >= 640 && parts[1] >= 480 {
                let stride = parts[0].saturating_mul(4);
                return (
                    DisplayResolution {
                        width: parts[0],
                        height: parts[1],
                        bpp: 32,
                        line_length: stride,
                        red_shift: 16,
                        green_shift: 8,
                        blue_shift: 0,
                    },
                    stride.saturating_mul(parts[1]),
                );
            }
        }

        (
            DisplayResolution {
                width: 1920,
                height: 1080,
                bpp: 32,
                line_length: 1920 * 4,
                red_shift: 16,
                green_shift: 8,
                blue_shift: 0,
            },
            1920 * 1080 * 4,
        )
    }

    fn open_drm(nvidia: bool) -> Result<Self, std::io::Error> {
        let mut last_err = std::io::Error::new(
            std::io::ErrorKind::NotFound,
            "no connected DRM/KMS display found on /dev/dri/card*",
        );

        for card_idx in 0..4u32 {
            let path = format!("/dev/dri/card{card_idx}");
            if !Path::new(&path).exists() {
                continue;
            }
            match Self::try_open_drm_card(&path, nvidia) {
                Ok(fb) => return Ok(fb),
                Err(e) => last_err = e,
            }
        }

        Err(last_err)
    }

    fn try_open_drm_card(path: &str, nvidia: bool) -> Result<Self, std::io::Error> {
        let file = OpenOptions::new().read(true).write(true).open(path)?;
        let fd = file.as_raw_fd();

        unsafe {
            let _ = libc::ioctl(fd, DRM_IOCTL_SET_MASTER);
        }

        let mut res = DrmModeCardRes::default();
        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xA0, std::mem::size_of::<DrmModeCardRes>()),
                &mut res,
            )
        } != 0
            || res.count_connectors == 0
            || res.count_crtcs == 0
        {
            return Err(std::io::Error::last_os_error());
        }

        let mut fbs = vec![0u32; res.count_fbs.max(1) as usize];
        let mut crtcs = vec![0u32; res.count_crtcs.max(1) as usize];
        let mut conns = vec![0u32; res.count_connectors.max(1) as usize];
        let mut encs = vec![0u32; res.count_encoders.max(1) as usize];

        res.fb_id_ptr = fbs.as_mut_ptr() as u64;
        res.crtc_id_ptr = crtcs.as_mut_ptr() as u64;
        res.connector_id_ptr = conns.as_mut_ptr() as u64;
        res.encoder_id_ptr = encs.as_mut_ptr() as u64;

        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xA0, std::mem::size_of::<DrmModeCardRes>()),
                &mut res,
            )
        } != 0
        {
            return Err(std::io::Error::last_os_error());
        }

        let mut chosen_conn_id = 0u32;
        let mut chosen_mode = DrmModeModeInfo::default();
        let mut chosen_crtc_id = 0u32;

        for &conn_id in conns.iter().take(res.count_connectors as usize) {
            let mut conn = DrmModeGetConnector {
                connector_id: conn_id,
                ..DrmModeGetConnector::default()
            };
            if unsafe {
                libc::ioctl(
                    fd,
                    drm_iowr(0xA7, std::mem::size_of::<DrmModeGetConnector>()),
                    &mut conn,
                )
            } != 0
            {
                continue;
            }
            if conn.connection != 1 || conn.count_modes == 0 {
                continue;
            }

            let mut modes = vec![DrmModeModeInfo::default(); conn.count_modes as usize];
            let mut c_encs = vec![0u32; conn.count_encoders.max(1) as usize];
            let mut props = vec![0u32; conn.count_props.max(1) as usize];
            let mut prop_vals = vec![0u64; conn.count_props.max(1) as usize];

            conn.modes_ptr = modes.as_mut_ptr() as u64;
            conn.encoders_ptr = c_encs.as_mut_ptr() as u64;
            conn.props_ptr = props.as_mut_ptr() as u64;
            conn.prop_values_ptr = prop_vals.as_mut_ptr() as u64;

            if unsafe {
                libc::ioctl(
                    fd,
                    drm_iowr(0xA7, std::mem::size_of::<DrmModeGetConnector>()),
                    &mut conn,
                )
            } != 0
            {
                continue;
            }

            // Pick preferred native mode (DRM_MODE_TYPE_PREFERRED = 1 << 3), else highest pixel area
            let best_mode = modes
                .iter()
                .copied()
                .find(|m| (m.mode_type & (1 << 3)) != 0)
                .or_else(|| {
                    modes
                        .iter()
                        .copied()
                        .max_by_key(|m| (m.hdisplay as u32) * (m.vdisplay as u32))
                });

            let Some(mode) = best_mode else {
                continue;
            };

            let mut crtc_id = 0u32;
            if conn.encoder_id != 0 {
                let mut enc = DrmModeGetEncoder {
                    encoder_id: conn.encoder_id,
                    ..DrmModeGetEncoder::default()
                };
                if unsafe {
                    libc::ioctl(
                        fd,
                        drm_iowr(0xA6, std::mem::size_of::<DrmModeGetEncoder>()),
                        &mut enc,
                    )
                } == 0
                {
                    if enc.crtc_id != 0 {
                        crtc_id = enc.crtc_id;
                    } else {
                        for (idx, &cid) in crtcs.iter().take(res.count_crtcs as usize).enumerate() {
                            if (enc.possible_crtcs & (1u32 << idx)) != 0 {
                                crtc_id = cid;
                                break;
                            }
                        }
                    }
                }
            }
            if crtc_id == 0 {
                for &enc_id in c_encs.iter().take(conn.count_encoders as usize) {
                    let mut enc = DrmModeGetEncoder {
                        encoder_id: enc_id,
                        ..DrmModeGetEncoder::default()
                    };
                    if unsafe {
                        libc::ioctl(
                            fd,
                            drm_iowr(0xA6, std::mem::size_of::<DrmModeGetEncoder>()),
                            &mut enc,
                        )
                    } == 0
                    {
                        for (idx, &cid) in crtcs.iter().take(res.count_crtcs as usize).enumerate() {
                            if (enc.possible_crtcs & (1u32 << idx)) != 0 {
                                crtc_id = cid;
                                break;
                            }
                        }
                    }
                    if crtc_id != 0 {
                        break;
                    }
                }
            }
            if crtc_id == 0 {
                crtc_id = crtcs[0];
            }

            chosen_conn_id = conn_id;
            chosen_mode = mode;
            chosen_crtc_id = crtc_id;
            break;
        }

        if chosen_conn_id == 0 || chosen_crtc_id == 0 || chosen_mode.hdisplay == 0 {
            return Err(std::io::Error::new(
                std::io::ErrorKind::NotFound,
                "no connected DRM connector",
            ));
        }

        let mut saved_crtc = DrmModeCrtc {
            crtc_id: chosen_crtc_id,
            ..DrmModeCrtc::default()
        };
        unsafe {
            let _ = libc::ioctl(
                fd,
                drm_iowr(0xA1, std::mem::size_of::<DrmModeCrtc>()),
                &mut saved_crtc,
            );
        }

        let mut dumb = DrmModeCreateDumb {
            width: chosen_mode.hdisplay as u32,
            height: chosen_mode.vdisplay as u32,
            bpp: 32,
            ..DrmModeCreateDumb::default()
        };
        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xB2, std::mem::size_of::<DrmModeCreateDumb>()),
                &mut dumb,
            )
        } != 0
        {
            return Err(std::io::Error::last_os_error());
        }

        let mut fb_cmd = DrmModeFbCmd {
            width: dumb.width,
            height: dumb.height,
            pitch: dumb.pitch,
            bpp: 32,
            depth: 24,
            handle: dumb.handle,
            ..DrmModeFbCmd::default()
        };
        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xAE, std::mem::size_of::<DrmModeFbCmd>()),
                &mut fb_cmd,
            )
        } != 0
        {
            return Err(std::io::Error::last_os_error());
        }

        let mut map_req = DrmModeMapDumb {
            handle: dumb.handle,
            pad: 0,
            offset: 0,
        };
        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xB3, std::mem::size_of::<DrmModeMapDumb>()),
                &mut map_req,
            )
        } != 0
        {
            return Err(std::io::Error::last_os_error());
        }

        let mapped = unsafe {
            libc::mmap(
                ptr::null_mut(),
                dumb.size as usize,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_SHARED,
                fd,
                map_req.offset as libc::off_t,
            )
        };
        if mapped == libc::MAP_FAILED {
            return Err(std::io::Error::last_os_error());
        }

        let mut set_crtc = DrmModeCrtc {
            set_connectors_ptr: (&chosen_conn_id as *const u32) as u64,
            count_connectors: 1,
            crtc_id: chosen_crtc_id,
            fb_id: fb_cmd.fb_id,
            x: 0,
            y: 0,
            gamma_size: 0,
            mode_valid: 1,
            mode: chosen_mode,
        };
        if unsafe {
            libc::ioctl(
                fd,
                drm_iowr(0xA2, std::mem::size_of::<DrmModeCrtc>()),
                &mut set_crtc,
            )
        } != 0
        {
            unsafe {
                libc::munmap(mapped, dumb.size as usize);
            }
            return Err(std::io::Error::last_os_error());
        }

        let disp_res = DisplayResolution {
            width: dumb.width,
            height: dumb.height,
            bpp: 32,
            line_length: dumb.pitch,
            red_shift: 16,
            green_shift: 8,
            blue_shift: 0,
        };

        let label = if nvidia {
            format!("NVIDIA DRM/KMS ({path})")
        } else {
            format!("DRM/KMS ({path})")
        };

        Ok(Self::build_instance(
            DisplayBackend::Drm(DrmBackend {
                file,
                map_ptr: mapped as *mut u8,
                map_len: dumb.size as usize,
                fb_id: fb_cmd.fb_id,
                handle: dumb.handle,
                crtc_id: chosen_crtc_id,
                connector_id: chosen_conn_id,
                saved_crtc,
            }),
            disp_res,
            label,
            nvidia,
        ))
    }

    pub fn ui_scale(&self) -> f32 {
        if self.res.width >= 3400 {
            1.45
        } else if self.res.width >= 2400 {
            1.2
        } else {
            1.0
        }
    }

    /// Precomputes a smooth macOS studio dark-graphite radial vignette backdrop.
    fn generate_macos_backdrop(w: u32, h: u32) -> Vec<u32> {
        let mut buf = vec![BG_DARK_GREY; (w as usize).saturating_mul(h as usize)];
        let cx = (w as f32) * 0.5;
        let cy = (h as f32) * 0.38;
        let inv_rx = 1.0 / ((w as f32) * 0.72).max(1.0);
        let inv_ry = 1.0 / ((h as f32) * 0.85).max(1.0);

        let cr = ((BG_CENTER_GLOW >> 16) & 0xFF) as f32;
        let cg = ((BG_CENTER_GLOW >> 8) & 0xFF) as f32;
        let cb = (BG_CENTER_GLOW & 0xFF) as f32;
        let er = ((BG_EDGE_DEEP >> 16) & 0xFF) as f32;
        let eg = ((BG_EDGE_DEEP >> 8) & 0xFF) as f32;
        let eb = (BG_EDGE_DEEP & 0xFF) as f32;

        for y in 0..h {
            let dy = ((y as f32) - cy) * inv_ry;
            let dy2 = dy * dy;
            let row_off = (y as usize) * (w as usize);
            for x in 0..w {
                let dx = ((x as f32) - cx) * inv_rx;
                let t = (dx * dx + dy2).sqrt().min(1.0);
                // Smoothstep falloff for silky studio lighting
                let s = t * t * (3.0 - 2.0 * t);
                let r = (cr + (er - cr) * s) as u32;
                let g = (cg + (eg - cg) * s) as u32;
                let b = (cb + (eb - cb) * s) as u32;
                buf[row_off + x as usize] = (r << 16) | (g << 8) | b;
            }
        }
        buf
    }

    pub fn clear_macos_backdrop(&mut self) {
        self.backbuffer.copy_from_slice(&self.backdrop_cache);
    }

    pub fn clear(&mut self, color: u32) {
        self.backbuffer.fill(color);
    }

    #[inline]
    fn blend_rgb(dst: u32, src: u32, alpha: u8) -> u32 {
        if alpha == 0 {
            return dst;
        }
        if alpha == 255 {
            return src;
        }
        let a = alpha as u32;
        let ia = 255 - a;
        let r = (((src >> 16) & 0xFF) * a + ((dst >> 16) & 0xFF) * ia + 127) / 255;
        let g = (((src >> 8) & 0xFF) * a + ((dst >> 8) & 0xFF) * ia + 127) / 255;
        let b = ((src & 0xFF) * a + (dst & 0xFF) * ia + 127) / 255;
        (r << 16) | (g << 8) | b
    }

    #[inline]
    pub fn blend_pixel(&mut self, x: i32, y: i32, color: u32, alpha: u8) {
        if x < 0 || y < 0 || alpha == 0 {
            return;
        }
        let ux = x as u32;
        let uy = y as u32;
        if ux < self.res.width && uy < self.res.height {
            let idx = (uy as usize) * (self.res.width as usize) + (ux as usize);
            self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, alpha);
        }
    }

    pub fn put_pixel(&mut self, x: i32, y: i32, color: u32) {
        self.blend_pixel(x, y, color, 255);
    }

    pub fn fill_rect(&mut self, r: Rect, color: u32) {
        self.fill_rect_alpha(r, color, 255);
    }

    pub fn fill_rect_alpha(&mut self, r: Rect, color: u32, alpha: u8) {
        let max_x = r.x.saturating_add(r.w).min(self.res.width);
        let max_y = r.y.saturating_add(r.h).min(self.res.height);
        if alpha == 255 {
            for row in r.y..max_y {
                let start = (row as usize) * (self.res.width as usize) + (r.x as usize);
                let end = (row as usize) * (self.res.width as usize) + (max_x as usize);
                if start <= end && end <= self.backbuffer.len() {
                    self.backbuffer[start..end].fill(color);
                }
            }
        } else {
            for row in r.y..max_y {
                let row_base = (row as usize) * (self.res.width as usize);
                for col in r.x..max_x {
                    let idx = row_base + (col as usize);
                    self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, alpha);
                }
            }
        }
    }

    /// Analytic anti-aliased signed-distance rounded rectangle.
    pub fn fill_rounded_rect(&mut self, r: Rect, radius: f32, color: u32, alpha: u8) {
        if r.w == 0 || r.h == 0 || alpha == 0 {
            return;
        }
        let rad = radius.min((r.w as f32) * 0.5).min((r.h as f32) * 0.5).max(0.0);
        let half_w = (r.w as f32) * 0.5;
        let half_h = (r.h as f32) * 0.5;
        let cx = (r.x as f32) + half_w;
        let cy = (r.y as f32) + half_h;
        let bx = (half_w - rad).max(0.0);
        let by = (half_h - rad).max(0.0);

        let x0 = r.x.saturating_sub(1);
        let y0 = r.y.saturating_sub(1);
        let x1 = r.x.saturating_add(r.w + 1).min(self.res.width);
        let y1 = r.y.saturating_add(r.h + 1).min(self.res.height);

        for py in y0..y1 {
            let fy = (py as f32) + 0.5 - cy;
            let qy = fy.abs() - by;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in x0..x1 {
                let fx = (px as f32) + 0.5 - cx;
                let qx = fx.abs() - bx;
                let outside = (qx.max(0.0).powi(2) + qy.max(0.0).powi(2)).sqrt();
                let inside = qx.max(qy).min(0.0);
                let dist = outside + inside - rad;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let a = ((alpha as f32) * cov + 0.5) as u8;
                    if a > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, a);
                    }
                }
            }
        }
    }

    /// Analytic anti-aliased rounded rectangle hairline border.
    pub fn stroke_rounded_rect(&mut self, r: Rect, radius: f32, thickness: f32, color: u32, alpha: u8) {
        if r.w == 0 || r.h == 0 || alpha == 0 {
            return;
        }
        let rad = radius.min((r.w as f32) * 0.5).min((r.h as f32) * 0.5).max(0.0);
        let half_w = (r.w as f32) * 0.5;
        let half_h = (r.h as f32) * 0.5;
        let cx = (r.x as f32) + half_w;
        let cy = (r.y as f32) + half_h;
        let bx = (half_w - rad).max(0.0);
        let by = (half_h - rad).max(0.0);
        let half_t = (thickness * 0.5).max(0.5);

        let x0 = r.x.saturating_sub(2);
        let y0 = r.y.saturating_sub(2);
        let x1 = r.x.saturating_add(r.w + 2).min(self.res.width);
        let y1 = r.y.saturating_add(r.h + 2).min(self.res.height);

        for py in y0..y1 {
            let fy = (py as f32) + 0.5 - cy;
            let qy = fy.abs() - by;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in x0..x1 {
                let fx = (px as f32) + 0.5 - cx;
                let qx = fx.abs() - bx;
                let outside = (qx.max(0.0).powi(2) + qy.max(0.0).powi(2)).sqrt();
                let inside = qx.max(qy).min(0.0);
                let dist = (outside + inside - rad).abs() - half_t;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let a = ((alpha as f32) * cov + 0.5) as u8;
                    if a > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, a);
                    }
                }
            }
        }
    }

    /// Soft macOS elevation drop shadow behind floating glass panels.
    pub fn draw_soft_shadow(&mut self, r: Rect, radius: f32, spread: u32, max_alpha: u8) {
        let steps = 4u32;
        for step in (1..=steps).rev() {
            let expand = (spread * step) / steps;
            let y_off = (expand / 2).max(1);
            let sr = Rect {
                x: r.x.saturating_sub(expand),
                y: r.y.saturating_add(y_off).saturating_sub(expand / 2),
                w: r.w.saturating_add(expand * 2),
                h: r.h.saturating_add(expand * 2),
            };
            let a = (max_alpha as u32 * (steps + 1 - step) / (steps * 2)) as u8;
            self.fill_rounded_rect(sr, radius + (expand as f32) * 0.6, 0x0005_0608, a);
        }
    }

    /// macOS smoked translucent glass surface with delicate top specular highlight & hairline border.
    pub fn draw_glass_panel(&mut self, r: Rect, radius: f32, fill: u32, fill_alpha: u8, active: bool) {
        self.draw_soft_shadow(r, radius, 12, 58);
        self.fill_rounded_rect(r, radius, fill, fill_alpha);
        // Subtle inner top specular reflection strip
        let top_h = (r.h / 3).clamp(10, 44);
        self.fill_rounded_rect(
            Rect { x: r.x + 1, y: r.y + 1, w: r.w.saturating_sub(2), h: top_h },
            (radius - 1.0).max(0.0),
            HAIRLINE_LIGHT,
            if active { 16 } else { 9 },
        );
        self.stroke_rounded_rect(
            r,
            radius,
            if active { 1.4 } else { 1.0 },
            if active { ACCENT_MAC_BLUE } else { HAIRLINE_LIGHT },
            if active { 220 } else { 32 },
        );
    }

    /// Anti-aliased filled circle.
    pub fn fill_circle(&mut self, cx: f32, cy: f32, radius: f32, color: u32, alpha: u8) {
        let x0 = (cx - radius - 1.5).max(0.0) as u32;
        let y0 = (cy - radius - 1.5).max(0.0) as u32;
        let x1 = ((cx + radius + 1.5).ceil() as u32).min(self.res.width);
        let y1 = ((cy + radius + 1.5).ceil() as u32).min(self.res.height);
        for py in y0..y1 {
            let dy = (py as f32) + 0.5 - cy;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in x0..x1 {
                let dx = (px as f32) + 0.5 - cx;
                let dist = (dx * dx + dy * dy).sqrt() - radius;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let a = ((alpha as f32) * cov + 0.5) as u8;
                    if a > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, a);
                    }
                }
            }
        }
    }

    /// Anti-aliased circle ring stroke.
    pub fn stroke_circle(&mut self, cx: f32, cy: f32, radius: f32, thickness: f32, color: u32, alpha: u8) {
        let half_t = (thickness * 0.5).max(0.5);
        let pad = radius + half_t + 1.5;
        let x0 = (cx - pad).max(0.0) as u32;
        let y0 = (cy - pad).max(0.0) as u32;
        let x1 = ((cx + pad).ceil() as u32).min(self.res.width);
        let y1 = ((cy + pad).ceil() as u32).min(self.res.height);
        for py in y0..y1 {
            let dy = (py as f32) + 0.5 - cy;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in x0..x1 {
                let dx = (px as f32) + 0.5 - cx;
                let dist = ((dx * dx + dy * dy).sqrt() - radius).abs() - half_t;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let a = ((alpha as f32) * cov + 0.5) as u8;
                    if a > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, a);
                    }
                }
            }
        }
    }

    /// Analytic anti-aliased line capsule (rounded stroke caps — zero jagged pixels).
    pub fn draw_line_aa(&mut self, x0: f32, y0: f32, x1: f32, y1: f32, thickness: f32, color: u32, alpha: u8) {
        let half_t = (thickness * 0.5).max(0.6);
        let min_x = (x0.min(x1) - half_t - 1.5).max(0.0) as u32;
        let min_y = (y0.min(y1) - half_t - 1.5).max(0.0) as u32;
        let max_x = ((x0.max(x1) + half_t + 1.5).ceil() as u32).min(self.res.width);
        let max_y = ((y0.max(y1) + half_t + 1.5).ceil() as u32).min(self.res.height);
        let vx = x1 - x0;
        let vy = y1 - y0;
        let len_sq = vx * vx + vy * vy;

        for py in min_y..max_y {
            let fy = (py as f32) + 0.5;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in min_x..max_x {
                let fx = (px as f32) + 0.5;
                let t = if len_sq > 0.0001 {
                    (((fx - x0) * vx + (fy - y0) * vy) / len_sq).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                let dx = fx - (x0 + t * vx);
                let dy = fy - (y0 + t * vy);
                let dist = (dx * dx + dy * dy).sqrt() - half_t;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let a = ((alpha as f32) * cov + 0.5) as u8;
                    if a > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], color, a);
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // Crisp Anti-Aliased Vector Icons (macOS SF Symbols style — zero pixel art)
    // -------------------------------------------------------------------------
    pub fn draw_icon_arrow_right(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let r = size * 0.36;
        let t = (size * 0.11).max(1.6);
        self.draw_line_aa(cx - r, cy, cx + r, cy, t, color, 255);
        self.draw_line_aa(cx + r * 0.15, cy - r * 0.78, cx + r, cy, t, color, 255);
        self.draw_line_aa(cx + r * 0.15, cy + r * 0.78, cx + r, cy, t, color, 255);
    }

    pub fn draw_icon_power(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let rad = size * 0.36;
        let t = (size * 0.11).max(1.6);
        let segs = 20;
        // Open ring from -60 deg to +240 deg (gap at top)
        for i in 0..segs {
            let a0 = -0.95 + (i as f32 / segs as f32) * 5.05;
            let a1 = -0.95 + ((i + 1) as f32 / segs as f32) * 5.05;
            self.draw_line_aa(
                cx + rad * a0.sin(),
                cy - rad * a0.cos(),
                cx + rad * a1.sin(),
                cy - rad * a1.cos(),
                t,
                color,
                255,
            );
        }
        self.draw_line_aa(cx, cy - rad * 1.15, cx, cy - rad * 0.05, t, color, 255);
    }

    pub fn draw_icon_restart(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let rad = size * 0.36;
        let t = (size * 0.11).max(1.6);
        let segs = 18;
        for i in 0..segs {
            let a0 = 0.55 + (i as f32 / segs as f32) * 4.85;
            let a1 = 0.55 + ((i + 1) as f32 / segs as f32) * 4.85;
            self.draw_line_aa(
                cx + rad * a0.cos(),
                cy + rad * a0.sin(),
                cx + rad * a1.cos(),
                cy + rad * a1.sin(),
                t,
                color,
                255,
            );
        }
        let tip_x = cx + rad * 0.85;
        let tip_y = cy - rad * 0.52;
        self.draw_line_aa(tip_x, tip_y, tip_x - rad * 0.48, tip_y + rad * 0.02, t, color, 255);
        self.draw_line_aa(tip_x, tip_y, tip_x + rad * 0.02, tip_y - rad * 0.48, t, color, 255);
    }

    pub fn draw_icon_drive(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let w = (size * 0.84) as u32;
        let h = (size * 0.56) as u32;
        let r = Rect {
            x: (cx - (w as f32) * 0.5) as u32,
            y: (cy - (h as f32) * 0.5) as u32,
            w,
            h,
        };
        self.stroke_rounded_rect(r, size * 0.14, 1.8, color, 235);
        self.draw_line_aa(
            r.x as f32 + 4.0,
            cy + (h as f32) * 0.16,
            (r.x + r.w) as f32 - 4.0,
            cy + (h as f32) * 0.16,
            1.4,
            color,
            165,
        );
        self.fill_circle(
            (r.x + r.w) as f32 - size * 0.16,
            cy + (h as f32) * 0.32,
            size * 0.055,
            ACCENT_MAC_BLUE,
            255,
        );
    }

    pub fn draw_icon_lock(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let bw = (size * 0.62) as u32;
        let bh = (size * 0.48) as u32;
        let body = Rect {
            x: (cx - (bw as f32) * 0.5) as u32,
            y: (cy - (bh as f32) * 0.12) as u32,
            w: bw,
            h: bh,
        };
        self.stroke_rounded_rect(body, size * 0.12, 1.8, color, 235);
        let shackle_r = size * 0.19;
        let scy = body.y as f32;
        for i in 0..12 {
            let a0 = std::f32::consts::PI + (i as f32 / 12.0) * std::f32::consts::PI;
            let a1 = std::f32::consts::PI + ((i + 1) as f32 / 12.0) * std::f32::consts::PI;
            self.draw_line_aa(
                cx + shackle_r * a0.cos(),
                scy + shackle_r * a0.sin(),
                cx + shackle_r * a1.cos(),
                scy + shackle_r * a1.sin(),
                1.8,
                color,
                235,
            );
        }
        self.fill_circle(cx, (body.y as f32) + (bh as f32) * 0.5, size * 0.06, color, 235);
    }

    pub fn draw_icon_layers(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let rx = size * 0.36;
        let ry = size * 0.14;
        let y_top = cy - size * 0.12;
        let t = 1.8;
        self.draw_line_aa(cx, y_top - ry, cx + rx, y_top, t, color, 240);
        self.draw_line_aa(cx + rx, y_top, cx, y_top + ry, t, color, 240);
        self.draw_line_aa(cx, y_top + ry, cx - rx, y_top, t, color, 240);
        self.draw_line_aa(cx - rx, y_top, cx, y_top - ry, t, color, 240);

        let y_mid = cy + size * 0.06;
        self.draw_line_aa(cx - rx, y_mid, cx, y_mid + ry, t, color, 190);
        self.draw_line_aa(cx, y_mid + ry, cx + rx, y_mid, t, color, 190);

        let y_bot = cy + size * 0.22;
        self.draw_line_aa(cx - rx, y_bot, cx, y_bot + ry, t, color, 145);
        self.draw_line_aa(cx, y_bot + ry, cx + rx, y_bot, t, color, 145);
    }

    pub fn draw_icon_terminal(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let w = (size * 0.78) as u32;
        let h = (size * 0.62) as u32;
        let r = Rect {
            x: (cx - (w as f32) * 0.5) as u32,
            y: (cy - (h as f32) * 0.5) as u32,
            w,
            h,
        };
        self.stroke_rounded_rect(r, size * 0.14, 1.8, color, 235);
        let lx = (r.x as f32) + size * 0.18;
        self.draw_line_aa(lx, cy - size * 0.10, lx + size * 0.12, cy, 1.8, color, 240);
        self.draw_line_aa(lx + size * 0.12, cy, lx, cy + size * 0.10, 1.8, color, 240);
        self.draw_line_aa(lx + size * 0.18, cy + size * 0.10, lx + size * 0.36, cy + size * 0.10, 1.8, color, 240);
    }

    /// Minimalist geometric Rikki emblem rendered with silky anti-aliased strokes (macOS boot style).
    pub fn draw_rikki_emblem(&mut self, cx: f32, cy: f32, size: f32, color: u32) {
        let s = size * 0.5;
        let t = (size * 0.095).max(3.2);
        // Subtle outer soft halo
        self.fill_circle(cx, cy, size * 0.62, color, 12);
        // Refined geometric 'R' monogram
        let left = cx - s * 0.42;
        let top = cy - s * 0.62;
        let mid = cy + s * 0.02;
        let bot = cy + s * 0.62;
        let bowl_r = (mid - top) * 0.5;
        let bowl_cx = left + s * 0.42;
        let bowl_cy = (top + mid) * 0.5;

        // Vertical stem
        self.draw_line_aa(left, top, left, bot, t, color, 255);
        // Top and middle bars
        self.draw_line_aa(left, top, bowl_cx, top, t, color, 255);
        self.draw_line_aa(left, mid, bowl_cx, mid, t, color, 255);
        // Smooth semicircular bowl
        for i in 0..16 {
            let a0 = -std::f32::consts::FRAC_PI_2 + (i as f32 / 16.0) * std::f32::consts::PI;
            let a1 = -std::f32::consts::FRAC_PI_2 + ((i + 1) as f32 / 16.0) * std::f32::consts::PI;
            self.draw_line_aa(
                bowl_cx + bowl_r * a0.cos(),
                bowl_cy + bowl_r * a0.sin(),
                bowl_cx + bowl_r * a1.cos(),
                bowl_cy + bowl_r * a1.sin(),
                t,
                color,
                255,
            );
        }
        // Diagonal leg
        self.draw_line_aa(bowl_cx - s * 0.05, mid, cx + s * 0.48, bot, t, color, 255);
    }

    /// Anti-aliased macOS-style capsule progress bar (thin, smooth rounded ends).
    pub fn draw_macos_progress_bar(&mut self, x: u32, y: u32, w: u32, h: u32, progress: f32) {
        let rad = (h as f32) * 0.5;
        self.fill_rounded_rect(Rect { x, y, w, h }, rad, HAIRLINE_LIGHT, 38);
        let fill_w = (((w as f32) * progress.clamp(0.0, 1.0)) as u32).max(if progress > 0.0 { h } else { 0 });
        if fill_w > 0 {
            self.fill_rounded_rect(Rect { x, y, w: fill_w.min(w), h }, rad, TEXT_LIGHT, 245);
        }
    }

    // -------------------------------------------------------------------------
    // TrueType Anti-Aliased Typography (with smooth SDF vector fallback)
    // -------------------------------------------------------------------------
    pub fn measure_text_px(&mut self, text: &str, px: f32) -> f32 {
        self.fonts.measure(text, px)
    }

    pub fn draw_text_px(&mut self, x: f32, y: f32, text: &str, px: f32, color: u32) {
        let px_key = (px.clamp(8.0, 140.0) * 2.0) as u16;
        if self.fonts.regular.is_some() {
            let mut pen_x = x;
            let baseline = y + px * 0.82;
            for ch in text.chars() {
                if !self.fonts.cache.contains_key(&(ch, px_key)) {
                    if let Some(ref font) = self.fonts.regular {
                        let (m, bmp) = font.rasterize(ch, px);
                        self.fonts.cache.insert((ch, px_key), (m, bmp));
                    }
                }
                if let Some((metrics, bitmap)) = self.fonts.cache.get(&(ch, px_key)) {
                    let gx0 = (pen_x + metrics.xmin as f32).round() as i32;
                    let gy0 = (baseline - metrics.height as f32 - metrics.ymin as f32).round() as i32;
                    let mw = metrics.width;
                    let mh = metrics.height;
                    for row in 0..mh {
                        let py = gy0 + row as i32;
                        if py < 0 || py >= self.res.height as i32 {
                            continue;
                        }
                        let row_base = (py as usize) * (self.res.width as usize);
                        let src_row = row * mw;
                        for col in 0..mw {
                            let cov = bitmap[src_row + col];
                            if cov == 0 {
                                continue;
                            }
                            let px_i = gx0 + col as i32;
                            if px_i >= 0 && px_i < self.res.width as i32 {
                                let idx = row_base + (px_i as usize);
                                self.backbuffer[idx] =
                                    Self::blend_rgb(self.backbuffer[idx], color, cov);
                            }
                        }
                    }
                    pen_x += metrics.advance_width;
                }
            }
            return;
        }

        // Smooth anti-aliased vector stroke fallback when no .ttf/.otf exists on disk
        let mut pen_x = x;
        let adv = px * 0.62;
        let stroke = (px * 0.105).max(1.3);
        for ch in text.chars() {
            self.draw_vector_char(pen_x, y, ch, px, stroke, color);
            pen_x += adv;
        }
    }

    pub fn draw_text_centered_px(&mut self, center_x: f32, y: f32, text: &str, px: f32, color: u32) {
        let w = self.measure_text_px(text, px);
        self.draw_text_px(center_x - w * 0.5, y, text, px, color);
    }

    /// Compatibility wrapper mapping legacy scale (1..4) onto crisp anti-aliased pixel sizes.
    pub fn draw_text(&mut self, x: u32, y: u32, text: &str, scale: u32, color: u32) {
        let px = match scale {
            0 | 1 => 13.0,
            2 => 18.0,
            3 => 26.0,
            _ => 38.0,
        };
        self.draw_text_px(x as f32, y as f32, text, px, color);
    }

    fn draw_vector_char(&mut self, x: f32, y: f32, ch: char, px: f32, stroke: f32, color: u32) {
        let segs = vector_glyph_segments(ch);
        let w = px * 0.48;
        let h = px * 0.80;
        let y0 = y + px * 0.12;
        for &(ax, ay, bx, by) in segs {
            self.draw_line_aa(
                x + ax * w,
                y0 + ay * h,
                x + bx * w,
                y0 + by * h,
                stroke,
                color,
                255,
            );
        }
    }

    /// Smooth anti-aliased macOS pointer cursor (analytic triangle SDF with drop shadow + white stroke).
    pub fn draw_cursor(&mut self, x: i32, y: i32) {
        let fx0 = x as f32;
        let fy0 = y as f32;
        // Pointer vertices: tip (0,0), bottom-left (0,17), inner notch (5,13), right wing (12,12)
        let poly: [(f32, f32); 4] = [
            (fx0, fy0),
            (fx0, fy0 + 17.5),
            (fx0 + 5.2, fy0 + 13.2),
            (fx0 + 12.4, fy0 + 12.2),
        ];

        let min_x = (x - 3).max(0) as u32;
        let min_y = (y - 3).max(0) as u32;
        let max_x = ((x + 18) as u32).min(self.res.width);
        let max_y = ((y + 23) as u32).min(self.res.height);

        for py in min_y..max_y {
            let fy = (py as f32) + 0.5;
            let row_base = (py as usize) * (self.res.width as usize);
            for px in min_x..max_x {
                let fx = (px as f32) + 0.5;
                // Soft shadow slightly offset
                let d_shadow = poly_sdf(fx - 1.5, fy - 2.0, &poly);
                if d_shadow < 3.0 {
                    let sa = ((1.0 - (d_shadow.max(0.0) / 3.0)) * 75.0) as u8;
                    if sa > 0 {
                        let idx = row_base + (px as usize);
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], 0x0000_0000, sa);
                    }
                }
                let d = poly_sdf(fx, fy, &poly);
                if d < 1.8 {
                    let idx = row_base + (px as usize);
                    if d <= 0.0 {
                        let cov = (0.5 - d).clamp(0.0, 1.0);
                        let a = (cov * 255.0) as u8;
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], CURSOR_FILL, a);
                    }
                    // Crisp white outer rim
                    let edge_d = (d - 0.55).abs() - 0.65;
                    let edge_cov = (0.5 - edge_d).clamp(0.0, 1.0);
                    if edge_cov > 0.0 {
                        let a = (edge_cov * 255.0) as u8;
                        self.backbuffer[idx] = Self::blend_rgb(self.backbuffer[idx], CURSOR_STROKE, a);
                    }
                }
            }
        }
    }

    #[inline]
    fn encode_pixel_32(&self, px: u32) -> u32 {
        if self.res.red_shift == 16 && self.res.green_shift == 8 && self.res.blue_shift == 0 {
            return px;
        }
        let r = (px >> 16) & 0xFF;
        let g = (px >> 8) & 0xFF;
        let b = px & 0xFF;
        (r << self.res.red_shift) | (g << self.res.green_shift) | (b << self.res.blue_shift)
    }

    fn blit_to_slice(&self, dst: &mut [u8]) {
        let w = self.res.width as usize;
        let h = self.res.height as usize;
        let stride = self.res.line_length as usize;
        let standard_xrgb = self.res.bpp == 32
            && self.res.red_shift == 16
            && self.res.green_shift == 8
            && self.res.blue_shift == 0;

        if standard_xrgb && stride == w * 4 {
            let src_bytes = unsafe {
                std::slice::from_raw_parts(
                    self.backbuffer.as_ptr() as *const u8,
                    self.backbuffer.len() * std::mem::size_of::<u32>(),
                )
            };
            let n = src_bytes.len().min(dst.len());
            dst[..n].copy_from_slice(&src_bytes[..n]);
            return;
        }

        for row in 0..h {
            let row_off = row * stride;
            if row_off >= dst.len() {
                break;
            }
            if standard_xrgb {
                let row_bytes = w * 4;
                if row_off + row_bytes <= dst.len() {
                    let src_row = unsafe {
                        std::slice::from_raw_parts(
                            self.backbuffer[row * w..].as_ptr() as *const u8,
                            row_bytes,
                        )
                    };
                    dst[row_off..row_off + row_bytes].copy_from_slice(src_row);
                    continue;
                }
            }
            for col in 0..w {
                let px = self.backbuffer[row * w + col];
                let r = ((px >> 16) & 0xFF) as u8;
                let g = ((px >> 8) & 0xFF) as u8;
                let b = (px & 0xFF) as u8;
                match self.res.bpp {
                    16 => {
                        let off = row_off + col * 2;
                        if off + 1 < dst.len() {
                            let rgb565: u16 = (((r as u16) >> 3) << 11)
                                | (((g as u16) >> 2) << 5)
                                | ((b as u16) >> 3);
                            let le = rgb565.to_le_bytes();
                            dst[off] = le[0];
                            dst[off + 1] = le[1];
                        }
                    }
                    24 => {
                        let off = row_off + col * 3;
                        if off + 2 < dst.len() {
                            dst[off] = b;
                            dst[off + 1] = g;
                            dst[off + 2] = r;
                        }
                    }
                    _ => {
                        let off = row_off + col * 4;
                        if off + 3 < dst.len() {
                            let encoded = self.encode_pixel_32(px).to_le_bytes();
                            dst[off..off + 4].copy_from_slice(&encoded);
                        }
                    }
                }
            }
        }
    }

    pub fn flush(&mut self) {
        match &mut self.backend {
            DisplayBackend::Drm(drm) => {
                if !drm.map_ptr.is_null() && drm.map_len > 0 {
                    let dst = unsafe { std::slice::from_raw_parts_mut(drm.map_ptr, drm.map_len) };
                    self.blit_to_slice(dst);
                    // Notify NVIDIA DRM/KMS & virtual GPUs of full-frame update
                    let mut dirty = DrmModeFbDirtyCmd {
                        fb_id: drm.fb_id,
                        flags: 0,
                        color: 0,
                        num_clips: 0,
                        clips_ptr: 0,
                    };
                    unsafe {
                        let _ = libc::ioctl(
                            drm.file.as_raw_fd(),
                            drm_iowr(0xB1, std::mem::size_of::<DrmModeFbDirtyCmd>()),
                            &mut dirty,
                        );
                    }
                }
            }
            DisplayBackend::FbDev(fbdev) => {
                if !fbdev.map_ptr.is_null() && fbdev.map_len > 0 {
                    let dst = unsafe { std::slice::from_raw_parts_mut(fbdev.map_ptr, fbdev.map_len) };
                    self.blit_to_slice(dst);
                } else {
                    let total = (self.res.line_length as usize).saturating_mul(self.res.height as usize);
                    let mut tmp = vec![0u8; total];
                    self.blit_to_slice(&mut tmp);
                    let _ = fbdev.file.seek(SeekFrom::Start(0));
                    let _ = fbdev.file.write_all(&tmp);
                }
            }
        }
    }
}

fn poly_sdf(px: f32, py: f32, pts: &[(f32, f32); 4]) -> f32 {
    let mut min_d2 = f32::MAX;
    let mut inside = false;
    let n = pts.len();
    for i in 0..n {
        let (ax, ay) = pts[i];
        let (bx, by) = pts[(i + 1) % n];
        let vx = bx - ax;
        let vy = by - ay;
        let len_sq = vx * vx + vy * vy;
        let t = if len_sq > 0.0001 {
            (((px - ax) * vx + (py - ay) * vy) / len_sq).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let dx = px - (ax + t * vx);
        let dy = py - (ay + t * vy);
        min_d2 = min_d2.min(dx * dx + dy * dy);
        if ((ay > py) != (by > py)) && (px < (bx - ax) * (py - ay) / (by - ay + 1e-6) + ax) {
            inside = !inside;
        }
    }
    let d = min_d2.sqrt();
    if inside { -d } else { d }
}

/// Smooth vector stroke fallback (normalized 0..1 coordinates) used ONLY when no system TrueType font exists.
fn vector_glyph_segments(ch: char) -> &'static [(f32, f32, f32, f32)] {
    match ch.to_ascii_uppercase() {
        'A' => &[(0.0, 1.0, 0.5, 0.0), (0.5, 0.0, 1.0, 1.0), (0.2, 0.65, 0.8, 0.65)],
        'B' => &[(0.0, 0.0, 0.0, 1.0), (0.0, 0.0, 0.72, 0.0), (0.72, 0.0, 0.9, 0.22), (0.9, 0.22, 0.72, 0.48), (0.0, 0.48, 0.78, 0.48), (0.78, 0.48, 0.95, 0.74), (0.95, 0.74, 0.75, 1.0), (0.75, 1.0, 0.0, 1.0)],
        'C' => &[(0.95, 0.2, 0.7, 0.0), (0.7, 0.0, 0.3, 0.0), (0.3, 0.0, 0.05, 0.25), (0.05, 0.25, 0.05, 0.75), (0.05, 0.75, 0.3, 1.0), (0.3, 1.0, 0.7, 1.0), (0.7, 1.0, 0.95, 0.8)],
        'D' => &[(0.05, 0.0, 0.05, 1.0), (0.05, 0.0, 0.65, 0.0), (0.65, 0.0, 0.95, 0.3), (0.95, 0.3, 0.95, 0.7), (0.95, 0.7, 0.65, 1.0), (0.65, 1.0, 0.05, 1.0)],
        'E' => &[(0.9, 0.0, 0.05, 0.0), (0.05, 0.0, 0.05, 1.0), (0.05, 0.5, 0.75, 0.5), (0.05, 1.0, 0.9, 1.0)],
        'F' => &[(0.9, 0.0, 0.05, 0.0), (0.05, 0.0, 0.05, 1.0), (0.05, 0.5, 0.75, 0.5)],
        'G' => &[(0.92, 0.18, 0.65, 0.0), (0.65, 0.0, 0.28, 0.0), (0.28, 0.0, 0.05, 0.28), (0.05, 0.28, 0.05, 0.74), (0.05, 0.74, 0.3, 1.0), (0.3, 1.0, 0.8, 1.0), (0.8, 1.0, 0.95, 0.72), (0.95, 0.72, 0.95, 0.54), (0.55, 0.54, 0.95, 0.54)],
        'H' => &[(0.05, 0.0, 0.05, 1.0), (0.95, 0.0, 0.95, 1.0), (0.05, 0.5, 0.95, 0.5)],
        'I' => &[(0.5, 0.0, 0.5, 1.0), (0.25, 0.0, 0.75, 0.0), (0.25, 1.0, 0.75, 1.0)],
        'J' => &[(0.8, 0.0, 0.8, 0.75), (0.8, 0.75, 0.55, 1.0), (0.55, 1.0, 0.25, 1.0), (0.25, 1.0, 0.08, 0.82)],
        'K' => &[(0.08, 0.0, 0.08, 1.0), (0.92, 0.0, 0.08, 0.54), (0.35, 0.4, 0.95, 1.0)],
        'L' => &[(0.1, 0.0, 0.1, 1.0), (0.1, 1.0, 0.9, 1.0)],
        'M' => &[(0.05, 1.0, 0.05, 0.0), (0.05, 0.0, 0.5, 0.55), (0.5, 0.55, 0.95, 0.0), (0.95, 0.0, 0.95, 1.0)],
        'N' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.92, 1.0), (0.92, 1.0, 0.92, 0.0)],
        'O' => &[(0.3, 0.0, 0.7, 0.0), (0.7, 0.0, 0.95, 0.25), (0.95, 0.25, 0.95, 0.75), (0.95, 0.75, 0.7, 1.0), (0.7, 1.0, 0.3, 1.0), (0.3, 1.0, 0.05, 0.75), (0.05, 0.75, 0.05, 0.25), (0.05, 0.25, 0.3, 0.0)],
        'P' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.7, 0.0), (0.7, 0.0, 0.92, 0.24), (0.92, 0.24, 0.7, 0.52), (0.7, 0.52, 0.08, 0.52)],
        'Q' => &[(0.3, 0.0, 0.7, 0.0), (0.7, 0.0, 0.95, 0.25), (0.95, 0.25, 0.95, 0.75), (0.95, 0.75, 0.7, 1.0), (0.7, 1.0, 0.3, 1.0), (0.3, 1.0, 0.05, 0.75), (0.05, 0.75, 0.05, 0.25), (0.05, 0.25, 0.3, 0.0), (0.62, 0.72, 0.98, 1.02)],
        'R' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.68, 0.0), (0.68, 0.0, 0.92, 0.24), (0.92, 0.24, 0.68, 0.52), (0.68, 0.52, 0.08, 0.52), (0.55, 0.52, 0.94, 1.0)],
        'S' => &[(0.9, 0.18, 0.68, 0.0), (0.68, 0.0, 0.28, 0.0), (0.28, 0.0, 0.08, 0.2), (0.08, 0.2, 0.25, 0.44), (0.25, 0.44, 0.78, 0.56), (0.78, 0.56, 0.92, 0.8), (0.92, 0.8, 0.7, 1.0), (0.7, 1.0, 0.28, 1.0), (0.28, 1.0, 0.08, 0.82)],
        'T' => &[(0.0, 0.0, 1.0, 0.0), (0.5, 0.0, 0.5, 1.0)],
        'U' => &[(0.08, 0.0, 0.08, 0.75), (0.08, 0.75, 0.32, 1.0), (0.32, 1.0, 0.68, 1.0), (0.68, 1.0, 0.92, 0.75), (0.92, 0.75, 0.92, 0.0)],
        'V' => &[(0.05, 0.0, 0.5, 1.0), (0.5, 1.0, 0.95, 0.0)],
        'W' => &[(0.02, 0.0, 0.25, 1.0), (0.25, 1.0, 0.5, 0.42), (0.5, 0.42, 0.75, 1.0), (0.75, 1.0, 0.98, 0.0)],
        'X' => &[(0.08, 0.0, 0.92, 1.0), (0.92, 0.0, 0.08, 1.0)],
        'Y' => &[(0.08, 0.0, 0.5, 0.5), (0.92, 0.0, 0.5, 0.5), (0.5, 0.5, 0.5, 1.0)],
        'Z' => &[(0.08, 0.0, 0.92, 0.0), (0.92, 0.0, 0.08, 1.0), (0.08, 1.0, 0.92, 1.0)],
        '0' => &[(0.3, 0.0, 0.7, 0.0), (0.7, 0.0, 0.92, 0.25), (0.92, 0.25, 0.92, 0.75), (0.92, 0.75, 0.7, 1.0), (0.7, 1.0, 0.3, 1.0), (0.3, 1.0, 0.08, 0.75), (0.08, 0.75, 0.08, 0.25), (0.08, 0.25, 0.3, 0.0), (0.22, 0.78, 0.78, 0.22)],
        '1' => &[(0.28, 0.2, 0.52, 0.0), (0.52, 0.0, 0.52, 1.0), (0.24, 1.0, 0.8, 1.0)],
        '2' => &[(0.1, 0.24, 0.34, 0.0), (0.34, 0.0, 0.72, 0.0), (0.72, 0.0, 0.92, 0.24), (0.92, 0.24, 0.1, 1.0), (0.1, 1.0, 0.92, 1.0)],
        '3' => &[(0.12, 0.14, 0.38, 0.0), (0.38, 0.0, 0.74, 0.0), (0.74, 0.0, 0.92, 0.22), (0.92, 0.22, 0.68, 0.48), (0.4, 0.48, 0.68, 0.48), (0.68, 0.48, 0.94, 0.74), (0.94, 0.74, 0.72, 1.0), (0.72, 1.0, 0.3, 1.0), (0.3, 1.0, 0.1, 0.84)],
        '4' => &[(0.74, 1.0, 0.74, 0.0), (0.74, 0.0, 0.08, 0.66), (0.08, 0.66, 0.95, 0.66)],
        '5' => &[(0.88, 0.0, 0.14, 0.0), (0.14, 0.0, 0.12, 0.44), (0.12, 0.44, 0.7, 0.44), (0.7, 0.44, 0.92, 0.68), (0.92, 0.68, 0.7, 1.0), (0.7, 1.0, 0.26, 1.0), (0.26, 1.0, 0.1, 0.85)],
        '6' => &[(0.85, 0.12, 0.62, 0.0), (0.62, 0.0, 0.28, 0.0), (0.28, 0.0, 0.08, 0.32), (0.08, 0.32, 0.08, 0.78), (0.08, 0.78, 0.32, 1.0), (0.32, 1.0, 0.72, 1.0), (0.72, 1.0, 0.92, 0.74), (0.92, 0.74, 0.72, 0.48), (0.72, 0.48, 0.08, 0.48)],
        '7' => &[(0.08, 0.0, 0.92, 0.0), (0.92, 0.0, 0.38, 1.0)],
        '8' => &[(0.3, 0.0, 0.7, 0.0), (0.7, 0.0, 0.9, 0.22), (0.9, 0.22, 0.7, 0.48), (0.7, 0.48, 0.3, 0.48), (0.3, 0.48, 0.1, 0.22), (0.1, 0.22, 0.3, 0.0), (0.7, 0.48, 0.92, 0.74), (0.92, 0.74, 0.7, 1.0), (0.7, 1.0, 0.3, 1.0), (0.3, 1.0, 0.08, 0.74), (0.08, 0.74, 0.3, 0.48)],
        '9' => &[(0.15, 0.88, 0.38, 1.0), (0.38, 1.0, 0.72, 1.0), (0.72, 1.0, 0.92, 0.68), (0.92, 0.68, 0.92, 0.24), (0.92, 0.24, 0.7, 0.0), (0.7, 0.0, 0.3, 0.0), (0.3, 0.0, 0.1, 0.24), (0.1, 0.24, 0.3, 0.5), (0.3, 0.5, 0.92, 0.5)],
        '.' => &[(0.48, 0.92, 0.52, 0.96)],
        ':' => &[(0.48, 0.3, 0.52, 0.34), (0.48, 0.74, 0.52, 0.78)],
        '-' => &[(0.18, 0.52, 0.82, 0.52)],
        '+' => &[(0.18, 0.52, 0.82, 0.52), (0.5, 0.22, 0.5, 0.82)],
        '/' => &[(0.82, 0.06, 0.18, 0.94)],
        '%' => &[(0.82, 0.06, 0.18, 0.94), (0.22, 0.18, 0.26, 0.22), (0.74, 0.78, 0.78, 0.82)],
        '(' => &[(0.7, 0.0, 0.38, 0.25), (0.38, 0.25, 0.38, 0.75), (0.38, 0.75, 0.7, 1.0)],
        ')' => &[(0.3, 0.0, 0.62, 0.25), (0.62, 0.25, 0.62, 0.75), (0.62, 0.75, 0.3, 1.0)],
        '_' => &[(0.1, 0.98, 0.9, 0.98)],
        '*' | '•' => &[(0.45, 0.48, 0.55, 0.52), (0.55, 0.48, 0.45, 0.52)],
        '·' => &[(0.48, 0.5, 0.52, 0.5)],
        _ => &[],
    }
}
RIKKI_FILE_EOF_2

cat <<'RIKKI_FILE_EOF_3' > "$OUT_DIR/src/mouse.rs"
use std::fs::{File, OpenOptions};
use std::io::Read;
use std::os::unix::io::AsRawFd;
use std::time::{Duration, Instant};

#[derive(Debug, Default, Clone, Copy)]
pub struct MouseFrame {
    pub x: i32,
    pub y: i32,
    pub moved: bool,
    pub left_down: bool,
    pub left_clicked: bool,
    pub double_clicked: bool,
    #[allow(dead_code)]
    pub right_clicked: bool,
}

/// Non-blocking Linux /dev/input/mice reader (PS/2 multiplexed USB mice, touchpads, QEMU pointers).
pub struct MouseInput {
    file: Option<File>,
    pub x: i32,
    pub y: i32,
    max_w: i32,
    max_h: i32,
    prev_left: bool,
    prev_right: bool,
    last_click_at: Option<Instant>,
    last_click_pos: (i32, i32),
}

impl MouseInput {
    pub fn open(width: u32, height: u32) -> Self {
        let file = OpenOptions::new().read(true).open("/dev/input/mice").ok();
        if let Some(ref f) = file {
            let fd = f.as_raw_fd();
            unsafe {
                let flags = libc::fcntl(fd, libc::F_GETFL);
                if flags >= 0 {
                    libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK);
                }
            }
        }
        Self {
            file,
            x: (width as i32) / 2,
            y: (height as i32) / 2,
            max_w: (width as i32).max(1),
            max_h: (height as i32).max(1),
            prev_left: false,
            prev_right: false,
            last_click_at: None,
            last_click_pos: (0, 0),
        }
    }

    #[allow(dead_code)]
    pub fn raw_fd(&self) -> Option<i32> {
        self.file.as_ref().map(|f| f.as_raw_fd())
    }

    pub fn poll(&mut self) -> MouseFrame {
        let mut frame = MouseFrame {
            x: self.x,
            y: self.y,
            left_down: self.prev_left,
            ..MouseFrame::default()
        };

        let Some(ref mut file) = self.file else {
            return frame;
        };

        let mut buf = [0u8; 96];
        loop {
            match file.read(&mut buf) {
                Ok(n) if n >= 3 => {
                    let mut i = 0;
                    while i + 2 < n {
                        let b0 = buf[i];
                        let dx = buf[i + 1] as i8 as i32;
                        let dy = -(buf[i + 2] as i8 as i32);
                        i += 3;

                        if dx != 0 || dy != 0 {
                            self.x = (self.x + dx).clamp(0, self.max_w - 1);
                            self.y = (self.y + dy).clamp(0, self.max_h - 1);
                            frame.moved = true;
                        }

                        let left = (b0 & 0x01) != 0;
                        let right = (b0 & 0x02) != 0;

                        if left && !self.prev_left {
                            frame.left_clicked = true;
                            let now = Instant::now();
                            if let Some(prev_at) = self.last_click_at {
                                let dist_x = (self.x - self.last_click_pos.0).abs();
                                let dist_y = (self.y - self.last_click_pos.1).abs();
                                if now.duration_since(prev_at) <= Duration::from_millis(380)
                                    && dist_x <= 14
                                    && dist_y <= 14
                                {
                                    frame.double_clicked = true;
                                }
                            }
                            self.last_click_at = Some(now);
                            self.last_click_pos = (self.x, self.y);
                        }
                        if right && !self.prev_right {
                            frame.right_clicked = true;
                        }

                        self.prev_left = left;
                        self.prev_right = right;
                        frame.left_down = left;
                    }
                }
                _ => break,
            }
        }

        frame.x = self.x;
        frame.y = self.y;
        frame
    }
}

/// RAII guard that enables non-canonical no-echo raw TTY mode and restores it on exit.
#[allow(dead_code)]
pub struct RawTermGuard {
    fd: i32,
    original: Option<libc::termios>,
}

#[allow(dead_code)]
impl RawTermGuard {
    pub fn enter(fd: i32) -> Self {
        unsafe {
            if libc::isatty(fd) != 1 {
                return Self { fd, original: None };
            }
            let mut orig: libc::termios = std::mem::zeroed();
            if libc::tcgetattr(fd, &mut orig) != 0 {
                return Self { fd, original: None };
            }
            let mut raw = orig;
            raw.c_lflag &= !(libc::ICANON | libc::ECHO);
            raw.c_cc[libc::VMIN] = 0;
            raw.c_cc[libc::VTIME] = 0;
            let _ = libc::tcsetattr(fd, libc::TCSANOW, &raw);
            Self {
                fd,
                original: Some(orig),
            }
        }
    }
}

impl Drop for RawTermGuard {
    fn drop(&mut self) {
        if let Some(ref orig) = self.original {
            unsafe {
                let _ = libc::tcsetattr(self.fd, libc::TCSANOW, orig);
            }
        }
    }
}
RIKKI_FILE_EOF_3

cat <<'RIKKI_FILE_EOF_4' > "$OUT_DIR/src/uefi_app.rs"
#![allow(dead_code)]

use core::ffi::c_void;
use core::panic::PanicInfo;
use core::ptr;

const EFI_SUCCESS: usize = 0;

const BG_CENTER: u32 = 0x0026_2933;
const BG_EDGE: u32 = 0x0011_1318;
const GLASS_FILL: u32 = 0x002B_2F39;
const GLASS_HOVER: u32 = 0x0037_3C49;
const ACCENT_BLUE: u32 = 0x000A_84FF;
const ACCENT_BLUE_HOVER: u32 = 0x0033_99FF;
const TEXT_LIGHT: u32 = 0x00F5_F7FA;
const TEXT_MUTED: u32 = 0x008A_93A2;
const CURSOR_FILL: u32 = 0x0016_181D;
const CURSOR_STROKE: u32 = 0x00FF_FFFF;

#[repr(C)]
#[derive(Clone, Copy)]
struct EfiGuid {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [u8; 8],
}

const GOP_GUID: EfiGuid = EfiGuid {
    data1: 0x9042_a9de,
    data2: 0x23dc,
    data3: 0x4a38,
    data4: [0x96, 0xfb, 0x7a, 0xde, 0xd0, 0x80, 0x51, 0x6a],
};

const SIMPLE_POINTER_GUID: EfiGuid = EfiGuid {
    data1: 0x3187_8c87,
    data2: 0x0b75,
    data3: 0x11d5,
    data4: [0x9a, 0x4f, 0x00, 0x90, 0x27, 0x3f, 0xc1, 0x4d],
};

#[repr(C)]
struct EfiTableHeader {
    signature: u64,
    revision: u32,
    header_size: u32,
    crc32: u32,
    reserved: u32,
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct EfiInputKey {
    scan_code: u16,
    unicode_char: u16,
}

#[repr(C)]
struct EfiSimpleTextInputProtocol {
    reset: extern "efiapi" fn(*mut Self, u8) -> usize,
    read_key_stroke: extern "efiapi" fn(*mut Self, *mut EfiInputKey) -> usize,
    wait_for_key: *mut c_void,
}

#[repr(C)]
struct EfiRuntimeServices {
    hdr: EfiTableHeader,
    _pad: [*const c_void; 10],
    reset_system: extern "efiapi" fn(u32, usize, usize, *const c_void) -> !,
}

#[repr(C)]
struct EfiBootServices {
    hdr: EfiTableHeader,
    _pad0: [*const c_void; 28],
    stall: extern "efiapi" fn(usize) -> usize,
    set_watchdog_timer: extern "efiapi" fn(usize, u64, usize, *const u16) -> usize,
    _pad1: [*const c_void; 7],
    locate_protocol: extern "efiapi" fn(*const EfiGuid, *mut c_void, *mut *mut c_void) -> usize,
}

#[repr(C)]
struct EfiSystemTable {
    hdr: EfiTableHeader,
    firmware_vendor: *const u16,
    firmware_revision: u32,
    console_in_handle: *mut c_void,
    con_in: *mut EfiSimpleTextInputProtocol,
    console_out_handle: *mut c_void,
    con_out: *mut c_void,
    standard_error_handle: *mut c_void,
    std_err: *mut c_void,
    runtime_services: *mut EfiRuntimeServices,
    boot_services: *mut EfiBootServices,
}

#[repr(C)]
struct EfiGraphicsOutputModeInformation {
    version: u32,
    horizontal_resolution: u32,
    vertical_resolution: u32,
    pixel_format: u32,
    pixel_information: [u32; 4],
    pixels_per_scan_line: u32,
}

#[repr(C)]
struct EfiGraphicsOutputProtocolMode {
    max_mode: u32,
    mode: u32,
    info: *mut EfiGraphicsOutputModeInformation,
    size_of_info: usize,
    frame_buffer_base: u64,
    frame_buffer_size: usize,
}

#[repr(C)]
struct EfiGraphicsOutputProtocol {
    query_mode: *const c_void,
    set_mode: *const c_void,
    blt: *const c_void,
    mode: *mut EfiGraphicsOutputProtocolMode,
}

#[repr(C)]
struct EfiSimplePointerMode {
    resolution_x: u64,
    resolution_y: u64,
    resolution_z: u64,
    left_button: u8,
    right_button: u8,
}

#[repr(C)]
#[derive(Default)]
struct EfiSimplePointerState {
    relative_movement_x: i32,
    relative_movement_y: i32,
    relative_movement_z: i32,
    left_button: u8,
    right_button: u8,
}

#[repr(C)]
struct EfiSimplePointerProtocol {
    reset: extern "efiapi" fn(*mut Self, u8) -> usize,
    get_state: extern "efiapi" fn(*mut Self, *mut EfiSimplePointerState) -> usize,
    wait_for_input: *mut c_void,
    mode: *mut EfiSimplePointerMode,
}

#[derive(Clone, Copy)]
struct Rect {
    x: u32,
    y: u32,
    w: u32,
    h: u32,
}

impl Rect {
    fn contains(self, px: i32, py: i32) -> bool {
        px >= self.x as i32
            && py >= self.y as i32
            && px < self.x.saturating_add(self.w) as i32
            && py < self.y.saturating_add(self.h) as i32
    }
}

#[inline]
fn sqrt_f32(x: f32) -> f32 {
    if x <= 0.0 {
        return 0.0;
    }
    let mut y = f32::from_bits((x.to_bits() >> 1) + 0x1fc0_0000);
    y = 0.5 * (y + x / y);
    y = 0.5 * (y + x / y);
    y = 0.5 * (y + x / y);
    y
}

#[inline]
fn abs_f32(x: f32) -> f32 {
    if x < 0.0 { -x } else { x }
}

#[inline]
fn blend_rgb(dst: u32, src: u32, alpha: u8) -> u32 {
    if alpha == 0 {
        return dst;
    }
    if alpha == 255 {
        return src;
    }
    let a = alpha as u32;
    let ia = 255 - a;
    let r = (((src >> 16) & 0xFF) * a + ((dst >> 16) & 0xFF) * ia + 127) / 255;
    let g = (((src >> 8) & 0xFF) * a + ((dst >> 8) & 0xFF) * ia + 127) / 255;
    let b = ((src & 0xFF) * a + (dst & 0xFF) * ia + 127) / 255;
    (r << 16) | (g << 8) | b
}

struct GopFb {
    base: *mut u32,
    width: u32,
    height: u32,
    stride: u32,
    rgb_order: bool,
}

impl GopFb {
    #[inline]
    fn encode(&self, rgb: u32) -> u32 {
        if self.rgb_order {
            let r = (rgb >> 16) & 0xFF;
            let g = (rgb >> 8) & 0xFF;
            let b = rgb & 0xFF;
            (b << 16) | (g << 8) | r
        } else {
            rgb
        }
    }

    #[inline]
    fn backdrop_at(&self, x: u32, y: u32) -> u32 {
        let cx = (self.width as f32) * 0.5;
        let cy = (self.height as f32) * 0.38;
        let dx = ((x as f32) - cx) / ((self.width as f32) * 0.72);
        let dy = ((y as f32) - cy) / ((self.height as f32) * 0.85);
        let t = sqrt_f32(dx * dx + dy * dy).min(1.0);
        let s = t * t * (3.0 - 2.0 * t);
        let r = (0x26 as f32 + (0x11 as f32 - 0x26 as f32) * s) as u32;
        let g = (0x29 as f32 + (0x13 as f32 - 0x29 as f32) * s) as u32;
        let b = (0x33 as f32 + (0x18 as f32 - 0x33 as f32) * s) as u32;
        (r << 16) | (g << 8) | b
    }

    #[inline]
    fn write_px(&self, x: u32, y: u32, rgb: u32) {
        if x < self.width && y < self.height {
            let idx = (y as usize) * (self.stride as usize) + (x as usize);
            unsafe {
                ptr::write_volatile(self.base.add(idx), self.encode(rgb));
            }
        }
    }

    #[inline]
    fn blend_over_bg(&self, x: u32, y: u32, base_rgb: u32, src: u32, alpha: u8) {
        if alpha > 0 && x < self.width && y < self.height {
            self.write_px(x, y, blend_rgb(base_rgb, src, alpha));
        }
    }

    fn draw_backdrop(&self) {
        for y in 0..self.height {
            let row_base = (y as usize) * (self.stride as usize);
            for x in 0..self.width {
                let c = self.encode(self.backdrop_at(x, y));
                unsafe {
                    ptr::write_volatile(self.base.add(row_base + x as usize), c);
                }
            }
        }
    }

    fn fill_rounded_glass(&self, r: Rect, rad: f32, fill: u32, alpha: u8, border: u32, border_alpha: u8) {
        let hw = (r.w as f32) * 0.5;
        let hh = (r.h as f32) * 0.5;
        let cx = (r.x as f32) + hw;
        let cy = (r.y as f32) + hh;
        let bx = (hw - rad).max(0.0);
        let by = (hh - rad).max(0.0);
        let x0 = r.x.saturating_sub(2);
        let y0 = r.y.saturating_sub(2);
        let x1 = r.x.saturating_add(r.w + 2).min(self.width);
        let y1 = r.y.saturating_add(r.h + 2).min(self.height);

        for py in y0..y1 {
            let qy = abs_f32((py as f32) + 0.5 - cy) - by;
            for px in x0..x1 {
                let qx = abs_f32((px as f32) + 0.5 - cx) - bx;
                let ox = if qx > 0.0 { qx } else { 0.0 };
                let oy = if qy > 0.0 { qy } else { 0.0 };
                let inside = if qx > qy { qx } else { qy };
                let dist = sqrt_f32(ox * ox + oy * oy) + (if inside < 0.0 { inside } else { 0.0 }) - rad;
                let bg = self.backdrop_at(px, py);
                let mut col = bg;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    col = blend_rgb(col, fill, ((alpha as f32) * cov) as u8);
                }
                let rim_cov = (0.5 - (abs_f32(dist) - 0.6)).clamp(0.0, 1.0);
                if rim_cov > 0.0 {
                    col = blend_rgb(col, border, ((border_alpha as f32) * rim_cov) as u8);
                }
                if cov > 0.0 || rim_cov > 0.0 {
                    self.write_px(px, py, col);
                }
            }
        }
    }

    fn fill_circle_aa(&self, cx: f32, cy: f32, rad: f32, color: u32, alpha: u8, border: u32, border_alpha: u8) {
        let x0 = (cx - rad - 2.0).max(0.0) as u32;
        let y0 = (cy - rad - 2.0).max(0.0) as u32;
        let x1 = ((cx + rad + 2.0) as u32).min(self.width);
        let y1 = ((cy + rad + 2.0) as u32).min(self.height);
        for py in y0..y1 {
            let dy = (py as f32) + 0.5 - cy;
            for px in x0..x1 {
                let dx = (px as f32) + 0.5 - cx;
                let dist = sqrt_f32(dx * dx + dy * dy) - rad;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                let rim = (0.5 - (abs_f32(dist) - 0.55)).clamp(0.0, 1.0);
                if cov > 0.0 || rim > 0.0 {
                    let mut col = self.backdrop_at(px, py);
                    if cov > 0.0 {
                        col = blend_rgb(col, color, ((alpha as f32) * cov) as u8);
                    }
                    if rim > 0.0 {
                        col = blend_rgb(col, border, ((border_alpha as f32) * rim) as u8);
                    }
                    self.write_px(px, py, col);
                }
            }
        }
    }

    fn draw_line_aa(&self, x0: f32, y0: f32, x1: f32, y1: f32, thickness: f32, color: u32, bg_hint: u32) {
        let ht = (thickness * 0.5).max(0.65);
        let min_x = ((if x0 < x1 { x0 } else { x1 }) - ht - 1.5).max(0.0) as u32;
        let min_y = ((if y0 < y1 { y0 } else { y1 }) - ht - 1.5).max(0.0) as u32;
        let max_x = (((if x0 > x1 { x0 } else { x1 }) + ht + 2.0) as u32).min(self.width);
        let max_y = (((if y0 > y1 { y0 } else { y1 }) + ht + 2.0) as u32).min(self.height);
        let vx = x1 - x0;
        let vy = y1 - y0;
        let len_sq = vx * vx + vy * vy;

        for py in min_y..max_y {
            let fy = (py as f32) + 0.5;
            for px in min_x..max_x {
                let fx = (px as f32) + 0.5;
                let t = if len_sq > 0.0001 {
                    (((fx - x0) * vx + (fy - y0) * vy) / len_sq).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                let dx = fx - (x0 + t * vx);
                let dy = fy - (y0 + t * vy);
                let dist = sqrt_f32(dx * dx + dy * dy) - ht;
                let cov = (0.5 - dist).clamp(0.0, 1.0);
                if cov > 0.0 {
                    let base = if bg_hint == 0 { self.backdrop_at(px, py) } else { bg_hint };
                    self.blend_over_bg(px, py, base, color, (cov * 255.0) as u8);
                }
            }
        }
    }

    fn draw_text_vec(&self, x: f32, y: f32, text: &str, px: f32, color: u32, bg_hint: u32) {
        let mut pen = x;
        let adv = px * 0.62;
        let w = px * 0.46;
        let h = px * 0.78;
        let stroke = (px * 0.11).max(1.3);
        for b in text.bytes() {
            let segs = uefi_vector_glyph(b);
            for &(ax, ay, bx, by) in segs {
                self.draw_line_aa(pen + ax * w, y + ay * h, pen + bx * w, y + by * h, stroke, color, bg_hint);
            }
            pen += adv;
        }
    }

    fn draw_text_centered(&self, cx: f32, y: f32, text: &str, px: f32, color: u32, bg_hint: u32) {
        let total = (text.len() as f32) * px * 0.62;
        self.draw_text_vec(cx - total * 0.5, y, text, px, color, bg_hint);
    }

    fn draw_cursor(&self, x: i32, y: i32) {
        let fx0 = x as f32;
        let fy0 = y as f32;
        let poly: [(f32, f32); 4] = [
            (fx0, fy0),
            (fx0, fy0 + 17.0),
            (fx0 + 5.0, fy0 + 13.0),
            (fx0 + 12.0, fy0 + 12.0),
        ];
        let min_x = (x - 2).max(0) as u32;
        let min_y = (y - 2).max(0) as u32;
        let max_x = ((x + 15) as u32).min(self.width);
        let max_y = ((y + 20) as u32).min(self.height);
        for py in min_y..max_y {
            let fy = (py as f32) + 0.5;
            for px in min_x..max_x {
                let fx = (px as f32) + 0.5;
                let d = uefi_poly_sdf(fx, fy, &poly);
                if d < 1.6 {
                    let mut col = self.backdrop_at(px, py);
                    if d <= 0.0 {
                        col = CURSOR_FILL;
                    }
                    let rim = (0.5 - (abs_f32(d - 0.5) - 0.6)).clamp(0.0, 1.0);
                    if rim > 0.0 {
                        col = blend_rgb(col, CURSOR_STROKE, (rim * 255.0) as u8);
                    }
                    self.write_px(px, py, col);
                }
            }
        }
    }
}

fn uefi_poly_sdf(px: f32, py: f32, pts: &[(f32, f32); 4]) -> f32 {
    let mut min_d2 = 1e9f32;
    let mut inside = false;
    for i in 0..4 {
        let (ax, ay) = pts[i];
        let (bx, by) = pts[(i + 1) % 4];
        let vx = bx - ax;
        let vy = by - ay;
        let l2 = vx * vx + vy * vy;
        let t = if l2 > 0.0001 {
            (((px - ax) * vx + (py - ay) * vy) / l2).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let dx = px - (ax + t * vx);
        let dy = py - (ay + t * vy);
        let d2 = dx * dx + dy * dy;
        if d2 < min_d2 {
            min_d2 = d2;
        }
        if ((ay > py) != (by > py)) && (px < (bx - ax) * (py - ay) / (by - ay + 1e-6) + ax) {
            inside = !inside;
        }
    }
    let d = sqrt_f32(min_d2);
    if inside { -d } else { d }
}

const TILE_LABELS: [&str; 4] = ["Rikki Fast", "Systemd", "Vault", "Recovery"];

#[no_mangle]
pub extern "efiapi" fn efi_main(_image_handle: *mut c_void, st: *mut EfiSystemTable) -> usize {
    if st.is_null() {
        return EFI_SUCCESS;
    }
    let bs = unsafe { (*st).boot_services };
    let rs = unsafe { (*st).runtime_services };
    let con_in = unsafe { (*st).con_in };
    if bs.is_null() {
        return EFI_SUCCESS;
    }

    unsafe {
        ((*bs).set_watchdog_timer)(0, 0, 0, ptr::null());
    }

    let mut gop_raw: *mut c_void = ptr::null_mut();
    let status = unsafe { ((*bs).locate_protocol)(&GOP_GUID, ptr::null_mut(), &mut gop_raw) };
    if status != EFI_SUCCESS || gop_raw.is_null() {
        return EFI_SUCCESS;
    }
    let gop = gop_raw as *mut EfiGraphicsOutputProtocol;
    let mode = unsafe { (*gop).mode };
    if mode.is_null() {
        return EFI_SUCCESS;
    }
    let info = unsafe { (*mode).info };
    if info.is_null() {
        return EFI_SUCCESS;
    }

    let fb = unsafe {
        GopFb {
            base: (*mode).frame_buffer_base as *mut u32,
            width: (*info).horizontal_resolution,
            height: (*info).vertical_resolution,
            stride: (*info).pixels_per_scan_line,
            rgb_order: (*info).pixel_format == 0,
        }
    };

    let mut ptr_raw: *mut c_void = ptr::null_mut();
    let ptr_ok =
        unsafe { ((*bs).locate_protocol)(&SIMPLE_POINTER_GUID, ptr::null_mut(), &mut ptr_raw) };
    let mouse_proto = if ptr_ok == EFI_SUCCESS && !ptr_raw.is_null() {
        let p = ptr_raw as *mut EfiSimplePointerProtocol;
        unsafe {
            ((*p).reset)(p, 0);
        }
        Some(p)
    } else {
        None
    };

    // macOS Startup Manager horizontal 4-tile layout
    let tile_w = 152u32;
    let tile_h = 156u32;
    let gap = 24u32;
    let total_w = tile_w * 4 + gap * 3;
    let start_x = fb.width.saturating_sub(total_w) / 2;
    let tile_y = fb.height.saturating_sub(tile_h) / 2 - 20;
    let tiles = [
        Rect { x: start_x, y: tile_y, w: tile_w, h: tile_h },
        Rect { x: start_x + (tile_w + gap), y: tile_y, w: tile_w, h: tile_h },
        Rect { x: start_x + (tile_w + gap) * 2, y: tile_y, w: tile_w, h: tile_h },
        Rect { x: start_x + (tile_w + gap) * 3, y: tile_y, w: tile_w, h: tile_h },
    ];
    let btn_reboot = Rect { x: fb.width / 2 - 84, y: fb.height.saturating_sub(96), w: 56, h: 56 };
    let btn_power = Rect { x: fb.width / 2 + 28, y: fb.height.saturating_sub(96), w: 56, h: 56 };

    let mut selected: usize = 0;
    let mut mx = (fb.width as i32) / 2;
    let mut my = (fb.height as i32) / 2;
    let mut prev_left = false;
    let mut timer_active = true;
    let mut ticks_left: u32 = 300;
    let mut last_sec: u32 = 99;
    let mut dirty = true;

    loop {
        if timer_active {
            if ticks_left == 0 {
                break;
            }
            ticks_left -= 1;
            let sec = ticks_left / 60;
            if sec != last_sec {
                last_sec = sec;
                dirty = true;
            }
        }

        if dirty {
            fb.draw_backdrop();
            fb.draw_text_centered((fb.width as f32) * 0.5, 42.0, "Rikki Startup Manager", 18.0, TEXT_LIGHT, 0);

            for idx in 0..4 {
                let r = tiles[idx];
                let is_sel = idx == selected;
                let hover = r.contains(mx, my);
                let fill = if is_sel || hover { GLASS_HOVER } else { GLASS_FILL };
                let border = if is_sel { ACCENT_BLUE } else { 0x00FF_FFFF };
                let b_alpha = if is_sel { 220 } else { 32 };
                fb.fill_rounded_glass(r, 20.0, fill, if is_sel { 215 } else { 175 }, border, b_alpha);

                let icx = (r.x as f32) + (r.w as f32) * 0.5;
                let icy = (r.y as f32) + 56.0;
                fb.fill_circle_aa(icx, icy, 26.0, 0x001D_2028, 220, 0x00FF_FFFF, 28);
                // Crisp minimal emblem stroke inside each volume disc
                fb.draw_line_aa(icx - 10.0, icy + 6.0, icx + 10.0, icy + 6.0, 2.0, TEXT_LIGHT, 0x001D_2028);
                fb.draw_line_aa(icx - 8.0, icy - 6.0, icx + 8.0, icy - 6.0, 2.0, if is_sel { ACCENT_BLUE } else { TEXT_MUTED }, 0x001D_2028);

                fb.draw_text_centered(icx, (r.y + 108) as f32, TILE_LABELS[idx], 14.0, if is_sel { TEXT_LIGHT } else { TEXT_MUTED }, fill);

                // macOS circular Continue arrow directly below selected tile
                if is_sel {
                    let acx = icx;
                    let acy = (r.y + r.h + 34) as f32;
                    let a_hover = abs_f32(mx as f32 - acx) <= 22.0 && abs_f32(my as f32 - acy) <= 22.0;
                    fb.fill_circle_aa(acx, acy, 20.0, if a_hover { ACCENT_BLUE_HOVER } else { ACCENT_BLUE }, 245, 0x00FF_FFFF, 40);
                    fb.draw_line_aa(acx - 7.0, acy, acx + 7.0, acy, 2.2, TEXT_LIGHT, ACCENT_BLUE);
                    fb.draw_line_aa(acx + 1.0, acy - 6.0, acx + 7.0, acy, 2.2, TEXT_LIGHT, ACCENT_BLUE);
                    fb.draw_line_aa(acx + 1.0, acy + 6.0, acx + 7.0, acy, 2.2, TEXT_LIGHT, ACCENT_BLUE);
                }
            }

            // Bottom circular macOS Restart & Shut Down buttons
            for (r, label, is_power) in [(btn_reboot, "Restart", false), (btn_power, "Shut Down", true)] {
                let cx = (r.x as f32) + (r.w as f32) * 0.5;
                let cy = (r.y as f32) + (r.h as f32) * 0.5;
                let hov = r.contains(mx, my);
                let fill = if hov { GLASS_HOVER } else { GLASS_FILL };
                fb.fill_circle_aa(cx, cy, 24.0, fill, 200, 0x00FF_FFFF, 36);
                if is_power {
                    fb.draw_line_aa(cx, cy - 9.0, cx, cy, 2.0, TEXT_LIGHT, fill);
                    fb.draw_line_aa(cx - 7.0, cy + 4.0, cx + 7.0, cy + 4.0, 2.0, TEXT_LIGHT, fill);
                } else {
                    fb.draw_line_aa(cx - 7.0, cy, cx + 7.0, cy, 2.0, TEXT_LIGHT, fill);
                    fb.draw_line_aa(cx + 2.0, cy - 5.0, cx + 7.0, cy, 2.0, TEXT_LIGHT, fill);
                }
                fb.draw_text_centered(cx, (r.y + r.h + 8) as f32, label, 12.0, TEXT_MUTED, 0);
            }

            fb.draw_cursor(mx, my);
            dirty = false;
        }

        if let Some(mp) = mouse_proto {
            let mut state = EfiSimplePointerState::default();
            if unsafe { ((*mp).get_state)(mp, &mut state) } == EFI_SUCCESS {
                let rx = unsafe { (*(*mp).mode).resolution_x.max(1) as i32 };
                let ry = unsafe { (*(*mp).mode).resolution_y.max(1) as i32 };
                let dx = if state.relative_movement_x != 0 {
                    let s = state.relative_movement_x / (rx / 8).max(1);
                    if s == 0 { state.relative_movement_x.signum() } else { s }
                } else { 0 };
                let dy = if state.relative_movement_y != 0 {
                    let s = state.relative_movement_y / (ry / 8).max(1);
                    if s == 0 { state.relative_movement_y.signum() } else { s }
                } else { 0 };
                if dx != 0 || dy != 0 {
                    mx = (mx + dx).clamp(0, fb.width as i32 - 1);
                    my = (my + dy).clamp(0, fb.height as i32 - 1);
                    timer_active = false;
                    dirty = true;
                }
                let left = state.left_button != 0;
                if left && !prev_left {
                    timer_active = false;
                    dirty = true;
                    let sel_r = tiles[selected];
                    let acx = (sel_r.x as f32) + (sel_r.w as f32) * 0.5;
                    let acy = (sel_r.y + sel_r.h + 34) as f32;
                    if abs_f32(mx as f32 - acx) <= 24.0 && abs_f32(my as f32 - acy) <= 24.0 {
                        break;
                    }
                    for (idx, r) in tiles.iter().enumerate() {
                        if r.contains(mx, my) {
                            if selected == idx {
                                return EFI_SUCCESS;
                            }
                            selected = idx;
                        }
                    }
                    if btn_reboot.contains(mx, my) && !rs.is_null() {
                        unsafe { ((*rs).reset_system)(0, EFI_SUCCESS, 0, ptr::null()); }
                    }
                    if btn_power.contains(mx, my) && !rs.is_null() {
                        unsafe { ((*rs).reset_system)(2, EFI_SUCCESS, 0, ptr::null()); }
                    }
                }
                prev_left = left;
            }
        }

        if !con_in.is_null() {
            let mut key = EfiInputKey::default();
            if unsafe { ((*con_in).read_key_stroke)(con_in, &mut key) } == EFI_SUCCESS {
                timer_active = false;
                dirty = true;
                match (key.scan_code, key.unicode_char) {
                    (0x04, _) | (0x01, _) => selected = selected.saturating_sub(1),
                    (0x03, _) | (0x02, _) => selected = (selected + 1).min(3),
                    (_, 0x0D) | (_, 0x0A) => break,
                    (_, 0x31) => { selected = 0; break; }
                    (_, 0x32) => { selected = 1; break; }
                    (_, 0x33) => { selected = 2; break; }
                    (_, 0x34) => { selected = 3; break; }
                    _ => {}
                }
            }
        }

        unsafe {
            ((*bs).stall)(16_000);
        }
    }

    EFI_SUCCESS
}

#[panic_handler]
fn panic(_info: &PanicInfo) -> ! {
    loop {
        core::hint::spin_loop();
    }
}

fn uefi_vector_glyph(ch: u8) -> &'static [(f32, f32, f32, f32)] {
    match ch.to_ascii_uppercase() {
        b'A' => &[(0.0, 1.0, 0.5, 0.0), (0.5, 0.0, 1.0, 1.0), (0.2, 0.65, 0.8, 0.65)],
        b'C' => &[(0.9, 0.2, 0.65, 0.0), (0.65, 0.0, 0.28, 0.0), (0.28, 0.0, 0.08, 0.25), (0.08, 0.25, 0.08, 0.75), (0.08, 0.75, 0.28, 1.0), (0.28, 1.0, 0.65, 1.0), (0.65, 1.0, 0.9, 0.8)],
        b'D' => &[(0.08, 0.0, 0.08, 1.0), (0.08, 0.0, 0.65, 0.0), (0.65, 0.0, 0.92, 0.28), (0.92, 0.28, 0.92, 0.72), (0.92, 0.72, 0.65, 1.0), (0.65, 1.0, 0.08, 1.0)],
        b'E' => &[(0.88, 0.0, 0.08, 0.0), (0.08, 0.0, 0.08, 1.0), (0.08, 0.5, 0.72, 0.5), (0.08, 1.0, 0.88, 1.0)],
        b'F' => &[(0.88, 0.0, 0.08, 0.0), (0.08, 0.0, 0.08, 1.0), (0.08, 0.5, 0.72, 0.5)],
        b'G' => &[(0.88, 0.18, 0.6, 0.0), (0.6, 0.0, 0.25, 0.0), (0.25, 0.0, 0.08, 0.28), (0.08, 0.28, 0.08, 0.75), (0.08, 0.75, 0.3, 1.0), (0.3, 1.0, 0.82, 1.0), (0.82, 1.0, 0.92, 0.55), (0.55, 0.55, 0.92, 0.55)],
        b'H' => &[(0.08, 0.0, 0.08, 1.0), (0.92, 0.0, 0.92, 1.0), (0.08, 0.5, 0.92, 0.5)],
        b'I' => &[(0.5, 0.0, 0.5, 1.0)],
        b'K' => &[(0.08, 0.0, 0.08, 1.0), (0.9, 0.0, 0.08, 0.54), (0.35, 0.4, 0.92, 1.0)],
        b'L' => &[(0.12, 0.0, 0.12, 1.0), (0.12, 1.0, 0.88, 1.0)],
        b'M' => &[(0.05, 1.0, 0.05, 0.0), (0.05, 0.0, 0.5, 0.55), (0.5, 0.55, 0.95, 0.0), (0.95, 0.0, 0.95, 1.0)],
        b'N' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.92, 1.0), (0.92, 1.0, 0.92, 0.0)],
        b'O' => &[(0.3, 0.0, 0.7, 0.0), (0.7, 0.0, 0.92, 0.28), (0.92, 0.28, 0.92, 0.72), (0.92, 0.72, 0.7, 1.0), (0.7, 1.0, 0.3, 1.0), (0.3, 1.0, 0.08, 0.72), (0.08, 0.72, 0.08, 0.28), (0.08, 0.28, 0.3, 0.0)],
        b'P' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.7, 0.0), (0.7, 0.0, 0.92, 0.25), (0.92, 0.25, 0.7, 0.52), (0.7, 0.52, 0.08, 0.52)],
        b'R' => &[(0.08, 1.0, 0.08, 0.0), (0.08, 0.0, 0.68, 0.0), (0.68, 0.0, 0.92, 0.24), (0.92, 0.24, 0.68, 0.52), (0.68, 0.52, 0.08, 0.52), (0.52, 0.52, 0.92, 1.0)],
        b'S' => &[(0.88, 0.16, 0.64, 0.0), (0.64, 0.0, 0.26, 0.0), (0.26, 0.0, 0.1, 0.22), (0.1, 0.22, 0.82, 0.56), (0.82, 0.56, 0.9, 0.8), (0.9, 0.8, 0.66, 1.0), (0.66, 1.0, 0.26, 1.0), (0.26, 1.0, 0.1, 0.82)],
        b'T' => &[(0.04, 0.0, 0.96, 0.0), (0.5, 0.0, 0.5, 1.0)],
        b'U' => &[(0.1, 0.0, 0.1, 0.75), (0.1, 0.75, 0.34, 1.0), (0.34, 1.0, 0.66, 1.0), (0.66, 1.0, 0.9, 0.75), (0.9, 0.75, 0.9, 0.0)],
        b'V' => &[(0.08, 0.0, 0.5, 1.0), (0.5, 1.0, 0.92, 0.0)],
        b'W' => &[(0.04, 0.0, 0.26, 1.0), (0.26, 1.0, 0.5, 0.44), (0.5, 0.44, 0.74, 1.0), (0.74, 1.0, 0.96, 0.0)],
        b'Y' => &[(0.1, 0.0, 0.5, 0.5), (0.9, 0.0, 0.5, 0.5), (0.5, 0.5, 0.5, 1.0)],
        _ => &[],
    }
}
RIKKI_FILE_EOF_4

cat <<'RIKKI_FILE_EOF_5' > "$OUT_DIR/src/main.rs"
#![cfg_attr(target_os = "uefi", no_std)]
#![cfg_attr(target_os = "uefi", no_main)]

#[cfg(target_os = "uefi")]
mod uefi_app;

#[cfg(not(target_os = "uefi"))]
mod fb;
#[cfg(not(target_os = "uefi"))]
mod mouse;

#[cfg(not(target_os = "uefi"))]
mod unix_app {
    use std::fs;
    use std::io::Read;
    use std::os::unix::io::AsRawFd;
    use std::os::unix::process::CommandExt;
    use std::path::Path;
    use std::process::Command;
    use std::time::{Duration, Instant};

    use crate::fb::{
        Framebuffer, Rect, ACCENT_MAC_BLUE, ACCENT_MAC_BLUE_HOVER, GLASS_ACTIVE, GLASS_FILL,
        GLASS_HOVER, HAIRLINE_LIGHT, TEXT_LIGHT, TEXT_MUTED, TEXT_SECONDARY,
    };
    use crate::mouse::{MouseInput, RawTermGuard};

    #[derive(Clone, Copy)]
    enum ProfileIcon {
        Drive,
        Layers,
        Lock,
        Terminal,
    }

    struct BootProfile {
        id: &'static str,
        title: &'static str,
        subtitle: &'static str,
        icon: ProfileIcon,
    }

    const PROFILES: &[BootProfile] = &[
        BootProfile {
            id: "fast-boot",
            title: "Rikki Linux",
            subtitle: "Fast Parallel Boot",
            icon: ProfileIcon::Drive,
        },
        BootProfile {
            id: "systemd-compat",
            title: "Systemd Mode",
            subtitle: "Strict Unit Compat",
            icon: ProfileIcon::Layers,
        },
        BootProfile {
            id: "vault-prompt",
            title: "Encrypted Vault",
            subtitle: "Passphrase Unlock",
            icon: ProfileIcon::Lock,
        },
        BootProfile {
            id: "recovery",
            title: "Recovery",
            subtitle: "Single-User Shell",
            icon: ProfileIcon::Terminal,
        },
    ];

    struct Layout {
        tiles: [Rect; 4],
        btn_continue: [Rect; 4],
        btn_reboot: Rect,
        btn_poweroff: Rect,
        btn_pause: Rect,
    }

    fn compute_layout(w: u32, h: u32, scale: f32) -> Layout {
        let tile_w = ((178.0 * scale) as u32).min(w.saturating_sub(96) / 4);
        let tile_h = ((184.0 * scale) as u32).min(h.saturating_sub(240));
        let gap = (24.0 * scale) as u32;
        let total_w = tile_w * 4 + gap * 3;
        let start_x = w.saturating_sub(total_w) / 2;
        let tile_y = h.saturating_sub(tile_h) / 2 - (24.0 * scale) as u32;

        let cont_d = (40.0 * scale) as u32;
        let mut tiles = [Rect { x: 0, y: 0, w: 0, h: 0 }; 4];
        let mut btn_continue = [Rect { x: 0, y: 0, w: 0, h: 0 }; 4];
        for i in 0..4 {
            let tx = start_x + (i as u32) * (tile_w + gap);
            tiles[i] = Rect { x: tx, y: tile_y, w: tile_w, h: tile_h };
            btn_continue[i] = Rect {
                x: tx + (tile_w.saturating_sub(cont_d)) / 2,
                y: tile_y + tile_h + (22.0 * scale) as u32,
                w: cont_d,
                h: cont_d,
            };
        }

        let action_d = (48.0 * scale) as u32;
        let action_y = h.saturating_sub((104.0 * scale) as u32);
        let center_x = w / 2;
        let spacing = (96.0 * scale) as u32;

        Layout {
            tiles,
            btn_continue,
            btn_reboot: Rect {
                x: center_x.saturating_sub(spacing + action_d / 2),
                y: action_y,
                w: action_d,
                h: action_d,
            },
            btn_pause: Rect {
                x: center_x.saturating_sub(action_d / 2),
                y: action_y,
                w: action_d,
                h: action_d,
            },
            btn_poweroff: Rect {
                x: center_x.saturating_add(spacing).saturating_sub(action_d / 2),
                y: action_y,
                w: action_d,
                h: action_d,
            },
        }
    }

    fn render(
        fb: &mut Framebuffer,
        layout: &Layout,
        selected: usize,
        mx: i32,
        my: i32,
        countdown: Option<u64>,
    ) {
        let s = fb.ui_scale();
        fb.clear_macos_backdrop();

        // Translucent macOS top status bar
        let bar_h = (34.0 * s) as u32;
        fb.fill_rect_alpha(Rect { x: 0, y: 0, w: fb.res.width, h: bar_h }, 0x0010_1217, 130);
        fb.draw_text_px(20.0 * s, 9.0 * s, "Rikki Startup Manager", 13.0 * s, TEXT_LIGHT);

        let right_info = format!(
            "{}  ·  {}x{}",
            fb.backend_label, fb.res.width, fb.res.height
        );
        let right_w = fb.measure_text_px(&right_info, 12.0 * s);
        fb.draw_text_px(
            (fb.res.width as f32) - right_w - 20.0 * s,
            10.0 * s,
            &right_info,
            12.0 * s,
            TEXT_MUTED,
        );

        // Centered heading above the volume tiles
        let heading_y = (layout.tiles[0].y as f32) - 72.0 * s;
        fb.draw_text_centered_px(
            (fb.res.width as f32) * 0.5,
            heading_y,
            "Select a Startup Volume",
            26.0 * s,
            TEXT_LIGHT,
        );

        let sub = match countdown {
            Some(sec) => format!("Starting automatically in {sec}s — move pointer to choose"),
            None => "Click a volume and press Continue, or double-click to boot".to_string(),
        };
        fb.draw_text_centered_px(
            (fb.res.width as f32) * 0.5,
            heading_y + 34.0 * s,
            &sub,
            13.5 * s,
            TEXT_MUTED,
        );

        // 4 macOS-inspired Frosted Volume Tiles
        for (idx, profile) in PROFILES.iter().enumerate() {
            let r = layout.tiles[idx];
            let is_sel = idx == selected;
            let is_hover = r.contains(mx, my);
            let fill = if is_sel {
                GLASS_ACTIVE
            } else if is_hover {
                GLASS_HOVER
            } else {
                GLASS_FILL
            };
            fb.draw_glass_panel(r, 20.0 * s, fill, if is_sel { 225 } else { 185 }, is_sel);

            let icx = (r.x as f32) + (r.w as f32) * 0.5;
            let icy = (r.y as f32) + 64.0 * s;
            let disc_r = 30.0 * s;
            fb.fill_circle(icx, icy, disc_r, 0x001B_1E26, 225);
            fb.stroke_circle(
                icx,
                icy,
                disc_r,
                1.2,
                if is_sel { ACCENT_MAC_BLUE } else { HAIRLINE_LIGHT },
                if is_sel { 210 } else { 36 },
            );

            let icon_color = if is_sel { TEXT_LIGHT } else { TEXT_SECONDARY };
            match profile.icon {
                ProfileIcon::Drive => fb.draw_icon_drive(icx, icy, 34.0 * s, icon_color),
                ProfileIcon::Layers => fb.draw_icon_layers(icx, icy, 34.0 * s, icon_color),
                ProfileIcon::Lock => fb.draw_icon_lock(icx, icy, 34.0 * s, icon_color),
                ProfileIcon::Terminal => fb.draw_icon_terminal(icx, icy, 34.0 * s, icon_color),
            }

            fb.draw_text_centered_px(
                icx,
                (r.y as f32) + 114.0 * s,
                profile.title,
                15.0 * s,
                if is_sel || is_hover { TEXT_LIGHT } else { TEXT_SECONDARY },
            );
            fb.draw_text_centered_px(
                icx,
                (r.y as f32) + 138.0 * s,
                profile.subtitle,
                12.0 * s,
                TEXT_MUTED,
            );

            // macOS circular Continue arrow directly below the selected tile
            if is_sel {
                let cr = layout.btn_continue[idx];
                let ccx = (cr.x as f32) + (cr.w as f32) * 0.5;
                let ccy = (cr.y as f32) + (cr.h as f32) * 0.5;
                let chov = cr.contains(mx, my);
                fb.fill_circle(
                    ccx,
                    ccy,
                    (cr.w as f32) * 0.5,
                    if chov { ACCENT_MAC_BLUE_HOVER } else { ACCENT_MAC_BLUE },
                    250,
                );
                fb.draw_icon_arrow_right(ccx, ccy, 22.0 * s, TEXT_LIGHT);
            }
        }

        // Bottom macOS Circular Power & Timer Controls
        let bottom_actions = [
            (layout.btn_reboot, "Restart", 0u8),
            (
                layout.btn_pause,
                if countdown.is_some() { "Pause" } else { "Boot" },
                1u8,
            ),
            (layout.btn_poweroff, "Shut Down", 2u8),
        ];
        for (r, label, kind) in bottom_actions {
            let cx = (r.x as f32) + (r.w as f32) * 0.5;
            let cy = (r.y as f32) + (r.h as f32) * 0.5;
            let rad = (r.w as f32) * 0.5;
            let hov = r.contains(mx, my);
            fb.fill_circle(cx, cy, rad, if hov { GLASS_HOVER } else { GLASS_FILL }, 205);
            fb.stroke_circle(cx, cy, rad, 1.0, HAIRLINE_LIGHT, if hov { 72 } else { 36 });
            match kind {
                0 => fb.draw_icon_restart(cx, cy, 24.0 * s, TEXT_LIGHT),
                1 => fb.draw_icon_arrow_right(cx, cy, 22.0 * s, TEXT_LIGHT),
                _ => fb.draw_icon_power(cx, cy, 24.0 * s, TEXT_LIGHT),
            }
            fb.draw_text_centered_px(
                cx,
                (r.y + r.h) as f32 + 10.0 * s,
                label,
                12.0 * s,
                if hov { TEXT_LIGHT } else { TEXT_MUTED },
            );
        }

        fb.draw_cursor(mx, my);
        fb.flush();
    }

    fn persist_choice(profile_id: &str) {
        let _ = fs::create_dir_all("/run/rikki");
        if fs::write("/run/rikki/boot-choice", format!("{profile_id}\n")).is_err() {
            let _ = fs::write("/tmp/rikki-boot-choice", format!("{profile_id}\n"));
        }
    }

    fn chain_to_init_if_requested(profile_id: &str) {
        if std::env::args().any(|a| a == "--exec-init") || std::process::id() == 1 {
            let init_bin = if Path::new("/sbin/rikki").exists() {
                "/sbin/rikki"
            } else {
                "/usr/local/bin/rikki"
            };
            if Path::new(init_bin).exists() {
                let err = Command::new(init_bin)
                    .env("RIKKI_BOOT_CHOICE", profile_id)
                    .exec();
                eprintln!("[rikki-bootmgr] exec {init_bin} failed: {err}");
            }
        }
    }

    pub fn run() {
        let timeout_secs: u64 = std::env::var("RIKKI_BOOT_TIMEOUT")
            .ok()
            .and_then(|v| v.parse().ok())
            .unwrap_or(5);

        let mut fb = match Framebuffer::open_autodetect() {
            Ok(fb) => fb,
            Err(err) => {
                eprintln!("[rikki-bootmgr] display unavailable ({err}); defaulting to fast-boot");
                persist_choice(PROFILES[0].id);
                chain_to_init_if_requested(PROFILES[0].id);
                return;
            }
        };

        let mut mouse = MouseInput::open(fb.res.width, fb.res.height);
        let stdin_fd = std::io::stdin().as_raw_fd();
        let _tty_guard = RawTermGuard::enter(stdin_fd);
        let layout = compute_layout(fb.res.width, fb.res.height, fb.ui_scale());

        let mut selected: usize = 0;
        let mut timer_active = timeout_secs > 0;
        let start = Instant::now();
        let timeout = Duration::from_secs(timeout_secs);
        let mut last_drawn_sec = u64::MAX;
        let mut dirty = true;

        loop {
            let remaining = if timer_active {
                let elapsed = start.elapsed();
                if elapsed >= timeout {
                    break;
                }
                let rem = timeout.saturating_sub(elapsed).as_secs();
                if rem != last_drawn_sec {
                    last_drawn_sec = rem;
                    dirty = true;
                }
                Some(rem)
            } else {
                None
            };

            if dirty {
                render(&mut fb, &layout, selected, mouse.x, mouse.y, remaining);
                dirty = false;
            }

            let mut pfds = [
                libc::pollfd { fd: stdin_fd, events: libc::POLLIN, revents: 0 },
                libc::pollfd {
                    fd: mouse.raw_fd().unwrap_or(-1),
                    events: libc::POLLIN,
                    revents: 0,
                },
            ];
            let nfds: libc::nfds_t = if mouse.raw_fd().is_some() { 2 } else { 1 };
            let _ = unsafe { libc::poll(pfds.as_mut_ptr(), nfds, 16) };

            let mf = mouse.poll();
            if mf.moved || mf.left_clicked {
                dirty = true;
                if mf.moved && timer_active {
                    timer_active = false;
                }
            }
            if mf.left_clicked {
                if layout.btn_continue[selected].contains(mf.x, mf.y) {
                    break;
                }
                for (idx, tile) in layout.tiles.iter().enumerate() {
                    if tile.contains(mf.x, mf.y) {
                        selected = idx;
                        timer_active = false;
                        dirty = true;
                        if mf.double_clicked {
                            drop(fb);
                            persist_choice(PROFILES[selected].id);
                            chain_to_init_if_requested(PROFILES[selected].id);
                            println!("{}", PROFILES[selected].id);
                            return;
                        }
                    }
                }
                if layout.btn_pause.contains(mf.x, mf.y) {
                    if timer_active {
                        timer_active = false;
                        dirty = true;
                    } else {
                        break;
                    }
                }
                if layout.btn_reboot.contains(mf.x, mf.y) {
                    drop(fb);
                    unsafe {
                        libc::sync();
                        libc::reboot(libc::RB_AUTOBOOT);
                    }
                    return;
                }
                if layout.btn_poweroff.contains(mf.x, mf.y) {
                    drop(fb);
                    unsafe {
                        libc::sync();
                        libc::reboot(libc::RB_POWER_OFF);
                    }
                    return;
                }
            }

            if (pfds[0].revents & libc::POLLIN) != 0 {
                let mut kbuf = [0u8; 8];
                if let Ok(n) = std::io::stdin().read(&mut kbuf) {
                    if n > 0 {
                        timer_active = false;
                        dirty = true;
                        match kbuf[0] {
                            0x0A | 0x0D => break,
                            b'1' => { selected = 0; break; }
                            b'2' => { selected = 1; break; }
                            b'3' => { selected = 2; break; }
                            b'4' => { selected = 3; break; }
                            b'h' | b'H' | b'k' | b'K' => selected = selected.saturating_sub(1),
                            b'l' | b'L' | b'j' | b'J' => selected = (selected + 1).min(PROFILES.len() - 1),
                            0x1B if n >= 3 && kbuf[1] == b'[' => match kbuf[2] {
                                b'A' | b'D' => selected = selected.saturating_sub(1),
                                b'B' | b'C' => selected = (selected + 1).min(PROFILES.len() - 1),
                                _ => {}
                            },
                            _ => {}
                        }
                    }
                }
            }
        }

        // Release DRM master & framebuffer before handing off to PID 1 init
        drop(fb);
        let chosen = PROFILES[selected].id;
        persist_choice(chosen);
        println!("{chosen}");
        chain_to_init_if_requested(chosen);
    }
}

#[cfg(not(target_os = "uefi"))]
fn main() {
    unix_app::run();
}
RIKKI_FILE_EOF_5

cat <<'RIKKI_FILE_EOF_6' > "$OUT_DIR/README.md"
# Rikki Startup Manager (`rikki-bootmgr`)

Standalone macOS-inspired dark graphite graphical boot manager for Linux (NVIDIA proprietary DRM/KMS + `mmap /dev/fb0`) and bare-metal UEFI (`rikki-bootmgr.efi`).

## Features
- **Zero 8-bit art**: Uses real anti-aliased TrueType typography (`fontdue`), analytic SDF rounded glass tiles, soft elevation shadows, vector icons, and an anti-aliased macOS cursor.
- **NVIDIA Proprietary Ready**: Drives `nvidia-drm` natively via Linux DRM/KMS dumb buffers (with `DIRTYFB` & clean `DROP_MASTER` handoff) and `mmap` `/dev/fb0` with exact RGB channel-shift detection.
- **Dual-Target**: Builds both native Linux `/sbin/rikki-bootmgr` and zero-dependency bare-metal UEFI `target/x86_64-unknown-uefi/release/rikki-bootmgr.efi`.

## Build
```bash
cargo build --release
```
RIKKI_FILE_EOF_6

echo "[rikki] Source tree ready at $OUT_DIR"

if [[ "$BUILD_TARGET" != "native" ]]; then
  BIN_DIR="$OUT_DIR/target/$BUILD_TARGET/release"
else
  BIN_DIR="$OUT_DIR/target/release"
fi

if [[ "$DO_BUILD" == "1" ]]; then
  if ! command -v cargo >/dev/null 2>&1; then
    for cargo_bin in "$HOME/.cargo/bin" "/home/${SUDO_USER:-}/.cargo/bin" "/root/.cargo/bin"; do
      if [[ -x "$cargo_bin/cargo" ]]; then
        export PATH="$cargo_bin:$PATH"
        break
      fi
    done
  fi

  if ! command -v cargo >/dev/null 2>&1; then
    echo "[rikki] cargo not found. Install Rust via https://rustup.rs and re-run with --build." >&2
    exit 1
  fi

  if [[ "$BUILD_TARGET" != "native" ]]; then
    if command -v rustup >/dev/null 2>&1; then
      echo "[rikki] Ensuring Rust target $BUILD_TARGET is installed..."
      rustup target add "$BUILD_TARGET" >/dev/null 2>&1 || true
    fi
    echo "[rikki] Building static release binaries for $BUILD_TARGET..."
    if ! cargo build --manifest-path "$OUT_DIR/Cargo.toml" --release --target "$BUILD_TARGET"; then
      echo "[rikki] hint: static musl builds may need musl-tools, or re-run with --target native." >&2
      exit 1
    fi
  else
    echo "[rikki] Building native release binaries..."
    cargo build --manifest-path "$OUT_DIR/Cargo.toml" --release
  fi

  echo "[rikki] Compiled binaries:"
  echo "  Graphical Boot Manager : $BIN_DIR/rikki-bootmgr$( [[ "$BUILD_TARGET" == *uefi* ]] && echo ".efi" || true )"
  # Also produce standalone UEFI rikki-bootmgr.efi when building natively
  if [[ "$BUILD_TARGET" != "x86_64-unknown-uefi" ]]; then
    if command -v rustup >/dev/null 2>&1; then
      echo "[rikki] Building standalone UEFI image (x86_64-unknown-uefi)..."
      rustup target add x86_64-unknown-uefi >/dev/null 2>&1 || true
      if cargo build --manifest-path "$OUT_DIR/Cargo.toml" --release --target x86_64-unknown-uefi; then
        echo "  UEFI Boot Manager      : $OUT_DIR/target/x86_64-unknown-uefi/release/rikki-bootmgr.efi"
      fi
    fi
  fi
fi

if [[ "$DO_INSTALL" == "1" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "[rikki] error: --install requires root privileges (re-run with sudo)." >&2
    exit 1
  fi
  UEFI_BIN="$OUT_DIR/target/x86_64-unknown-uefi/release/rikki-bootmgr.efi"
  if [[ ! -x "$BIN_DIR/rikki-bootmgr" && ! -f "$UEFI_BIN" ]]; then
    echo "[rikki] error: compiled boot manager binary not found. Run with --build --install." >&2
    exit 1
  fi
  echo "[rikki] Installing graphical Boot Manager..."
  mkdir -p /run/rikki
  if [[ -x "$BIN_DIR/rikki-bootmgr" ]]; then
    install -Dm755 "$BIN_DIR/rikki-bootmgr" /sbin/rikki-bootmgr
    echo "[rikki] Installed /sbin/rikki-bootmgr (macOS dark-graphite DRM/KMS + fbdev + mouse support)"
  fi
  if [[ -f "$UEFI_BIN" ]]; then
    for esp in /boot/efi /efi /boot; do
      if [[ -d "$esp/EFI" ]]; then
        install -Dm644 "$UEFI_BIN" "$esp/EFI/rikki/rikki-bootmgr.efi"
        echo "[rikki] Installed UEFI Boot Manager: $esp/EFI/rikki/rikki-bootmgr.efi"
        break
      fi
    done
  fi
fi
echo "[rikki] Done."
