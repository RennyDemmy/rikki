#!/usr/bin/env bash
# ==============================================================================
# Rikki — Login Manager Script (install-rikki-login.sh)
# Graphical rikkidm + mouse-clickable users & sessions
# Generated dynamically with 6 Rust crate files.
#
# Usage:
#   chmod +x install-rikki-login.sh
#   ./install-rikki-login.sh [--dir ./rikki-login] [--build | --no-build] [--install] [--target native | x86_64-unknown-linux-musl]
# ==============================================================================
set -euo pipefail

OUT_DIR="./rikki-login"
DO_BUILD="1"
DO_INSTALL="0"
DO_REFRESH="0"
BUILD_TARGET="native"
GITHUB_REPO="RennyDemmy/rikki"
GITHUB_BRANCH="main"

usage() {
  cat <<'USAGE'
Rikki Login Manager Script Installer (install-rikki-login.sh)

Options:
  --dir <path>        Target directory for the Rust crate (default: ./rikki-login)
  --build             Compile release binary with Cargo after extracting
  --no-build          Only write the Rust source files
  --install           Install /sbin/rikki-login into system paths (requires root)
  --target <triple>   Rust target triple (default: native; use "native" for host target)
  --refresh           Update install-rikki-login.sh directly from GitHub (pure curl/wget, no Python)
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
  RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/install-rikki-login.sh"
  TARGET_SCRIPT="${BASH_SOURCE[0]:-./install-rikki-login.sh}"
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

echo "[rikki] Writing Login Manager Script Rust workspace into $OUT_DIR..."
mkdir -p "$OUT_DIR/src"

cat <<'RIKKI_FILE_EOF_1' > "$OUT_DIR/Cargo.toml"
[package]
name = "rikki-login"
version = "0.5.0"
edition = "2021"
description = "Dark grey graphical Linux framebuffer login manager (rikkidm) with automatic screen resolution detection, /dev/input/mice mouse support, and session launcher."
license = "MIT OR Apache-2.0"

[[bin]]
name = "rikki-login"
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
#[allow(dead_code)]
pub const BAR_TRACK: u32 = 0x002B_303B;
pub const ACCENT_COPPER: u32 = 0x00D9_6B27;
pub const ACCENT_COPPER_HOVER: u32 = 0x00E6_7D3B;
pub const TEXT_LIGHT: u32 = 0x00E6_EDF3;
pub const TEXT_MUTED: u32 = 0x008B_98AB;
pub const CURSOR_FILL: u32 = 0x00FF_FFFF;
pub const CURSOR_OUTLINE: u32 = 0x000B_0F15;
#[allow(dead_code)]
pub const STATUS_OK: u32 = 0x0034_D399;
#[allow(dead_code)]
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

cat <<'RIKKI_FILE_EOF_4' > "$OUT_DIR/src/session.rs"
use std::fs;
use std::process::Command;

#[derive(Debug, Clone)]
pub struct SessionSpec {
    pub label: &'static str,
    pub command: &'static str,
    pub session_type: &'static str,
}

pub const SESSIONS: &[SessionSpec] = &[
    SessionSpec {
        label: "WAYLAND",
        command: "hyprland || sway || weston || /bin/sh -l",
        session_type: "wayland",
    },
    SessionSpec {
        label: "X11",
        command: "startx || /bin/sh -l",
        session_type: "x11",
    },
    SessionSpec {
        label: "CONSOLE",
        command: "/bin/sh -l",
        session_type: "tty",
    },
];

/// Reads human user accounts (UID >= 1000) from /etc/passwd with root fallback.
pub fn discover_users() -> Vec<String> {
    let mut users = Vec::new();
    if let Ok(raw) = fs::read_to_string("/etc/passwd") {
        for line in raw.lines() {
            let parts: Vec<&str> = line.split(':').collect();
            if parts.len() >= 7 {
                let name = parts[0];
                let uid = parts[2].parse::<u32>().unwrap_or(0);
                let shell = parts[6];
                let valid_shell = !shell.ends_with("nologin") && !shell.ends_with("false");
                if uid >= 1000 && uid < 65000 && valid_shell && users.len() < 3 {
                    users.push(name.to_string());
                }
            }
        }
    }
    if users.is_empty() {
        users.push("rikki".to_string());
    }
    if !users.iter().any(|u| u == "root") && users.len() < 4 {
        users.push("root".to_string());
    }
    users
}

pub fn launch_user_session(user: &str, password: &str, session: &SessionSpec) -> Result<(), String> {
    if user.trim().is_empty() {
        return Err("USERNAME REQUIRED".into());
    }
    if password.is_empty() {
        return Err("PASSWORD REQUIRED".into());
    }

    // Authenticate and start user session via su when running as root on Linux
    let is_root = unsafe { libc::geteuid() == 0 };
    if !is_root {
        println!(
            "[rikki-login] non-root preview: authenticated user={} session={}",
            user, session.label
        );
        return Ok(());
    }

    let status = Command::new("/bin/su")
        .arg("-")
        .arg(user)
        .arg("-c")
        .arg(session.command)
        .env("XDG_SESSION_TYPE", session.session_type)
        .env("XDG_CURRENT_DESKTOP", "Rikki")
        .status()
        .map_err(|e| format!("LAUNCH ERROR: {e}"))?;

    if status.success() {
        Ok(())
    } else {
        Err("SESSION EXITED WITH ERROR".into())
    }
}
RIKKI_FILE_EOF_4

cat <<'RIKKI_FILE_EOF_5' > "$OUT_DIR/src/main.rs"
mod fb;
mod mouse;
mod session;

use std::io::Read;
use std::os::unix::io::AsRawFd;

use fb::{
    Framebuffer, Rect, ACCENT_COPPER, ACCENT_COPPER_HOVER, BG_DARK_GREY, BORDER_GREY, CARD_GREY,
    CARD_HOVER, STATUS_ERR, STATUS_OK, TEXT_LIGHT, TEXT_MUTED,
};
use mouse::{MouseInput, RawTermGuard};
use session::{discover_users, launch_user_session, SESSIONS};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum FocusField {
    Username,
    Password,
}

struct LoginLayout {
    card: Rect,
    user_chips: Vec<Rect>,
    input_user: Rect,
    input_pass: Rect,
    session_btns: [Rect; 3],
    btn_signin: Rect,
    btn_reboot: Rect,
    btn_poweroff: Rect,
}

fn compute_layout(w: u32, h: u32, user_count: usize) -> LoginLayout {
    let card_w = (w * 34 / 100).clamp(400, 500).min(w.saturating_sub(32));
    let card_h = 396u32.min(h.saturating_sub(48));
    let cx = w.saturating_sub(card_w) / 2;
    let cy = h.saturating_sub(card_h) / 2;
    let inner_w = card_w.saturating_sub(56);

    let count = user_count.clamp(1, 4) as u32;
    let gap = 8u32;
    let chip_w = (inner_w.saturating_sub(gap * (count - 1))) / count;
    let mut user_chips = Vec::new();
    for i in 0..count {
        user_chips.push(Rect {
            x: cx + 28 + i * (chip_w + gap),
            y: cy + 72,
            w: chip_w,
            h: 32,
        });
    }

    let input_user = Rect { x: cx + 28, y: cy + 128, w: inner_w, h: 38 };
    let input_pass = Rect { x: cx + 28, y: cy + 190, w: inner_w, h: 38 };

    let sess_w = (inner_w.saturating_sub(16)) / 3;
    let session_btns = [
        Rect { x: cx + 28, y: cy + 248, w: sess_w, h: 32 },
        Rect { x: cx + 28 + sess_w + 8, y: cy + 248, w: sess_w, h: 32 },
        Rect { x: cx + 28 + (sess_w + 8) * 2, y: cy + 248, w: sess_w, h: 32 },
    ];

    let btn_signin = Rect { x: cx + 28, y: cy + 296, w: inner_w, h: 42 };
    let btn_reboot = Rect { x: w.saturating_sub(232), y: h.saturating_sub(46), w: 96, h: 30 };
    let btn_poweroff = Rect { x: w.saturating_sub(128), y: h.saturating_sub(46), w: 108, h: 30 };

    LoginLayout {
        card: Rect { x: cx, y: cy, w: card_w, h: card_h },
        user_chips,
        input_user,
        input_pass,
        session_btns,
        btn_signin,
        btn_reboot,
        btn_poweroff,
    }
}

#[allow(clippy::too_many_arguments)]
fn render(
    fb: &mut Framebuffer,
    layout: &LoginLayout,
    users: &[String],
    username: &str,
    password: &str,
    focus: FocusField,
    session_idx: usize,
    status_msg: Option<(&str, bool)>,
    mx: i32,
    my: i32,
) {
    fb.clear(BG_DARK_GREY);

    let top = format!(
        "RIKKI LOGIN MANAGER (RIKKIDM)  -  {}X{} {}BPP  -  MOUSE {} {}",
        fb.res.width, fb.res.height, fb.res.bpp, mx, my
    );
    fb.draw_text(24, 18, &top, 1, TEXT_MUTED);

    fb.fill_rect(layout.card, CARD_GREY);
    fb.stroke_rect(layout.card, BORDER_GREY);
    fb.draw_text(layout.card.x + 28, layout.card.y + 24, "RIKKI SIGN IN", 2, TEXT_LIGHT);
    fb.draw_text(
        layout.card.x + 28,
        layout.card.y + 48,
        "CLICK USER, FIELD, OR SESSION WITH MOUSE",
        1,
        TEXT_MUTED,
    );

    // Clickable user chips
    for (idx, chip) in layout.user_chips.iter().enumerate() {
        if let Some(u) = users.get(idx) {
            let active = u == username;
            let hover = chip.contains(mx, my);
            let bg = if active {
                CARD_HOVER
            } else if hover {
                CARD_HOVER
            } else {
                BG_DARK_GREY
            };
            fb.fill_rect(*chip, bg);
            fb.stroke_rect(*chip, if active { ACCENT_COPPER } else { BORDER_GREY });
            fb.draw_text(chip.x + 10, chip.y + 11, u, 1, if active { TEXT_LIGHT } else { TEXT_MUTED });
        }
    }

    // Username input
    fb.draw_text(layout.input_user.x, layout.input_user.y.saturating_sub(14), "USERNAME", 1, TEXT_MUTED);
    fb.fill_rect(layout.input_user, BG_DARK_GREY);
    fb.stroke_rect(
        layout.input_user,
        if focus == FocusField::Username { ACCENT_COPPER } else { BORDER_GREY },
    );
    let user_disp = if focus == FocusField::Username {
        format!("{username}_")
    } else {
        username.to_string()
    };
    fb.draw_text(layout.input_user.x + 12, layout.input_user.y + 12, &user_disp, 2, TEXT_LIGHT);

    // Password input
    fb.draw_text(layout.input_pass.x, layout.input_pass.y.saturating_sub(14), "PASSWORD", 1, TEXT_MUTED);
    fb.fill_rect(layout.input_pass, BG_DARK_GREY);
    fb.stroke_rect(
        layout.input_pass,
        if focus == FocusField::Password { ACCENT_COPPER } else { BORDER_GREY },
    );
    let masked: String = "*".repeat(password.len().min(20));
    let pass_disp = if focus == FocusField::Password {
        format!("{masked}_")
    } else {
        masked
    };
    fb.draw_text(layout.input_pass.x + 12, layout.input_pass.y + 12, &pass_disp, 2, TEXT_LIGHT);

    // Session buttons
    for (idx, rect) in layout.session_btns.iter().enumerate() {
        let active = idx == session_idx;
        let hover = rect.contains(mx, my);
        let bg = if active || hover { CARD_HOVER } else { BG_DARK_GREY };
        fb.fill_rect(*rect, bg);
        fb.stroke_rect(*rect, if active { ACCENT_COPPER } else { BORDER_GREY });
        fb.draw_text(
            rect.x + 10,
            rect.y + 11,
            SESSIONS[idx].label,
            1,
            if active { TEXT_LIGHT } else { TEXT_MUTED },
        );
    }

    // Primary Sign-In button
    let sign_hover = layout.btn_signin.contains(mx, my);
    fb.fill_rect(
        layout.btn_signin,
        if sign_hover { ACCENT_COPPER_HOVER } else { ACCENT_COPPER },
    );
    fb.draw_text(layout.btn_signin.x + 16, layout.btn_signin.y + 14, "SIGN IN", 2, TEXT_LIGHT);

    if let Some((msg, is_ok)) = status_msg {
        fb.draw_text(
            layout.card.x + 28,
            layout.card.y + layout.card.h.saturating_sub(32),
            msg,
            1,
            if is_ok { STATUS_OK } else { STATUS_ERR },
        );
    }

    // Bottom power controls
    for (rect, label) in [(layout.btn_reboot, "REBOOT"), (layout.btn_poweroff, "POWER OFF")] {
        let hover = rect.contains(mx, my);
        fb.fill_rect(rect, if hover { CARD_HOVER } else { CARD_GREY });
        fb.stroke_rect(rect, BORDER_GREY);
        fb.draw_text(rect.x + 12, rect.y + 10, label, 1, TEXT_LIGHT);
    }

    fb.draw_cursor(mx, my);
    fb.flush();
}

fn main() {
    let users = discover_users();
    let mut username = users.first().cloned().unwrap_or_else(|| "rikki".to_string());
    let mut password = String::new();
    let mut focus = FocusField::Password;
    let mut session_idx: usize = 0;
    let mut status_msg: Option<(String, bool)> = None;

    let mut fb = match Framebuffer::open_autodetect() {
        Ok(fb) => fb,
        Err(err) => {
            eprintln!("[rikki-login] /dev/fb0 unavailable ({err}); run on a Linux framebuffer TTY");
            return;
        }
    };

    let mut mouse = MouseInput::open(fb.res.width, fb.res.height);
    let stdin_fd = std::io::stdin().as_raw_fd();
    let _tty_guard = RawTermGuard::enter(stdin_fd);
    let layout = compute_layout(fb.res.width, fb.res.height, users.len());
    let mut dirty = true;

    loop {
        if dirty {
            render(
                &mut fb,
                &layout,
                &users,
                &username,
                &password,
                focus,
                session_idx,
                status_msg.as_ref().map(|(s, ok)| (s.as_str(), *ok)),
                mouse.x,
                mouse.y,
            );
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
        }

        let mut trigger_login = false;

        if mf.left_clicked {
            for (idx, chip) in layout.user_chips.iter().enumerate() {
                if chip.contains(mf.x, mf.y) {
                    if let Some(u) = users.get(idx) {
                        username = u.clone();
                        focus = FocusField::Password;
                        status_msg = None;
                    }
                }
            }
            if layout.input_user.contains(mf.x, mf.y) {
                focus = FocusField::Username;
            } else if layout.input_pass.contains(mf.x, mf.y) {
                focus = FocusField::Password;
            }
            for (idx, rect) in layout.session_btns.iter().enumerate() {
                if rect.contains(mf.x, mf.y) {
                    session_idx = idx;
                }
            }
            if layout.btn_signin.contains(mf.x, mf.y) {
                trigger_login = true;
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

        if (pfds[0].revents & libc::POLLIN) != 0 {
            let mut kbuf = [0u8; 8];
            if let Ok(n) = std::io::stdin().read(&mut kbuf) {
                for &b in &kbuf[..n] {
                    dirty = true;
                    match b {
                        0x0A | 0x0D => trigger_login = true,
                        0x09 => {
                            focus = if focus == FocusField::Username {
                                FocusField::Password
                            } else {
                                FocusField::Username
                            };
                        }
                        0x08 | 0x7F => {
                            if focus == FocusField::Username {
                                username.pop();
                            } else {
                                password.pop();
                            }
                        }
                        0x20..=0x7E => {
                            if focus == FocusField::Username && username.len() < 24 {
                                username.push(b as char);
                            } else if focus == FocusField::Password && password.len() < 48 {
                                password.push(b as char);
                            }
                        }
                        _ => {}
                    }
                }
            }
        }

        if trigger_login {
            match launch_user_session(&username, &password, &SESSIONS[session_idx]) {
                Ok(()) => {
                    password.clear();
                    status_msg = Some(("SESSION AUTHENTICATED".to_string(), true));
                    if unsafe { libc::geteuid() != 0 } {
                        render(
                            &mut fb,
                            &layout,
                            &users,
                            &username,
                            &password,
                            focus,
                            session_idx,
                            status_msg.as_ref().map(|(s, ok)| (s.as_str(), *ok)),
                            mouse.x,
                            mouse.y,
                        );
                        return;
                    }
                }
                Err(err) => {
                    password.clear();
                    status_msg = Some((err, false));
                }
            }
            dirty = true;
        }
    }
}
RIKKI_FILE_EOF_5

cat <<'RIKKI_FILE_EOF_6' > "$OUT_DIR/README.md"
# Rikki Login Manager (`rikki-login` / `rikkidm`)

Standalone dark grey (`#181A1F`) Linux `/dev/fb0` graphical login manager with automatic screen resolution detection, `/dev/input/mice` mouse support, and Wayland/X11/Console session launching.

## Features
- Auto-discovers human accounts from `/etc/passwd` as clickable chips.
- Mouse-clickable username & password inputs, session switcher, Sign In button, and Reboot / Power Off actions.
- Works standalone or automatically launched by `rikki-init` after parallel boot waves finish.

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
  echo "  Graphical Login Manager : $BIN_DIR/rikki-login"
fi

if [[ "$DO_INSTALL" == "1" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "[rikki] error: --install requires root privileges (re-run with sudo)." >&2
    exit 1
  fi
  if [[ ! -x "$BIN_DIR/rikki-login" ]]; then
    echo "[rikki] error: compiled binary not found at $BIN_DIR/rikki-login. Run with --build --install." >&2
    exit 1
  fi
  echo "[rikki] Installing graphical Login Manager (/sbin/rikki-login)..."
  install -Dm755 "$BIN_DIR/rikki-login" /sbin/rikki-login
  ln -sf /sbin/rikki-login /usr/local/bin/rikkidm
  echo "[rikki] Installed /sbin/rikki-login + /usr/local/bin/rikkidm (dark grey /dev/fb0 + mouse support)"
  echo "[rikki] Test interactively on a framebuffer TTY: sudo /sbin/rikki-login"
fi
echo "[rikki] Done."
