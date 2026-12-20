#!/usr/bin/env bash
# ==============================================================================
# Rikki — Boot Manager Script (install-rikki-bootmgr.sh)
# Graphical /dev/fb0 menu + /dev/input/mice cursor
# Generated dynamically with 5 Rust crate files.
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
version = "0.5.0"
edition = "2021"
description = "Dark grey graphical Linux framebuffer boot manager with automatic screen resolution detection and /dev/input/mice mouse support."
license = "MIT OR Apache-2.0"

[[bin]]
name = "rikki-bootmgr"
path = "src/main.rs"

[dependencies]
libc = "0.2"

[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
strip = "symbols"
panic = "abort"
RIKKI_FILE_EOF_1

cat <<'RIKKI_FILE_EOF_2' > "$OUT_DIR/src/fb.rs"
use std::fs::{self, OpenOptions};
use std::io::{Seek, SeekFrom, Write};
use std::os::unix::io::AsRawFd;

const FBIOGET_VSCREENINFO: u64 = 0x4600;
const FBIOGET_FSCREENINFO: u64 = 0x4602;

pub const BG_DARK_GREY: u32 = 0x0018_1A1F;
pub const CARD_GREY: u32 = 0x0022_262E;
pub const CARD_HOVER: u32 = 0x002B_303B;
pub const BORDER_GREY: u32 = 0x0033_3946;
pub const BAR_TRACK: u32 = 0x002B_303B;
pub const ACCENT_COPPER: u32 = 0x00D9_6B27;
pub const ACCENT_COPPER_HOVER: u32 = 0x00E6_7D3B;
pub const TEXT_LIGHT: u32 = 0x00E6_EDF3;
pub const TEXT_MUTED: u32 = 0x008B_98AB;
pub const CURSOR_FILL: u32 = 0x00FF_FFFF;
pub const CURSOR_OUTLINE: u32 = 0x000B_0F15;
pub const STATUS_OK: u32 = 0x0034_D399;
pub const STATUS_ERR: u32 = 0x00F8_7171;

#[repr(C)]
struct FbVarScreenInfo {
    xres: u32,
    yres: u32,
    xres_virtual: u32,
    yres_virtual: u32,
    xoffset: u32,
    yoffset: u32,
    bits_per_pixel: u32,
    _padding: [u32; 33],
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
            _padding: [0u32; 33],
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
}

pub struct Framebuffer {
    fb_file: fs::File,
    pub res: DisplayResolution,
    backbuffer: Vec<u32>,
}

impl Framebuffer {
    pub fn open_autodetect() -> Result<Self, std::io::Error> {
        let fb_file = OpenOptions::new().read(true).write(true).open("/dev/fb0")?;
        let res = Self::detect_resolution(fb_file.as_raw_fd());
        let pixel_count = (res.width as usize).saturating_mul(res.height as usize);
        Ok(Self {
            fb_file,
            res,
            backbuffer: vec![BG_DARK_GREY; pixel_count],
        })
    }

    fn detect_resolution(fd: i32) -> DisplayResolution {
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
            return DisplayResolution {
                width: var_info.xres,
                height: var_info.yres,
                bpp,
                line_length,
            };
        }

        if let Ok(raw) = fs::read_to_string("/sys/class/graphics/fb0/virtual_size") {
            let parts: Vec<u32> = raw
                .trim()
                .split(',')
                .filter_map(|v| v.parse::<u32>().ok())
                .collect();
            if parts.len() == 2 && parts[0] >= 640 && parts[1] >= 480 {
                return DisplayResolution {
                    width: parts[0],
                    height: parts[1],
                    bpp: 32,
                    line_length: parts[0].saturating_mul(4),
                };
            }
        }

        DisplayResolution {
            width: 1920,
            height: 1080,
            bpp: 32,
            line_length: 1920 * 4,
        }
    }

    pub fn clear(&mut self, color: u32) {
        self.backbuffer.fill(color);
    }

    pub fn put_pixel(&mut self, x: i32, y: i32, color: u32) {
        if x < 0 || y < 0 {
            return;
        }
        let ux = x as u32;
        let uy = y as u32;
        if ux < self.res.width && uy < self.res.height {
            let idx = (uy as usize)
                .saturating_mul(self.res.width as usize)
                .saturating_add(ux as usize);
            if idx < self.backbuffer.len() {
                self.backbuffer[idx] = color;
            }
        }
    }

    pub fn fill_rect(&mut self, r: Rect, color: u32) {
        let max_x = r.x.saturating_add(r.w).min(self.res.width);
        let max_y = r.y.saturating_add(r.h).min(self.res.height);
        for row in r.y..max_y {
            let start = (row as usize)
                .saturating_mul(self.res.width as usize)
                .saturating_add(r.x as usize);
            let end = (row as usize)
                .saturating_mul(self.res.width as usize)
                .saturating_add(max_x as usize);
            if start <= end && end <= self.backbuffer.len() {
                self.backbuffer[start..end].fill(color);
            }
        }
    }

    pub fn stroke_rect(&mut self, r: Rect, color: u32) {
        self.fill_rect(Rect { x: r.x, y: r.y, w: r.w, h: 1 }, color);
        self.fill_rect(
            Rect { x: r.x, y: r.y.saturating_add(r.h.saturating_sub(1)), w: r.w, h: 1 },
            color,
        );
        self.fill_rect(Rect { x: r.x, y: r.y, w: 1, h: r.h }, color);
        self.fill_rect(
            Rect { x: r.x.saturating_add(r.w.saturating_sub(1)), y: r.y, w: 1, h: r.h },
            color,
        );
    }

    pub fn draw_text(&mut self, x: u32, y: u32, text: &str, scale: u32, color: u32) {
        let mut cursor_x = x;
        let step = 6u32.saturating_mul(scale);
        for ch in text.chars() {
            let glyph = glyph_5x7(ch);
            for (row_idx, &bits) in glyph.iter().enumerate() {
                for col_idx in 0..5u32 {
                    if (bits >> (4 - col_idx)) & 1 == 1 {
                        self.fill_rect(
                            Rect {
                                x: cursor_x.saturating_add(col_idx.saturating_mul(scale)),
                                y: y.saturating_add((row_idx as u32).saturating_mul(scale)),
                                w: scale,
                                h: scale,
                            },
                            color,
                        );
                    }
                }
            }
            cursor_x = cursor_x.saturating_add(step);
        }
    }

    /// Renders a crisp software mouse arrow cursor with dark outline for /dev/fb0.
    pub fn draw_cursor(&mut self, x: i32, y: i32) {
        const CURSOR: [&str; 16] = [
            "X...........",
            "XX..........",
            "X#X.........",
            "X##X........",
            "X###X.......",
            "X####X......",
            "X#####X.....",
            "X######X....",
            "X#######X...",
            "X########X..",
            "X#####XXXXX.",
            "X##X##X.....",
            "X#X.X##X....",
            "XX..X##X....",
            "X....X##X...",
            ".....XXXX...",
        ];
        for (dy, row) in CURSOR.iter().enumerate() {
            for (dx, ch) in row.bytes().enumerate() {
                match ch {
                    b'X' => self.put_pixel(x + dx as i32, y + dy as i32, CURSOR_OUTLINE),
                    b'#' => self.put_pixel(x + dx as i32, y + dy as i32, CURSOR_FILL),
                    _ => {}
                }
            }
        }
    }

    pub fn flush(&mut self) {
        let _ = self.fb_file.seek(SeekFrom::Start(0));
        let w = self.res.width as usize;
        let h = self.res.height as usize;
        let stride = self.res.line_length as usize;

        if self.res.bpp == 32 && stride == w * 4 {
            let bytes = unsafe {
                std::slice::from_raw_parts(
                    self.backbuffer.as_ptr() as *const u8,
                    self.backbuffer.len() * std::mem::size_of::<u32>(),
                )
            };
            let _ = self.fb_file.write_all(bytes);
            return;
        }

        let mut out = vec![0u8; stride.saturating_mul(h)];
        for row in 0..h {
            let row_off = row * stride;
            for col in 0..w {
                let px = self.backbuffer[row * w + col];
                let r = ((px >> 16) & 0xFF) as u8;
                let g = ((px >> 8) & 0xFF) as u8;
                let b = (px & 0xFF) as u8;
                match self.res.bpp {
                    16 => {
                        let off = row_off + col * 2;
                        if off + 1 < out.len() {
                            let rgb565: u16 = (((r as u16) >> 3) << 11)
                                | (((g as u16) >> 2) << 5)
                                | ((b as u16) >> 3);
                            let le = rgb565.to_le_bytes();
                            out[off] = le[0];
                            out[off + 1] = le[1];
                        }
                    }
                    24 => {
                        let off = row_off + col * 3;
                        if off + 2 < out.len() {
                            out[off] = b;
                            out[off + 1] = g;
                            out[off + 2] = r;
                        }
                    }
                    _ => {
                        let off = row_off + col * 4;
                        if off + 3 < out.len() {
                            out[off] = b;
                            out[off + 1] = g;
                            out[off + 2] = r;
                            out[off + 3] = 0;
                        }
                    }
                }
            }
        }
        let _ = self.fb_file.write_all(&out);
    }
}

fn glyph_5x7(ch: char) -> [u8; 7] {
    match ch.to_ascii_uppercase() {
        'A' => [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'B' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        'C' => [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        'D' => [0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100],
        'E' => [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        'F' => [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        'G' => [0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01110],
        'H' => [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        'I' => [0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        'J' => [0b00111, 0b00010, 0b00010, 0b00010, 0b10010, 0b10010, 0b01100],
        'K' => [0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        'L' => [0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        'M' => [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        'N' => [0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001],
        'O' => [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'P' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        'Q' => [0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101],
        'R' => [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        'S' => [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        'T' => [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        'U' => [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        'V' => [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        'W' => [0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001],
        'X' => [0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        'Y' => [0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100],
        'Z' => [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        '0' => [0b01110, 0b10011, 0b10101, 0b10101, 0b11001, 0b10001, 0b01110],
        '1' => [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        '2' => [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
        '3' => [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
        '4' => [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        '5' => [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        '6' => [0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110],
        '7' => [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        '8' => [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        '9' => [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110],
        '.' => [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100],
        ':' => [0b00000, 0b01100, 0b01100, 0b00000, 0b01100, 0b01100, 0b00000],
        '-' => [0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000],
        '+' => [0b00000, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0b00000],
        '/' => [0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000],
        '%' => [0b11001, 0b11010, 0b00010, 0b00100, 0b01000, 0b01011, 0b10011],
        '*' => [0b00000, 0b10101, 0b01110, 0b11111, 0b01110, 0b10101, 0b00000],
        '_' => [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b11111],
        '@' => [0b01110, 0b10001, 0b10111, 0b10101, 0b10110, 0b10000, 0b01110],
        '(' => [0b00010, 0b00100, 0b01000, 0b01000, 0b01000, 0b00100, 0b00010],
        ')' => [0b01000, 0b00100, 0b00010, 0b00010, 0b00010, 0b00100, 0b01000],
        _ => [0; 7],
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
pub struct RawTermGuard {
    fd: i32,
    original: Option<libc::termios>,
}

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

cat <<'RIKKI_FILE_EOF_4' > "$OUT_DIR/src/main.rs"
mod fb;
mod mouse;

use std::fs;
use std::io::Read;
use std::os::unix::io::AsRawFd;
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::Command;
use std::time::{Duration, Instant};

use fb::{
    Framebuffer, Rect, ACCENT_COPPER, ACCENT_COPPER_HOVER, BG_DARK_GREY, BORDER_GREY, CARD_GREY,
    CARD_HOVER, TEXT_LIGHT, TEXT_MUTED,
};
use mouse::{MouseInput, RawTermGuard};

struct BootProfile {
    id: &'static str,
    title: &'static str,
    subtitle: &'static str,
}

const PROFILES: &[BootProfile] = &[
    BootProfile {
        id: "fast-boot",
        title: "1. RIKKI FAST PARALLEL BOOT",
        subtitle: "KAHN DAG + CGROUP V2 + SYSTEMD SHIM",
    },
    BootProfile {
        id: "systemd-compat",
        title: "2. RIKKI + SYSTEMD COMPAT MODE",
        subtitle: "STRICT /ETC/SYSTEMD/SYSTEM + SD_NOTIFY",
    },
    BootProfile {
        id: "vault-prompt",
        title: "3. ENCRYPTED VAULT PROMPT",
        subtitle: "HOLD SEALED .TOML.ENC UNTIL PASSPHRASE",
    },
    BootProfile {
        id: "recovery",
        title: "4. RECOVERY SHELL (SINGLE USER)",
        subtitle: "MINIMAL MOUNTS + EMERGENCY CONSOLE",
    },
];

struct Layout {
    card: Rect,
    rows: [Rect; 4],
    btn_boot: Rect,
    btn_pause: Rect,
    btn_reboot: Rect,
    btn_poweroff: Rect,
}

fn compute_layout(w: u32, h: u32) -> Layout {
    let card_w = (w * 54 / 100).clamp(540, 820).min(w.saturating_sub(32));
    let card_h = 400u32.min(h.saturating_sub(48));
    let cx = w.saturating_sub(card_w) / 2;
    let cy = h.saturating_sub(card_h) / 2;

    let row_w = card_w.saturating_sub(48);
    let rows = [
        Rect { x: cx + 24, y: cy + 80, w: row_w, h: 52 },
        Rect { x: cx + 24, y: cy + 140, w: row_w, h: 52 },
        Rect { x: cx + 24, y: cy + 200, w: row_w, h: 52 },
        Rect { x: cx + 24, y: cy + 260, w: row_w, h: 52 },
    ];

    let btn_y = cy + card_h.saturating_sub(60);
    let btn_boot = Rect {
        x: cx + card_w.saturating_sub(184),
        y: btn_y,
        w: 160,
        h: 36,
    };
    let btn_pause = Rect {
        x: btn_boot.x.saturating_sub(136),
        y: btn_y,
        w: 124,
        h: 36,
    };
    let btn_reboot = Rect { x: cx + 24, y: btn_y, w: 96, h: 36 };
    let btn_poweroff = Rect { x: cx + 130, y: btn_y, w: 112, h: 36 };

    Layout {
        card: Rect { x: cx, y: cy, w: card_w, h: card_h },
        rows,
        btn_boot,
        btn_pause,
        btn_reboot,
        btn_poweroff,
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
    fb.clear(BG_DARK_GREY);

    // Top bar
    let header = format!(
        "RIKKI BOOT MANAGER  -  {}X{} {}BPP  -  MOUSE {} {}",
        fb.res.width, fb.res.height, fb.res.bpp, mx, my
    );
    fb.draw_text(24, 18, &header, 1, TEXT_MUTED);

    // Main dark grey card
    fb.fill_rect(layout.card, CARD_GREY);
    fb.stroke_rect(layout.card, BORDER_GREY);
    fb.draw_text(layout.card.x + 24, layout.card.y + 22, "RIKKI BOOT MANAGER", 2, TEXT_LIGHT);

    let sub = match countdown {
        Some(sec) => format!("AUTO-BOOT IN {}S (MOVE MOUSE OR CLICK TO PAUSE)", sec),
        None => "MANUAL SELECTION - CLICK ENTRY OR PRESS ENTER".to_string(),
    };
    fb.draw_text(layout.card.x + 24, layout.card.y + 48, &sub, 1, TEXT_MUTED);

    // Boot entry rows
    for (idx, profile) in PROFILES.iter().enumerate() {
        let row = layout.rows[idx];
        let is_sel = idx == selected;
        let is_hover = row.contains(mx, my);
        let bg = if is_sel {
            ACCENT_COPPER
        } else if is_hover {
            CARD_HOVER
        } else {
            BG_DARK_GREY
        };
        fb.fill_rect(row, bg);
        fb.stroke_rect(row, if is_sel { ACCENT_COPPER_HOVER } else { BORDER_GREY });
        fb.draw_text(
            row.x + 14,
            row.y + 10,
            profile.title,
            2,
            if is_sel || is_hover { TEXT_LIGHT } else { TEXT_MUTED },
        );
        fb.draw_text(
            row.x + 14,
            row.y + 32,
            profile.subtitle,
            1,
            if is_sel { TEXT_LIGHT } else { TEXT_MUTED },
        );
    }

    // Footer buttons
    let draw_btn = |fb: &mut Framebuffer, r: Rect, label: &str, primary: bool| {
        let hover = r.contains(mx, my);
        let bg = if primary {
            if hover { ACCENT_COPPER_HOVER } else { ACCENT_COPPER }
        } else if hover {
            CARD_HOVER
        } else {
            BG_DARK_GREY
        };
        fb.fill_rect(r, bg);
        fb.stroke_rect(r, BORDER_GREY);
        fb.draw_text(r.x + 12, r.y + 12, label, 1, TEXT_LIGHT);
    };

    draw_btn(fb, layout.btn_reboot, "REBOOT", false);
    draw_btn(fb, layout.btn_poweroff, "POWER OFF", false);
    draw_btn(
        fb,
        layout.btn_pause,
        if countdown.is_some() { "PAUSE TIMER" } else { "PAUSED" },
        false,
    );
    draw_btn(fb, layout.btn_boot, "BOOT SELECTED", true);

    // Software mouse cursor on top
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

fn main() {
    let timeout_secs: u64 = std::env::var("RIKKI_BOOT_TIMEOUT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(5);

    let mut fb = match Framebuffer::open_autodetect() {
        Ok(fb) => fb,
        Err(err) => {
            eprintln!("[rikki-bootmgr] /dev/fb0 unavailable ({err}); defaulting to fast-boot");
            persist_choice(PROFILES[0].id);
            chain_to_init_if_requested(PROFILES[0].id);
            return;
        }
    };

    let mut mouse = MouseInput::open(fb.res.width, fb.res.height);
    let stdin_fd = std::io::stdin().as_raw_fd();
    let _tty_guard = RawTermGuard::enter(stdin_fd);
    let layout = compute_layout(fb.res.width, fb.res.height);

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

        // Poll stdin + /dev/input/mice together at ~60fps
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

        // Mouse input handling
        let mf = mouse.poll();
        if mf.moved || mf.left_clicked {
            dirty = true;
            if mf.moved && timer_active {
                timer_active = false;
            }
        }
        if mf.left_clicked {
            for (idx, row) in layout.rows.iter().enumerate() {
                if row.contains(mf.x, mf.y) {
                    selected = idx;
                    timer_active = false;
                    dirty = true;
                    if mf.double_clicked {
                        persist_choice(PROFILES[selected].id);
                        chain_to_init_if_requested(PROFILES[selected].id);
                        println!("{}", PROFILES[selected].id);
                        return;
                    }
                }
            }
            if layout.btn_boot.contains(mf.x, mf.y) {
                break;
            }
            if layout.btn_pause.contains(mf.x, mf.y) {
                timer_active = false;
                dirty = true;
            }
            if layout.btn_reboot.contains(mf.x, mf.y) {
                unsafe {
                    libc::sync();
                    libc::reboot(libc::RB_AUTOBOOT);
                }
                return;
            }
            if layout.btn_poweroff.contains(mf.x, mf.y) {
                unsafe {
                    libc::sync();
                    libc::reboot(libc::RB_POWER_OFF);
                }
                return;
            }
        }

        // Keyboard input handling
        if (pfds[0].revents & libc::POLLIN) != 0 {
            let mut kbuf = [0u8; 8];
            if let Ok(n) = std::io::stdin().read(&mut kbuf) {
                if n > 0 {
                    timer_active = false;
                    dirty = true;
                    match kbuf[0] {
                        0x0A | 0x0D => break,
                        b'1' => {
                            selected = 0;
                            break;
                        }
                        b'2' => {
                            selected = 1;
                            break;
                        }
                        b'3' => {
                            selected = 2;
                            break;
                        }
                        b'4' => {
                            selected = 3;
                            break;
                        }
                        b'k' | b'K' => selected = selected.saturating_sub(1),
                        b'j' | b'J' => selected = (selected + 1).min(PROFILES.len() - 1),
                        0x1B if n >= 3 && kbuf[1] == b'[' => match kbuf[2] {
                            b'A' => selected = selected.saturating_sub(1),
                            b'B' => selected = (selected + 1).min(PROFILES.len() - 1),
                            _ => {}
                        },
                        _ => {}
                    }
                }
            }
        }
    }

    let chosen = PROFILES[selected].id;
    persist_choice(chosen);
    println!("{chosen}");
    chain_to_init_if_requested(chosen);
}
RIKKI_FILE_EOF_4

cat <<'RIKKI_FILE_EOF_5' > "$OUT_DIR/README.md"
# Rikki Boot Manager (`rikki-bootmgr`)

Standalone dark grey (`#181A1F`) Linux `/dev/fb0` graphical boot manager with automatic screen resolution detection and full `/dev/input/mice` mouse support.

## Features
- Auto-detects native framebuffer resolution and row stride (`FBIOGET_VSCREENINFO` / `FBIOGET_FSCREENINFO`).
- Software mouse cursor with hover highlights, single-click selection, double-click boot, and clickable Reboot / Power Off / Pause buttons.
- Persists boot profile choice to `/run/rikki/boot-choice` and optionally chains directly into `/sbin/rikki` with `--exec-init`.

## Build
```bash
cargo build --release
```
RIKKI_FILE_EOF_5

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
  echo "  Graphical Boot Manager : $BIN_DIR/rikki-bootmgr"
fi

if [[ "$DO_INSTALL" == "1" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "[rikki] error: --install requires root privileges (re-run with sudo)." >&2
    exit 1
  fi
  if [[ ! -x "$BIN_DIR/rikki-bootmgr" ]]; then
    echo "[rikki] error: compiled binary not found at $BIN_DIR/rikki-bootmgr. Run with --build --install." >&2
    exit 1
  fi
  echo "[rikki] Installing graphical Boot Manager (/sbin/rikki-bootmgr)..."
  install -Dm755 "$BIN_DIR/rikki-bootmgr" /sbin/rikki-bootmgr
  mkdir -p /run/rikki
  echo "[rikki] Installed /sbin/rikki-bootmgr (dark grey /dev/fb0 + /dev/input/mice mouse support)"
  echo "[rikki] Test interactively on a framebuffer TTY: sudo /sbin/rikki-bootmgr"
fi
echo "[rikki] Done."
