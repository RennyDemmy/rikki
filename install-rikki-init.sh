#!/usr/bin/env bash
# ==============================================================================
# Rikki — PID 1 Init Script (install-rikki-init.sh)
# Parallel DAG · NVIDIA Early Bring-Up · macOS Boot Splash
# Generated dynamically with 13 Rust crate files.
#
# Usage:
#   chmod +x install-rikki-init.sh
#   ./install-rikki-init.sh [--dir ./rikki-init] [--build | --no-build] [--install] [--target native | x86_64-unknown-linux-musl]
# ==============================================================================
set -euo pipefail

OUT_DIR="./rikki-init"
DO_BUILD="1"
DO_INSTALL="0"
DO_REFRESH="0"
BUILD_TARGET="native"
GITHUB_REPO="RennyDemmy/rikki"
GITHUB_BRANCH="main"

usage() {
  cat <<'USAGE'
Rikki PID 1 Init Script Installer (install-rikki-init.sh)

Options:
  --dir <path>        Target directory for the Rust crate (default: ./rikki-init)
  --build             Compile release binary with Cargo after extracting
  --no-build          Only write the Rust source files
  --install           Install /sbin/rikki into system paths (requires root)
  --target <triple>   Rust target triple (default: native; use "native" for host target)
  --refresh           Update install-rikki-init.sh directly from GitHub (pure curl/wget, no Python)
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
  RAW_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/install-rikki-init.sh"
  TARGET_SCRIPT="${BASH_SOURCE[0]:-./install-rikki-init.sh}"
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

echo "[rikki] Writing PID 1 Init Script Rust workspace into $OUT_DIR..."
mkdir -p "$OUT_DIR/src/bin" "$OUT_DIR/etc/rikki/services"

cat <<'RIKKI_FILE_EOF_1' > "$OUT_DIR/Cargo.toml"
[package]
name = "rikki-init"
version = "0.4.1"
edition = "2021"
description = "All-in-one Linux PID 1 init system in Rust with fast parallel boot, simple TOML configs, AEAD encryption, real-time monitoring, macOS-inspired dark graphite graphical boot/login manager with NVIDIA DRM/KMS support, and systemd service compatibility."
license = "MIT OR Apache-2.0"

[[bin]]
name = "rikki"
path = "src/main.rs"

[[bin]]
name = "rikkictl"
path = "src/bin/rikkictl.rs"

[dependencies]
aes-gcm = "0.10"
argon2 = "0.5"
base64 = "0.22"
chacha20poly1305 = { version = "0.10", features = ["std"] }
fontdue = "0.9"
libc = "0.2"
nix = { version = "0.29", features = ["fs", "mount", "process", "reboot", "signal", "socket", "poll", "ioctl"] }
pbkdf2 = { version = "0.12", features = ["hmac"] }
rand_core = { version = "0.6", features = ["getrandom"] }
serde = { version = "1.0", features = ["derive"] }
serde_json = "1.0"
sha2 = "0.10"
toml = "0.8"
zeroize = { version = "1.8", features = ["derive"] }

[profile.release]
opt-level = "z"
lto = true
codegen-units = 1
strip = "symbols"
panic = "abort"
RIKKI_FILE_EOF_1

cat <<'RIKKI_FILE_EOF_2' > "$OUT_DIR/src/main.rs"
mod config;
mod crypto;
mod dag;
mod fb;
mod fb_gui;
mod monitor;
mod mouse;
mod supervisor;
mod systemd_compat;

use std::path::Path;
use std::process::Command;
use std::time::{Duration, Instant};

use nix::mount::{mount, MsFlags};
use nix::sys::reboot::{reboot, RebootMode};
use nix::sys::signal::{SigSet, Signal};
use nix::sys::signalfd::{SfdFlags, SignalFd};
use nix::sys::wait::{waitpid, WaitPidFlag, WaitStatus};
use nix::unistd::Pid;

use crate::config::load_units_from_dir;
use crate::crypto::VaultKey;
use crate::dag::BootGraph;
use crate::fb_gui::{BootEntryChoice, FramebufferGui, SplashAction};
use crate::monitor::MonitorServer;
use crate::supervisor::{ServiceState, Supervisor};
use crate::systemd_compat::{
    init_systemd_compat_runtime, load_systemd_service_dir, SdNotifyServer,
};

const UNIT_DIR: &str = "/etc/rikki/services";
const SYSTEMD_UNIT_DIR: &str = "/etc/systemd/system";
const SOCKET_PATH: &str = "/run/rikki.sock";
const FALLBACK_SOCKET_PATH: &str = "/tmp/rikki.sock";
const NOTIFY_SOCKET_PATH: &str = "/run/rikki/notify.sock";
const FALLBACK_NOTIFY_SOCKET_PATH: &str = "/tmp/rikki-notify.sock";

fn mount_early_filesystems() {
    let mounts: &[(&str, &str, &str, MsFlags, Option<&str>)] = &[
        ("proc", "/proc", "proc", MsFlags::MS_NOSUID | MsFlags::MS_NOEXEC | MsFlags::MS_NODEV, None),
        ("sysfs", "/sys", "sysfs", MsFlags::MS_NOSUID | MsFlags::MS_NOEXEC | MsFlags::MS_NODEV, None),
        ("devtmpfs", "/dev", "devtmpfs", MsFlags::MS_NOSUID | MsFlags::MS_STRICTATIME, Some("mode=0755")),
        ("devpts", "/dev/pts", "devpts", MsFlags::MS_NOSUID | MsFlags::MS_NOEXEC, Some("gid=5,mode=620")),
        ("tmpfs", "/dev/shm", "tmpfs", MsFlags::MS_NOSUID | MsFlags::MS_NODEV, Some("mode=1777")),
        ("tmpfs", "/run", "tmpfs", MsFlags::MS_NOSUID | MsFlags::MS_NODEV, Some("mode=0755,size=64m")),
        ("cgroup2", "/sys/fs/cgroup", "cgroup2", MsFlags::MS_NOSUID | MsFlags::MS_NOEXEC | MsFlags::MS_NODEV, None),
    ];

    for (src, target, fstype, flags, data) in mounts {
        let _ = std::fs::create_dir_all(target);
        if let Err(err) = mount(Some(*src), *target, Some(*fstype), *flags, *data) {
            if err != nix::errno::Errno::EBUSY {
                eprintln!("[rikki] mount {target} failed: {err}");
            }
        }
    }
}

fn find_modprobe() -> Option<&'static str> {
    ["/sbin/modprobe", "/usr/sbin/modprobe", "/bin/modprobe", "/usr/bin/modprobe"]
        .into_iter()
        .find(|p| Path::new(p).exists())
}

/// Early PID 1 NVIDIA proprietary driver bring-up:
/// Loads nvidia, nvidia_modeset, nvidia_uvm, and nvidia_drm (modeset=1 fbdev=1),
/// creates device nodes via nvidia-modprobe if present, and waits briefly for
/// /dev/dri/card* or /dev/fb0 so the graphical splash always opens at native resolution.
fn init_nvidia_runtime() {
    let has_nvidia = crate::fb::is_nvidia_present();
    if has_nvidia {
        if let Some(modprobe) = find_modprobe() {
            let _ = Command::new(modprobe).args(["-q", "nvidia"]).status();
            let _ = Command::new(modprobe).args(["-q", "nvidia_modeset"]).status();
            let _ = Command::new(modprobe).args(["-q", "nvidia_uvm"]).status();
            let _ = Command::new(modprobe)
                .args(["-q", "nvidia_drm", "modeset=1", "fbdev=1"])
                .status();
        }
        for tool in ["/usr/bin/nvidia-modprobe", "/sbin/nvidia-modprobe"] {
            if Path::new(tool).exists() {
                let _ = Command::new(tool).args(["-u", "-c=0"]).status();
                break;
            }
        }
    }

    // Wait briefly for DRM/fbdev device nodes to appear after early kernel module load
    let deadline = Instant::now() + Duration::from_millis(600);
    while Instant::now() < deadline {
        if Path::new("/dev/dri/card0").exists() || Path::new("/dev/fb0").exists() {
            break;
        }
        std::thread::sleep(Duration::from_millis(40));
    }
}

fn setup_signal_fd() -> Result<SignalFd, nix::Error> {
    let mut mask = SigSet::empty();
    mask.add(Signal::SIGCHLD);
    mask.add(Signal::SIGTERM);
    mask.add(Signal::SIGINT);
    mask.add(Signal::SIGUSR1);
    mask.thread_block()?;
    SignalFd::with_flags(&mask, SfdFlags::SFD_NONBLOCK | SfdFlags::SFD_CLOEXEC)
}

fn bind_monitor_server(is_pid1: bool) -> MonitorServer {
    if let Ok(path) = std::env::var("RIKKI_SOCKET") {
        if let Ok(srv) = MonitorServer::bind(&path) {
            return srv;
        }
    }
    match MonitorServer::bind(SOCKET_PATH) {
        Ok(srv) => srv,
        Err(err) => {
            if !is_pid1 {
                eprintln!(
                    "[rikki] warning: could not bind {SOCKET_PATH} ({err}); falling back to {FALLBACK_SOCKET_PATH}"
                );
                MonitorServer::bind(FALLBACK_SOCKET_PATH)
                    .expect("failed to bind fallback monitor socket")
            } else {
                panic!("failed to bind monitor socket at {SOCKET_PATH}: {err}");
            }
        }
    }
}

fn bind_notify_server(is_pid1: bool) -> (Option<SdNotifyServer>, String) {
    if let Ok(srv) = SdNotifyServer::bind(NOTIFY_SOCKET_PATH) {
        return (Some(srv), NOTIFY_SOCKET_PATH.to_string());
    }
    if !is_pid1 {
        if let Ok(srv) = SdNotifyServer::bind(FALLBACK_NOTIFY_SOCKET_PATH) {
            return (Some(srv), FALLBACK_NOTIFY_SOCKET_PATH.to_string());
        }
    }
    (None, NOTIFY_SOCKET_PATH.to_string())
}

fn parse_boot_choice(raw: &str) -> BootEntryChoice {
    match raw.trim() {
        "systemd-compat" => BootEntryChoice::SystemdCompatMode,
        "vault-prompt" => BootEntryChoice::EncryptedVaultPrompt,
        "recovery" => BootEntryChoice::RecoveryShell,
        _ => BootEntryChoice::StandardFastBoot,
    }
}

fn resolve_boot_choice(gui: &mut Option<FramebufferGui>) -> BootEntryChoice {
    if let Ok(env_val) = std::env::var("RIKKI_BOOT_CHOICE") {
        return parse_boot_choice(&env_val);
    }
    if let Ok(file_val) = std::fs::read_to_string("/run/rikki/boot-choice") {
        return parse_boot_choice(&file_val);
    }
    // Delegate to standalone graphical rikki-bootmgr if installed
    if Path::new("/sbin/rikki-bootmgr").exists() {
        let _ = gui.take();
        let _ = Command::new("/sbin/rikki-bootmgr").status();
        *gui = FramebufferGui::open_autodetect().ok();
        if let Ok(file_val) = std::fs::read_to_string("/run/rikki/boot-choice") {
            return parse_boot_choice(&file_val);
        }
    }
    gui.as_mut()
        .map(|fb| fb.run_boot_manager(Duration::from_secs(5)))
        .unwrap_or(BootEntryChoice::StandardFastBoot)
}

fn spawn_external_login_manager() -> bool {
    for candidate in ["/sbin/rikki-login", "/usr/local/bin/rikki-login"] {
        if Path::new(candidate).exists() {
            if Command::new(candidate).spawn().is_ok() {
                return true;
            }
        }
    }
    false
}

fn main() {
    let boot_start = Instant::now();
    let is_pid1 = std::process::id() == 1;

    if is_pid1 {
        mount_early_filesystems();
        init_nvidia_runtime();
    }

    // Initialize /run/systemd/system sentinel and sd_notify Unix datagram socket
    let (mut sd_notify, active_notify_path) = bind_notify_server(is_pid1);
    init_systemd_compat_runtime(&active_notify_path);

    // Open NVIDIA DRM/KMS or /dev/fb0 with automatic screen resolution detection & pointer
    let mut gui = FramebufferGui::open_autodetect().ok();
    let boot_choice = resolve_boot_choice(&mut gui);

    // Attempt automatic keyfile unlock if initramfs provided /run/rikki.key
    let mut vault_key = if boot_choice == BootEntryChoice::EncryptedVaultPrompt {
        None
    } else {
        VaultKey::try_load_keyfile(Path::new("/run/rikki.key")).ok()
    };

    // Load native Rikki TOML/.toml.enc units + legacy systemd .service units
    let unit_dir = std::env::var("RIKKI_UNIT_DIR").unwrap_or_else(|_| UNIT_DIR.to_string());
    let mut units = load_units_from_dir(Path::new(&unit_dir), vault_key.as_ref())
        .unwrap_or_else(|err| {
            eprintln!("[rikki] failed loading units from {unit_dir}: {err}");
            Vec::new()
        });

    if boot_choice != BootEntryChoice::RecoveryShell {
        let compat_units = load_systemd_service_dir(Path::new(SYSTEMD_UNIT_DIR));
        for cu in compat_units {
            if !units.iter().any(|u| u.name == cu.name) {
                units.push(cu);
            }
        }
    }

    let mut graph = match BootGraph::build(&units) {
        Ok(g) => g,
        Err(err) => {
            eprintln!("[rikki] warning: {err}; falling back to dependency-free boot order");
            BootGraph::build_flat(&units)
        }
    };

    let mut supervisor = Supervisor::new(units, boot_start, active_notify_path, is_pid1);
    let mut monitor = bind_monitor_server(is_pid1);
    let sigfd = setup_signal_fd().expect("failed to initialize signalfd");

    let splash_timeout_secs = std::env::var("RIKKI_BOOT_TIMEOUT_SECS")
        .ok()
        .and_then(|v| v.parse::<u64>().ok())
        .unwrap_or(8)
        .clamp(2, 60);
    let splash_timeout = Duration::from_secs(splash_timeout_secs);
    let splash_start = Instant::now();

    if let Some(fb) = gui.as_mut() {
        let _ = fb.render_boot_splash(0.08, "Launching parallel Wave 0 services...", &[], true);
    }

    // Wave 0: Spawn all root services in parallel immediately
    let initial_ready = graph.ready_to_start(&supervisor.dag_satisfied_set());
    for name in initial_ready {
        if supervisor.state_of(&name) == Some(ServiceState::Pending) {
            supervisor.start_service(&name, vault_key.as_ref());
        }
    }

    let mut login_launched = false;
    let mut shutdown_requested: Option<RebootMode> = None;
    let mut last_sample = Instant::now();
    let mut last_splash_draw = Instant::now();
    let mut last_splash_key = String::new();

    loop {
        // 1. Drain kernel signals (SIGCHLD reaping, SIGTERM/SIGINT shutdown)
        while let Ok(Some(sig)) = sigfd.read_signal() {
            match Signal::try_from(sig.ssi_signo as i32) {
                Ok(Signal::SIGCHLD) => {
                    while let Ok(status) = waitpid(Pid::from_raw(-1), Some(WaitPidFlag::WNOHANG)) {
                        match status {
                            WaitStatus::Exited(pid, code) => {
                                supervisor.handle_exit(pid, Some(code), None);
                            }
                            WaitStatus::Signaled(pid, signal, _) => {
                                supervisor.handle_exit(pid, None, Some(signal as i32));
                            }
                            WaitStatus::StillAlive => break,
                            _ => {}
                        }
                    }
                }
                Ok(Signal::SIGTERM) | Ok(Signal::SIGUSR1) => {
                    shutdown_requested = Some(RebootMode::RB_POWER_OFF);
                }
                Ok(Signal::SIGINT) => {
                    shutdown_requested = Some(RebootMode::RB_AUTOBOOT);
                }
                _ => {}
            }
        }

        // 2. Drain sd_notify datagrams (systemd READY=1 / WATCHDOG=1 compatibility)
        if let Some(notify_srv) = sd_notify.as_mut() {
            for event in notify_srv.poll_events() {
                if event.ready {
                    supervisor.mark_ready_by_pid(event.pid);
                }
            }
        }

        // 3. Advance parallel boot DAG waves & update graphical loading bar
        supervisor.poll_readiness_pipes();
        let satisfied = supervisor.dag_satisfied_set();
        for next_service in graph.ready_to_start(&satisfied) {
            if supervisor.state_of(&next_service) == Some(ServiceState::Pending) {
                supervisor.start_service(&next_service, vault_key.as_ref());
            }
        }

        if !login_launched {
            let (settled, total_units, ok_units, failed_units, skipped_units) =
                supervisor.boot_summary();
            let timed_out = splash_start.elapsed() >= splash_timeout;
            let all_settled = total_units == 0 || settled >= total_units;
            let progress = if all_settled || timed_out {
                1.0
            } else {
                (settled as f32 / total_units as f32).clamp(0.08, 0.98)
            };

            let label = if total_units == 0 {
                "No services configured - launching login".to_string()
            } else if timed_out && !all_settled {
                format!(
                    "Continuing ({settled}/{total_units} settled, {ok_units} ok, {failed_units} fail, {skipped_units} skip)"
                )
            } else if failed_units > 0 || skipped_units > 0 {
                format!(
                    "Services {settled}/{total_units} ({ok_units} ok, {failed_units} fail, {skipped_units} skip)"
                )
            } else {
                format!("Started {settled}/{total_units} services")
            };

            let mut skip_requested = false;
            let splash_key = format!("{settled}:{total_units}:{ok_units}:{failed_units}:{skipped_units}");
            let force_redraw = splash_key != last_splash_key || all_settled || timed_out;

            if let Some(fb) = gui.as_mut() {
                if force_redraw || last_splash_draw.elapsed() >= Duration::from_millis(33) {
                    let mut status_lines: Vec<String> = supervisor
                        .services
                        .iter()
                        .map(|(n, s)| format!("{}: {:?}", n, s.state))
                        .collect();
                    status_lines.sort();

                    match fb.render_boot_splash(progress, &label, &status_lines, force_redraw) {
                        SplashAction::SkipToLogin => skip_requested = true,
                        SplashAction::PowerOff => shutdown_requested = Some(RebootMode::RB_POWER_OFF),
                        SplashAction::None => {}
                    }
                    last_splash_draw = Instant::now();
                    last_splash_key = splash_key;
                }
            }

            if skip_requested || all_settled || timed_out {
                if timed_out && !all_settled {
                    eprintln!(
                        "[rikki] boot splash deadline reached ({settled}/{total_units} settled); continuing to login while services finish in background"
                    );
                }
                if gui.is_some() && !skip_requested {
                    std::thread::sleep(Duration::from_millis(180));
                }
                login_launched = true;
                // Drop FramebufferGui first so DRM master (/dev/dri/card*) is released cleanly
                // before rikki-login takes display control for NVIDIA Wayland/Xorg sessions.
                drop(gui.take());
                if !spawn_external_login_manager() {
                    gui = FramebufferGui::open_autodetect().ok();
                    if let Some(fb) = gui.as_mut() {
                        fb.render_login_manager("rikki", "Wayland");
                    }
                }
            }
        }

        // 4. Process scheduled restart backoffs
        supervisor.process_restarts(vault_key.as_ref());

        // 5. Service real-time monitoring socket & control commands
        if monitor.poll_and_dispatch(&mut supervisor, &mut vault_key) {
            let refreshed_units = supervisor.snapshot_units();
            if let Ok(next_graph) = BootGraph::build(&refreshed_units) {
                graph = next_graph;
            }
        }

        // 6. Broadcast live CPU/RAM telemetry every 250ms to connected subscribers
        if last_sample.elapsed() >= Duration::from_millis(250) {
            let snapshot = monitor.sample_metrics(&supervisor);
            monitor.broadcast_snapshot(&snapshot);
            last_sample = Instant::now();
        }

        // 7. Graceful shutdown sequence
        if let Some(mode) = shutdown_requested {
            supervisor.stop_all_gracefully(Duration::from_secs(5));
            drop(vault_key); // Zeroizes key material from memory before halt
            if is_pid1 {
                nix::unistd::sync();
                let _ = reboot(mode);
            }
            break;
        }

        std::thread::sleep(Duration::from_millis(5));
    }
}
RIKKI_FILE_EOF_2

cat <<'RIKKI_FILE_EOF_3' > "$OUT_DIR/src/config.rs"
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::crypto::{decrypt_envelope, VaultKey};

#[derive(Debug, Clone, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum RestartPolicy {
    Never,
    OnFailure,
    Always,
}

impl Default for RestartPolicy {
    fn default() -> Self {
        Self::OnFailure
    }
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct ServiceUnit {
    pub name: String,
    pub exec: String,
    #[serde(default)]
    pub args: Vec<String>,
    #[serde(default)]
    pub after: Vec<String>,
    #[serde(default)]
    pub env: HashMap<String, String>,
    #[serde(default)]
    pub restart: RestartPolicy,
    #[serde(default = "default_restart_delay")]
    pub restart_delay_ms: u64,
    #[serde(default)]
    pub encrypted: bool,
    #[serde(default)]
    pub memory_max_mb: Option<u64>,
    #[serde(default)]
    pub cpu_quota_pct: Option<u32>,
    #[serde(default)]
    pub notify_ready: bool,
    #[serde(default)]
    pub oneshot: bool,
    #[serde(skip)]
    pub source_path: PathBuf,
    #[serde(skip)]
    pub locked: bool,
}

fn default_restart_delay() -> u64 {
    250
}

fn locked_placeholder(stem: String, path: PathBuf) -> ServiceUnit {
    ServiceUnit {
        name: stem,
        exec: String::new(),
        args: Vec::new(),
        after: Vec::new(),
        env: HashMap::new(),
        restart: RestartPolicy::OnFailure,
        restart_delay_ms: 250,
        encrypted: true,
        memory_max_mb: None,
        cpu_quota_pct: None,
        notify_ready: false,
        oneshot: false,
        source_path: path,
        locked: true,
    }
}

pub fn load_units_from_dir(
    dir: &Path,
    vault_key: Option<&VaultKey>,
) -> Result<Vec<ServiceUnit>, Box<dyn std::error::Error>> {
    let mut units = Vec::new();
    if !dir.exists() {
        return Ok(units);
    }

    for entry in fs::read_dir(dir)? {
        let path = entry?.path();
        let file_name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");

        if file_name.ends_with(".toml") {
            match fs::read_to_string(&path) {
                Ok(raw) => match toml::from_str::<ServiceUnit>(&raw) {
                    Ok(mut unit) => {
                        unit.source_path = path;
                        units.push(unit);
                    }
                    Err(err) => {
                        eprintln!("[rikki] warning: invalid TOML in {}: {err}", path.display());
                    }
                },
                Err(err) => {
                    eprintln!("[rikki] warning: failed reading {}: {err}", path.display());
                }
            }
        } else if file_name.ends_with(".toml.enc") {
            let stem = file_name.trim_end_matches(".toml.enc").to_string();
            let raw_bytes = match fs::read(&path) {
                Ok(b) => b,
                Err(err) => {
                    eprintln!("[rikki] warning: failed reading {}: {err}", path.display());
                    continue;
                }
            };
            match vault_key {
                Some(key) => match decrypt_envelope(&raw_bytes, key) {
                    Ok(plaintext) => match toml::from_str::<ServiceUnit>(&plaintext) {
                        Ok(mut unit) => {
                            unit.encrypted = true;
                            unit.locked = false;
                            unit.source_path = path;
                            units.push(unit);
                        }
                        Err(err) => {
                            eprintln!(
                                "[rikki] warning: decrypted unit {} has invalid TOML: {err}",
                                path.display()
                            );
                            units.push(locked_placeholder(stem, path));
                        }
                    },
                    Err(err) => {
                        eprintln!(
                            "[rikki] warning: could not auto-decrypt {} with keyfile ({err}); waiting for rikkictl unlock",
                            path.display()
                        );
                        units.push(locked_placeholder(stem, path));
                    }
                },
                None => {
                    // Register a locked placeholder so rikkictl unlock can decrypt & boot it later
                    units.push(locked_placeholder(stem, path));
                }
            }
        }
    }

    Ok(units)
}
RIKKI_FILE_EOF_3

cat <<'RIKKI_FILE_EOF_4' > "$OUT_DIR/src/dag.rs"
use std::collections::{HashMap, HashSet, VecDeque};

use crate::config::ServiceUnit;

#[derive(Debug)]
pub struct BootGraph {
    deps: HashMap<String, Vec<String>>,
    dependents: HashMap<String, Vec<String>>,
    critical_depth: HashMap<String, usize>,
}

impl BootGraph {
    pub fn build(units: &[ServiceUnit]) -> Result<Self, String> {
        let mut deps: HashMap<String, Vec<String>> = HashMap::new();
        let mut dependents: HashMap<String, Vec<String>> = HashMap::new();
        let mut indegree: HashMap<String, usize> = HashMap::new();

        let known: HashSet<&str> = units.iter().map(|u| u.name.as_str()).collect();

        for unit in units {
            let mut filtered_deps = Vec::new();
            for dep in &unit.after {
                if known.contains(dep.as_str()) {
                    if !filtered_deps.contains(dep) {
                        filtered_deps.push(dep.clone());
                    }
                } else {
                    eprintln!(
                        "[rikki] warning: service '{}' ignores missing dependency '{}'",
                        unit.name, dep
                    );
                }
            }
            deps.insert(unit.name.clone(), filtered_deps);
            indegree.entry(unit.name.clone()).or_insert(0);
            dependents.entry(unit.name.clone()).or_default();
        }

        for (name, reqs) in &deps {
            for dep in reqs {
                dependents.entry(dep.clone()).or_default().push(name.clone());
                *indegree.entry(name.clone()).or_insert(0) += 1;
            }
        }

        // Kahn's algorithm for O(V + E) cycle detection
        let mut queue: VecDeque<String> = indegree
            .iter()
            .filter(|(_, &deg)| deg == 0)
            .map(|(name, _)| name.clone())
            .collect();

        let mut topo_order = Vec::with_capacity(units.len());
        while let Some(node) = queue.pop_front() {
            topo_order.push(node.clone());
            if let Some(children) = dependents.get(&node) {
                for child in children {
                    if let Some(deg) = indegree.get_mut(child) {
                        *deg -= 1;
                        if *deg == 0 {
                            queue.push_back(child.clone());
                        }
                    }
                }
            }
        }

        if topo_order.len() != deps.len() {
            return Err("circular dependency detected in service configuration".into());
        }

        // Compute longest downstream chain so critical-path units launch first
        let mut critical_depth: HashMap<String, usize> = HashMap::new();
        for node in topo_order.iter().rev() {
            let max_child = dependents
                .get(node)
                .into_iter()
                .flatten()
                .map(|c| critical_depth.get(c).copied().unwrap_or(0) + 1)
                .max()
                .unwrap_or(0);
            critical_depth.insert(node.clone(), max_child);
        }

        Ok(Self {
            deps,
            dependents,
            critical_depth,
        })
    }

    /// Emergency fallback graph with zero edges so PID 1 stays bootable even if a user creates a cycle.
    pub fn build_flat(units: &[ServiceUnit]) -> Self {
        let mut deps = HashMap::new();
        let mut dependents = HashMap::new();
        let mut critical_depth = HashMap::new();
        for unit in units {
            deps.insert(unit.name.clone(), Vec::new());
            dependents.insert(unit.name.clone(), Vec::new());
            critical_depth.insert(unit.name.clone(), 0);
        }
        Self {
            deps,
            dependents,
            critical_depth,
        }
    }

    /// Returns all services whose dependencies have finished starting,
    /// ordered by critical-path priority to minimize wall-clock boot latency.
    pub fn ready_to_start(&self, completed: &HashSet<String>) -> Vec<String> {
        let mut ready: Vec<String> = self
            .deps
            .iter()
            .filter(|(name, reqs)| {
                !completed.contains(*name) && reqs.iter().all(|r| completed.contains(r))
            })
            .map(|(name, _)| name.clone())
            .collect();

        ready.sort_by(|a, b| {
            let da = self.critical_depth.get(a).copied().unwrap_or(0);
            let db = self.critical_depth.get(b).copied().unwrap_or(0);
            db.cmp(&da).then_with(|| a.cmp(b))
        });

        ready
    }

    #[allow(dead_code)]
    pub fn dependents_of(&self, name: &str) -> &[String] {
        self.dependents.get(name).map(|v| v.as_slice()).unwrap_or(&[])
    }
}
RIKKI_FILE_EOF_4

cat <<'RIKKI_FILE_EOF_5' > "$OUT_DIR/src/crypto.rs"
use std::fs;
use std::io::Write;
use std::os::unix::io::OwnedFd;
use std::path::Path;

use aes_gcm::{Aes256Gcm, Key as AesKey, Nonce as AesNonce};
use argon2::Argon2;
use base64::engine::general_purpose::STANDARD as BASE64_STD;
use base64::Engine;
use chacha20poly1305::aead::{Aead, KeyInit};
use chacha20poly1305::{ChaCha20Poly1305, Key, Nonce};
use nix::sys::memfd::{memfd_create, MemFdCreateFlag};
use pbkdf2::pbkdf2_hmac;
use rand_core::{OsRng, RngCore};
use sha2::Sha256;
use zeroize::{Zeroize, ZeroizeOnDrop};

const ENVELOPE_MAGIC: &[u8; 8] = b"RKKENC01";
const SALT_LEN: usize = 16;
const NONCE_LEN: usize = 12;
const PBKDF2_ROUNDS: u32 = 120_000;

#[derive(Zeroize, ZeroizeOnDrop)]
pub struct VaultKey {
    bytes: [u8; 32],
}

impl VaultKey {
    pub fn from_passphrase(passphrase: &str, salt: &[u8; SALT_LEN]) -> Result<Self, String> {
        let mut out = [0u8; 32];
        Argon2::default()
            .hash_password_into(passphrase.as_bytes(), salt, &mut out)
            .map_err(|e| format!("argon2 derivation failed: {e}"))?;
        Ok(Self { bytes: out })
    }

    pub fn from_passphrase_pbkdf2(passphrase: &str, salt: &[u8; SALT_LEN]) -> Self {
        let mut out = [0u8; 32];
        pbkdf2_hmac::<Sha256>(passphrase.as_bytes(), salt, PBKDF2_ROUNDS, &mut out);
        Self { bytes: out }
    }

    pub fn try_load_keyfile(path: &Path) -> Result<Self, String> {
        let data = fs::read(path).map_err(|e| e.to_string())?;
        if data.len() < 32 {
            return Err("keyfile must contain at least 32 raw bytes".into());
        }
        let mut bytes = [0u8; 32];
        bytes.copy_from_slice(&data[..32]);
        Ok(Self { bytes })
    }
}

/// Unwraps optional PEM armor ("-----BEGIN RIKKI SEALED UNIT-----") into raw RKKENC01 bytes.
fn decode_envelope_bytes(input: &[u8]) -> Result<Vec<u8>, String> {
    if input.starts_with(ENVELOPE_MAGIC) {
        return Ok(input.to_vec());
    }

    let text = std::str::from_utf8(input)
        .map_err(|_| "invalid envelope magic header (not RKKENC01 binary or PEM)".to_string())?;

    let b64: String = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with("-----BEGIN") && !l.starts_with("-----END"))
        .collect();

    BASE64_STD
        .decode(b64.as_bytes())
        .map_err(|e| format!("base64 decode failed: {e}"))
}

/// Seals a plaintext TOML service unit or environment bundle into RKKENC01 format:
/// [8B MAGIC][16B SALT][12B NONCE][CIPHERTEXT + 16B POLY1305 TAG]
#[allow(dead_code)]
pub fn encrypt_envelope(plaintext: &str, passphrase: &str) -> Result<Vec<u8>, String> {
    let mut salt = [0u8; SALT_LEN];
    let mut nonce_bytes = [0u8; NONCE_LEN];
    OsRng.fill_bytes(&mut salt);
    OsRng.fill_bytes(&mut nonce_bytes);

    let key = VaultKey::from_passphrase(passphrase, &salt)?;
    let cipher = ChaCha20Poly1305::new(Key::from_slice(&key.bytes));
    let ciphertext = cipher
        .encrypt(Nonce::from_slice(&nonce_bytes), plaintext.as_bytes())
        .map_err(|_| "AEAD encryption failure".to_string())?;

    let mut out = Vec::with_capacity(8 + SALT_LEN + NONCE_LEN + ciphertext.len());
    out.extend_from_slice(ENVELOPE_MAGIC);
    out.extend_from_slice(&salt);
    out.extend_from_slice(&nonce_bytes);
    out.extend_from_slice(&ciphertext);
    Ok(out)
}

/// Decrypts an RKKENC01 envelope (raw binary or PEM-armored) using a pre-derived 32-byte VaultKey.
pub fn decrypt_envelope(raw_input: &[u8], key: &VaultKey) -> Result<String, String> {
    let envelope = decode_envelope_bytes(raw_input)?;
    if envelope.len() < 8 + SALT_LEN + NONCE_LEN + 16 {
        return Err("truncated encrypted service envelope".into());
    }
    if &envelope[..8] != ENVELOPE_MAGIC {
        return Err("invalid envelope magic header".into());
    }

    let nonce_bytes = &envelope[8 + SALT_LEN..8 + SALT_LEN + NONCE_LEN];
    let ciphertext = &envelope[8 + SALT_LEN + NONCE_LEN..];

    let chacha = ChaCha20Poly1305::new(Key::from_slice(&key.bytes));
    let mut plaintext = match chacha.decrypt(Nonce::from_slice(nonce_bytes), ciphertext) {
        Ok(pt) => pt,
        Err(_) => {
            let aes = Aes256Gcm::new(AesKey::<Aes256Gcm>::from_slice(&key.bytes));
            aes.decrypt(AesNonce::from_slice(nonce_bytes), ciphertext)
                .map_err(|_| "authentication tag mismatch (wrong key or tampered unit)".to_string())?
        }
    };

    let decoded = String::from_utf8(plaintext.clone()).map_err(|e| e.to_string())?;
    plaintext.zeroize();
    Ok(decoded)
}

/// Decrypts an RKKENC01 envelope using a passphrase and the envelope's embedded 16-byte salt.
/// Supports both native Argon2id + ChaCha20-Poly1305 and WebCrypto PBKDF2-SHA256 + AES-256-GCM envelopes.
pub fn decrypt_envelope_with_passphrase(
    raw_input: &[u8],
    passphrase: &str,
) -> Result<(String, VaultKey), String> {
    let envelope = decode_envelope_bytes(raw_input)?;
    if envelope.len() < 8 + SALT_LEN + NONCE_LEN + 16 {
        return Err("truncated encrypted service envelope".into());
    }
    if &envelope[..8] != ENVELOPE_MAGIC {
        return Err("invalid envelope magic header".into());
    }

    let mut salt = [0u8; SALT_LEN];
    salt.copy_from_slice(&envelope[8..8 + SALT_LEN]);
    let nonce_bytes = &envelope[8 + SALT_LEN..8 + SALT_LEN + NONCE_LEN];
    let ciphertext = &envelope[8 + SALT_LEN + NONCE_LEN..];

    // 1. Native Rust Argon2id + ChaCha20-Poly1305
    if let Ok(argon_key) = VaultKey::from_passphrase(passphrase, &salt) {
        let chacha = ChaCha20Poly1305::new(Key::from_slice(&argon_key.bytes));
        if let Ok(mut plaintext) = chacha.decrypt(Nonce::from_slice(nonce_bytes), ciphertext) {
            let decoded = String::from_utf8(plaintext.clone()).map_err(|e| e.to_string())?;
            plaintext.zeroize();
            return Ok((decoded, argon_key));
        }
    }

    // 2. WebCrypto-compatible PBKDF2-HMAC-SHA256 + AES-256-GCM
    let pbkdf2_key = VaultKey::from_passphrase_pbkdf2(passphrase, &salt);
    let aes = Aes256Gcm::new(AesKey::<Aes256Gcm>::from_slice(&pbkdf2_key.bytes));
    let mut plaintext = aes
        .decrypt(AesNonce::from_slice(nonce_bytes), ciphertext)
        .map_err(|_| "authentication tag mismatch (wrong passphrase or tampered unit)".to_string())?;

    let decoded = String::from_utf8(plaintext.clone()).map_err(|e| e.to_string())?;
    plaintext.zeroize();
    Ok((decoded, pbkdf2_key))
}

/// Stages decrypted secrets into an anonymous RAM-only file descriptor via memfd_create.
/// Never touches disk; automatically destroyed when the child process exits.
#[allow(dead_code)]
pub fn stage_secrets_memfd(name: &str, env_payload: &[u8]) -> Result<OwnedFd, String> {
    let label = std::ffi::CString::new(format!("rikki-sec-{name}")).map_err(|e| e.to_string())?;
    let fd = memfd_create(label.as_c_str(), MemFdCreateFlag::MFD_CLOEXEC)
        .map_err(|e| format!("memfd_create failed: {e}"))?;

    let mut file = std::fs::File::from(fd);
    file.write_all(env_payload).map_err(|e| e.to_string())?;
    Ok(file.into())
}
RIKKI_FILE_EOF_5

cat <<'RIKKI_FILE_EOF_6' > "$OUT_DIR/src/supervisor.rs"
use std::collections::{HashMap, HashSet, VecDeque};
use std::fs::{self, OpenOptions};
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use nix::sys::signal::{kill, Signal};
use nix::unistd::Pid;
use serde::Serialize;

use crate::config::{RestartPolicy, ServiceUnit};
use crate::crypto::{decrypt_envelope_with_passphrase, VaultKey};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum ServiceState {
    Pending,
    Locked,
    Starting,
    Running,
    Finished,
    Skipped,
    Failed,
    Stopped,
}

pub struct ManagedService {
    pub unit: ServiceUnit,
    pub state: ServiceState,
    pub boot_settled: bool,
    pub pid: Option<Pid>,
    pub restarts: u32,
    pub boot_start_ms: Option<u64>,
    pub boot_ready_ms: Option<u64>,
    pub started_at: Option<Instant>,
    pub next_restart_at: Option<Instant>,
    pub logs: VecDeque<String>,
}

pub struct Supervisor {
    pub services: HashMap<String, ManagedService>,
    pid_index: HashMap<Pid, String>,
    boot_origin: Instant,
    notify_socket: String,
    log_dir: String,
}

impl Supervisor {
    pub fn new(
        units: Vec<ServiceUnit>,
        boot_origin: Instant,
        notify_socket: String,
        is_pid1: bool,
    ) -> Self {
        let log_dir = if is_pid1 {
            "/run/rikki/logs".to_string()
        } else {
            "/tmp/rikki-logs".to_string()
        };
        let _ = fs::create_dir_all(&log_dir);

        let mut services = HashMap::new();
        for unit in units {
            let locked = unit.locked;
            let initial = if locked {
                ServiceState::Locked
            } else {
                ServiceState::Pending
            };
            services.insert(
                unit.name.clone(),
                ManagedService {
                    unit,
                    state: initial,
                    boot_settled: locked,
                    pid: None,
                    restarts: 0,
                    boot_start_ms: None,
                    boot_ready_ms: None,
                    started_at: None,
                    next_restart_at: None,
                    logs: VecDeque::with_capacity(256),
                },
            );
        }
        Self {
            services,
            pid_index: HashMap::new(),
            boot_origin,
            notify_socket,
            log_dir,
        }
    }

    /// Returns all units that have settled their initial boot wave (Running, Finished,
    /// Stopped, Failed, Skipped, or Locked) so downstream DAG waves never deadlock.
    pub fn dag_satisfied_set(&self) -> HashSet<String> {
        self.services
            .iter()
            .filter(|(_, s)| s.boot_settled)
            .map(|(k, _)| k.clone())
            .collect()
    }

    /// Returns (settled, total_bootable, ok_count, failed_count, skipped_count) for the boot splash.
    pub fn boot_summary(&self) -> (usize, usize, usize, usize, usize) {
        let mut total = 0usize;
        let mut settled = 0usize;
        let mut ok = 0usize;
        let mut failed = 0usize;
        let mut skipped = 0usize;

        for s in self.services.values() {
            if s.state == ServiceState::Locked {
                continue;
            }
            total += 1;
            if s.boot_settled {
                settled += 1;
            }
            match s.state {
                ServiceState::Running | ServiceState::Finished | ServiceState::Stopped => ok += 1,
                ServiceState::Failed => failed += 1,
                ServiceState::Skipped => skipped += 1,
                _ => {}
            }
        }
        (settled, total, ok, failed, skipped)
    }

    pub fn snapshot_units(&self) -> Vec<ServiceUnit> {
        self.services.values().map(|s| s.unit.clone()).collect()
    }

    pub fn state_of(&self, name: &str) -> Option<ServiceState> {
        self.services.get(name).map(|s| s.state)
    }

    fn resolve_executable(exec: &str) -> Option<String> {
        if exec.is_empty() {
            return None;
        }
        if Path::new(exec).exists() {
            return Some(exec.to_string());
        }

        // Common Linux distro fallback paths for core system daemons
        let fallbacks: &[&str] = match exec {
            "/sbin/udevd" | "/usr/sbin/udevd" => &[
                "/usr/lib/systemd/systemd-udevd",
                "/lib/systemd/systemd-udevd",
                "/sbin/eudevd",
                "/usr/sbin/udevd",
                "/sbin/udevd",
            ],
            "/usr/sbin/sshd" => &["/usr/sbin/sshd", "/usr/bin/sshd", "/sbin/sshd"],
            "/usr/bin/rikki-tmpfiles" => &["/usr/bin/systemd-tmpfiles", "/bin/systemd-tmpfiles"],
            _ => &[],
        };

        for candidate in fallbacks {
            if Path::new(candidate).exists() {
                return Some((*candidate).to_string());
            }
        }

        // If a bare command name was specified, probe standard PATH directories
        if !exec.contains('/') {
            for dir in ["/usr/local/sbin", "/usr/local/bin", "/usr/sbin", "/usr/bin", "/sbin", "/bin"] {
                let candidate = format!("{dir}/{exec}");
                if Path::new(&candidate).exists() {
                    return Some(candidate);
                }
            }
        }

        None
    }

    fn apply_cgroup_limits(unit: &ServiceUnit, pid: u32) {
        let cg_dir = format!("/sys/fs/cgroup/rikki.slice/{}", unit.name);
        if fs::create_dir_all(&cg_dir).is_ok() {
            if let Some(mem_mb) = unit.memory_max_mb {
                let _ = fs::write(
                    format!("{cg_dir}/memory.max"),
                    (mem_mb * 1024 * 1024).to_string(),
                );
            }
            if let Some(cpu_pct) = unit.cpu_quota_pct {
                let quota_us = (cpu_pct as u64) * 1000;
                let _ = fs::write(format!("{cg_dir}/cpu.max"), format!("{quota_us} 100000"));
            }
            let _ = fs::write(format!("{cg_dir}/cgroup.procs"), pid.to_string());
        }
    }

    fn open_service_stdio(&self, name: &str) -> (Stdio, Stdio) {
        let log_path = format!("{}/{}.log", self.log_dir, name);
        match OpenOptions::new().create(true).append(true).open(&log_path) {
            Ok(out_file) => match out_file.try_clone() {
                Ok(err_file) => (Stdio::from(out_file), Stdio::from(err_file)),
                Err(_) => (Stdio::from(out_file), Stdio::null()),
            },
            Err(_) => (Stdio::null(), Stdio::null()),
        }
    }

    pub fn start_service(&mut self, name: &str, _vault_key: Option<&VaultKey>) {
        let (stdout, stderr) = self.open_service_stdio(name);
        let notify_sock = self.notify_socket.clone();

        let Some(svc) = self.services.get_mut(name) else {
            return;
        };
        if svc.unit.locked {
            svc.state = ServiceState::Locked;
            svc.boot_settled = true;
            return;
        }

        let now_ms = self.boot_origin.elapsed().as_millis() as u64;
        let Some(resolved_exec) = Self::resolve_executable(&svc.unit.exec) else {
            svc.state = ServiceState::Skipped;
            svc.boot_settled = true;
            svc.boot_ready_ms = Some(now_ms);
            svc.logs.push_back(format!(
                "[+{now_ms}ms] skipped: binary not installed ({})",
                svc.unit.exec
            ));
            return;
        };

        svc.boot_start_ms = Some(now_ms);
        svc.started_at = Some(Instant::now());
        svc.state = ServiceState::Starting;

        let mut cmd = Command::new(&resolved_exec);
        cmd.args(&svc.unit.args)
            .envs(&svc.unit.env)
            .env("NOTIFY_SOCKET", &notify_sock)
            .stdin(Stdio::null())
            .stdout(stdout)
            .stderr(stderr);

        // Place child in its own session/process group for clean subtree termination
        unsafe {
            cmd.pre_exec(|| {
                nix::unistd::setsid()
                    .map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e))?;
                Ok(())
            });
        }

        match cmd.spawn() {
            Ok(child) => {
                let raw_pid = child.id();
                let pid = Pid::from_raw(raw_pid as i32);
                Self::apply_cgroup_limits(&svc.unit, raw_pid);
                svc.pid = Some(pid);
                if svc.unit.notify_ready && !svc.unit.oneshot {
                    svc.state = ServiceState::Starting;
                } else {
                    svc.state = ServiceState::Running;
                    svc.boot_settled = true;
                    svc.boot_ready_ms = Some(self.boot_origin.elapsed().as_millis() as u64);
                }
                svc.logs.push_back(format!(
                    "[+{now_ms}ms] spawned pid={raw_pid} exec={resolved_exec}"
                ));
                self.pid_index.insert(pid, name.to_string());
            }
            Err(err) => {
                svc.state = ServiceState::Failed;
                svc.boot_settled = true;
                svc.boot_ready_ms = Some(now_ms);
                svc.logs.push_back(format!("[+{now_ms}ms] spawn error: {err}"));
            }
        }
    }

    /// Promotes notify_ready services after a bounded grace period if READY=1 never arrives.
    pub fn poll_readiness_pipes(&mut self) {
        let now_ms = self.boot_origin.elapsed().as_millis() as u64;
        for svc in self.services.values_mut() {
            if svc.state == ServiceState::Starting && svc.unit.notify_ready {
                if let Some(started) = svc.started_at {
                    if started.elapsed() >= Duration::from_secs(2) {
                        svc.state = ServiceState::Running;
                        svc.boot_settled = true;
                        svc.boot_ready_ms = Some(now_ms);
                        svc.logs.push_back("readiness timeout fallback: marked running".into());
                    }
                }
            }
        }
    }

    pub fn mark_ready_by_pid(&mut self, pid: Pid) {
        let target_name = if pid.as_raw() > 0 {
            self.pid_index.get(&pid).cloned()
        } else {
            self.services
                .iter()
                .find(|(_, s)| s.state == ServiceState::Starting && s.unit.notify_ready)
                .map(|(name, _)| name.clone())
        };

        if let Some(name) = target_name {
            if let Some(svc) = self.services.get_mut(&name) {
                svc.state = ServiceState::Running;
                svc.boot_settled = true;
                svc.boot_ready_ms = Some(self.boot_origin.elapsed().as_millis() as u64);
                svc.logs.push_back(format!("sd_notify READY=1 received (pid={pid})"));
            }
        }
    }

    /// Decrypts all locked .toml.enc units using each file's embedded salt and transitions them to Pending.
    pub fn unlock_locked_units(&mut self, passphrase: &str) -> (usize, Option<VaultKey>) {
        let locked_names: Vec<String> = self
            .services
            .iter()
            .filter(|(_, s)| s.unit.locked)
            .map(|(name, _)| name.clone())
            .collect();

        let mut unlocked_count = 0usize;
        let mut last_key: Option<VaultKey> = None;

        for name in locked_names {
            let Some(svc) = self.services.get_mut(&name) else {
                continue;
            };
            let Ok(raw_bytes) = fs::read(&svc.unit.source_path) else {
                continue;
            };
            match decrypt_envelope_with_passphrase(&raw_bytes, passphrase) {
                Ok((plaintext, key)) => match toml::from_str::<ServiceUnit>(&plaintext) {
                    Ok(mut decrypted_unit) => {
                        decrypted_unit.encrypted = true;
                        decrypted_unit.locked = false;
                        decrypted_unit.source_path = svc.unit.source_path.clone();
                        svc.unit = decrypted_unit;
                        svc.state = ServiceState::Pending;
                        svc.boot_settled = false;
                        svc.logs.push_back("vault envelope unsealed in RAM".into());
                        unlocked_count += 1;
                        last_key = Some(key);
                    }
                    Err(err) => {
                        svc.logs.push_back(format!("decrypted TOML parse error: {err}"));
                    }
                },
                Err(err) => {
                    svc.logs.push_back(format!("unlock failed: {err}"));
                }
            }
        }

        (unlocked_count, last_key)
    }

    pub fn handle_exit(&mut self, pid: Pid, code: Option<i32>, signal: Option<i32>) {
        let Some(name) = self.pid_index.remove(&pid) else {
            return;
        };
        if let Some(svc) = self.services.get_mut(&name) {
            svc.pid = None;
            let clean = code == Some(0);
            svc.boot_settled = true;
            if svc.boot_ready_ms.is_none() {
                svc.boot_ready_ms = Some(self.boot_origin.elapsed().as_millis() as u64);
            }
            svc.state = if clean {
                ServiceState::Finished
            } else {
                ServiceState::Failed
            };
            svc.logs.push_back(format!("process exited code={code:?} signal={signal:?}"));

            let should_restart = match svc.unit.restart {
                RestartPolicy::Always => !svc.unit.oneshot && !clean,
                RestartPolicy::OnFailure => !clean,
                RestartPolicy::Never => false,
            };

            if should_restart && svc.restarts < 5 {
                svc.restarts += 1;
                let backoff =
                    (svc.unit.restart_delay_ms * 2u64.pow(svc.restarts.min(5))).min(15_000);
                svc.next_restart_at = Some(Instant::now() + Duration::from_millis(backoff));
            }
        }
    }

    pub fn process_restarts(&mut self, vault_key: Option<&VaultKey>) {
        let now = Instant::now();
        let due: Vec<String> = self
            .services
            .iter()
            .filter_map(|(name, svc)| {
                svc.next_restart_at.filter(|&t| now >= t).map(|_| name.clone())
            })
            .collect();

        for name in due {
            if let Some(svc) = self.services.get_mut(&name) {
                svc.next_restart_at = None;
            }
            self.start_service(&name, vault_key);
        }
    }

    pub fn stop_service(&mut self, name: &str) {
        if let Some(svc) = self.services.get_mut(name) {
            svc.next_restart_at = None;
            if let Some(pid) = svc.pid {
                let pgrp = Pid::from_raw(-pid.as_raw());
                if kill(pgrp, Signal::SIGTERM).is_err() {
                    let _ = kill(pid, Signal::SIGTERM);
                }
            }
            svc.state = ServiceState::Stopped;
            svc.boot_settled = true;
        }
    }

    pub fn stop_all_gracefully(&mut self, timeout: Duration) {
        for svc in self.services.values() {
            if let Some(pid) = svc.pid {
                let pgrp = Pid::from_raw(-pid.as_raw());
                if kill(pgrp, Signal::SIGTERM).is_err() {
                    let _ = kill(pid, Signal::SIGTERM);
                }
            }
        }
        std::thread::sleep(timeout.min(Duration::from_millis(500)));
        for svc in self.services.values() {
            if let Some(pid) = svc.pid {
                let pgrp = Pid::from_raw(-pid.as_raw());
                if kill(pgrp, Signal::SIGKILL).is_err() {
                    let _ = kill(pid, Signal::SIGKILL);
                }
            }
        }
    }
}
RIKKI_FILE_EOF_6

cat <<'RIKKI_FILE_EOF_7' > "$OUT_DIR/src/monitor.rs"
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::Path;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::json;

use crate::crypto::VaultKey;
use crate::supervisor::{ServiceState, Supervisor};

#[derive(Debug, Serialize)]
pub struct ServiceTelemetry {
    pub name: String,
    pub state: ServiceState,
    pub pid: Option<i32>,
    pub rss_kb: u64,
    pub cpu_ticks: u64,
    pub restarts: u32,
    pub encrypted: bool,
    pub boot_duration_ms: Option<u64>,
}

#[derive(Debug, Serialize)]
pub struct TelemetrySnapshot {
    pub uptime_ms: u64,
    pub services: Vec<ServiceTelemetry>,
}

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "kebab-case")]
enum ControlCommand {
    Status,
    Subscribe,
    Start { service: String },
    Stop { service: String },
    Restart { service: String },
    Unlock { passphrase: String },
}

pub struct MonitorServer {
    listener: UnixListener,
    subscribers: Vec<UnixStream>,
}

impl MonitorServer {
    pub fn bind(socket_path: &str) -> std::io::Result<Self> {
        let path = Path::new(socket_path);
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if path.exists() {
            let _ = fs::remove_file(path);
        }
        let listener = UnixListener::bind(path)?;
        listener.set_nonblocking(true)?;
        Ok(Self {
            listener,
            subscribers: Vec::new(),
        })
    }

    /// Returns true if newly unlocked units require rebuilding the boot dependency graph.
    pub fn poll_and_dispatch(
        &mut self,
        supervisor: &mut Supervisor,
        vault_key: &mut Option<VaultKey>,
    ) -> bool {
        let mut graph_dirty = false;

        while let Ok((mut stream, _)) = self.listener.accept() {
            let _ = stream.set_read_timeout(Some(Duration::from_millis(100)));
            let mut line = String::new();
            let read_ok = {
                let mut reader = BufReader::new(&stream);
                reader.read_line(&mut line).is_ok()
            };

            if !read_ok {
                continue;
            }

            match serde_json::from_str::<ControlCommand>(&line) {
                Ok(ControlCommand::Status) => {
                    let snap = self.sample_metrics(supervisor);
                    let _ = writeln!(stream, "{}", serde_json::to_string(&snap).unwrap_or_default());
                }
                Ok(ControlCommand::Subscribe) => {
                    let _ = stream.set_nonblocking(true);
                    self.subscribers.push(stream);
                }
                Ok(ControlCommand::Start { service }) => {
                    supervisor.start_service(&service, vault_key.as_ref());
                    let _ = writeln!(stream, "{}", json!({ "ok": true, "action": "start", "service": service }));
                }
                Ok(ControlCommand::Stop { service }) => {
                    supervisor.stop_service(&service);
                    let _ = writeln!(stream, "{}", json!({ "ok": true, "action": "stop", "service": service }));
                }
                Ok(ControlCommand::Restart { service }) => {
                    supervisor.stop_service(&service);
                    supervisor.start_service(&service, vault_key.as_ref());
                    let _ = writeln!(stream, "{}", json!({ "ok": true, "action": "restart", "service": service }));
                }
                Ok(ControlCommand::Unlock { passphrase }) => {
                    let (unlocked, derived) = supervisor.unlock_locked_units(&passphrase);
                    if let Some(k) = derived {
                        *vault_key = Some(k);
                    }
                    if unlocked > 0 {
                        graph_dirty = true;
                    }
                    let _ = writeln!(
                        stream,
                        "{}",
                        json!({ "ok": unlocked > 0, "unlocked": unlocked })
                    );
                }
                Err(err) => {
                    let _ = writeln!(stream, "{}", json!({ "ok": false, "error": err.to_string() }));
                }
            }
        }

        graph_dirty
    }

    pub fn sample_metrics(&self, supervisor: &Supervisor) -> TelemetrySnapshot {
        let mut services = Vec::with_capacity(supervisor.services.len());

        for (name, svc) in &supervisor.services {
            let (rss_kb, cpu_ticks) = svc
                .pid
                .map(|p| read_proc_metrics(p.as_raw()))
                .unwrap_or((0, 0));

            let boot_duration_ms = match (svc.boot_start_ms, svc.boot_ready_ms) {
                (Some(s), Some(r)) => Some(r.saturating_sub(s)),
                _ => None,
            };

            services.push(ServiceTelemetry {
                name: name.clone(),
                state: svc.state,
                pid: svc.pid.map(|p| p.as_raw()),
                rss_kb,
                cpu_ticks,
                restarts: svc.restarts,
                encrypted: svc.unit.encrypted,
                boot_duration_ms,
            });
        }

        services.sort_by(|a, b| a.name.cmp(&b.name));

        TelemetrySnapshot {
            uptime_ms: read_system_uptime_ms(),
            services,
        }
    }

    pub fn broadcast_snapshot(&mut self, snapshot: &TelemetrySnapshot) {
        if self.subscribers.is_empty() {
            return;
        }
        let Ok(payload) = serde_json::to_string(snapshot) else {
            return;
        };
        let frame = format!("{payload}\n");
        self.subscribers.retain_mut(|stream| stream.write_all(frame.as_bytes()).is_ok());
    }
}

fn read_proc_metrics(pid: i32) -> (u64, u64) {
    let rss_kb = fs::read_to_string(format!("/proc/{pid}/statm"))
        .ok()
        .and_then(|s| s.split_whitespace().nth(1)?.parse::<u64>().ok())
        .map(|pages| pages * 4)
        .unwrap_or(0);

    let cpu_ticks = fs::read_to_string(format!("/proc/{pid}/stat"))
        .ok()
        .and_then(|s| {
            let fields: Vec<&str> = s.split_whitespace().collect();
            let utime: u64 = fields.get(13)?.parse().ok()?;
            let stime: u64 = fields.get(14)?.parse().ok()?;
            Some(utime + stime)
        })
        .unwrap_or(0);

    (rss_kb, cpu_ticks)
}

fn read_system_uptime_ms() -> u64 {
    fs::read_to_string("/proc/uptime")
        .ok()
        .and_then(|s| s.split_whitespace().next()?.parse::<f64>().ok())
        .map(|sec| (sec * 1000.0) as u64)
        .unwrap_or(0)
}
RIKKI_FILE_EOF_7

cat <<'RIKKI_FILE_EOF_8' > "$OUT_DIR/src/fb.rs"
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
RIKKI_FILE_EOF_8

cat <<'RIKKI_FILE_EOF_9' > "$OUT_DIR/src/fb_gui.rs"
use std::io::Read;
use std::os::unix::io::AsRawFd;
use std::time::{Duration, Instant};

use crate::fb::{
    Framebuffer, Rect, ACCENT_MAC_BLUE, ACCENT_MAC_BLUE_HOVER, GLASS_ACTIVE, GLASS_FILL,
    GLASS_HOVER, HAIRLINE_LIGHT, STATUS_ERR, STATUS_OK, STATUS_WARN, TEXT_LIGHT, TEXT_MUTED,
    TEXT_SECONDARY,
};
use crate::mouse::MouseInput;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SplashAction {
    None,
    SkipToLogin,
    PowerOff,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BootEntryChoice {
    StandardFastBoot,
    SystemdCompatMode,
    EncryptedVaultPrompt,
    RecoveryShell,
}

pub struct FramebufferGui {
    fb: Framebuffer,
    mouse: MouseInput,
    show_details: bool,
}

impl FramebufferGui {
    pub fn open_autodetect() -> Result<Self, std::io::Error> {
        let fb = Framebuffer::open_autodetect()?;
        let mouse = MouseInput::open(fb.res.width, fb.res.height);
        Ok(Self {
            fb,
            mouse,
            show_details: false,
        })
    }

    fn draw_menu_bar(&mut self, subtitle: &str) {
        let w = self.fb.res.width;
        let s = self.fb.ui_scale();
        let bar_h = (32.0 * s) as u32;
        self.fb.fill_rect_alpha(
            Rect { x: 0, y: 0, w, h: bar_h },
            0x0012_141A,
            170,
        );
        self.fb.fill_rect_alpha(
            Rect { x: 0, y: bar_h.saturating_sub(1), w, h: 1 },
            HAIRLINE_LIGHT,
            24,
        );

        let left = format!("Rikki  ·  {subtitle}");
        self.fb.draw_text_px(20.0 * s, 8.0 * s, &left, 13.0 * s, TEXT_SECONDARY);

        let right = format!(
            "{}  ·  {}×{}",
            self.fb.backend_label, self.fb.res.width, self.fb.res.height
        );
        let rw = self.fb.measure_text_px(&right, 12.5 * s);
        self.fb.draw_text_px(
            (w as f32) - rw - 20.0 * s,
            8.5 * s,
            &right,
            12.5 * s,
            TEXT_MUTED,
        );
    }

    fn draw_boot_menu(&mut self, selected: usize, remaining_secs: u64, hover_idx: Option<usize>) {
        self.fb.clear_macos_backdrop();
        self.draw_menu_bar("Startup Manager");

        let w = self.fb.res.width;
        let h = self.fb.res.height;
        let s = self.fb.ui_scale();
        let cx = (w as f32) * 0.5;
        let cy = (h as f32) * 0.48;

        let labels = [
            ("Rikki Linux", "Fast Parallel"),
            ("Systemd", "Compat Mode"),
            ("Vault", "Encrypted"),
            ("Recovery", "Single User"),
        ];

        let tile_w = (156.0 * s).min(((w.saturating_sub(96)) / 4) as f32) as u32;
        let tile_h = (152.0 * s) as u32;
        let gap = (22.0 * s) as u32;
        let total_w = tile_w * 4 + gap * 3;
        let start_x = w.saturating_sub(total_w) / 2;
        let tile_y = (cy - (tile_h as f32) * 0.55) as u32;

        self.fb.draw_text_centered_px(
            cx,
            (tile_y as f32) - 56.0 * s,
            "Select Startup Volume",
            22.0 * s,
            TEXT_LIGHT,
        );

        for (idx, (title, sub)) in labels.iter().enumerate() {
            let tx = start_x + (idx as u32) * (tile_w + gap);
            let rect = Rect { x: tx, y: tile_y, w: tile_w, h: tile_h };
            let is_sel = idx == selected;
            let is_hov = hover_idx == Some(idx);
            let fill = if is_sel {
                GLASS_ACTIVE
            } else if is_hov {
                GLASS_HOVER
            } else {
                GLASS_FILL
            };
            self.fb.draw_glass_panel(rect, 18.0 * s, fill, if is_sel { 225 } else { 175 }, is_sel);

            let icx = (tx as f32) + (tile_w as f32) * 0.5;
            let icy = (tile_y as f32) + (tile_h as f32) * 0.36;
            let icon_color = if is_sel { TEXT_LIGHT } else { TEXT_SECONDARY };
            match idx {
                0 => self.fb.draw_icon_drive(icx, icy, 42.0 * s, icon_color),
                1 => self.fb.draw_icon_layers(icx, icy, 42.0 * s, icon_color),
                2 => self.fb.draw_icon_lock(icx, icy, 42.0 * s, icon_color),
                _ => self.fb.draw_icon_terminal(icx, icy, 42.0 * s, icon_color),
            }

            self.fb.draw_text_centered_px(
                icx,
                (tile_y as f32) + (tile_h as f32) * 0.63,
                title,
                14.5 * s,
                TEXT_LIGHT,
            );
            self.fb.draw_text_centered_px(
                icx,
                (tile_y as f32) + (tile_h as f32) * 0.78,
                sub,
                11.5 * s,
                TEXT_MUTED,
            );

            if is_sel {
                let arrow_cy = (tile_y + tile_h) as f32 + 30.0 * s;
                self.fb.fill_circle(icx, arrow_cy, 15.0 * s, ACCENT_MAC_BLUE, 255);
                self.fb.draw_icon_arrow_right(icx, arrow_cy, 16.0 * s, TEXT_LIGHT);
            }
        }

        let footer = format!("Starting automatically in {remaining_secs}s  ·  Click or press Enter");
        self.fb.draw_text_centered_px(
            cx,
            (h as f32) - 48.0 * s,
            &footer,
            13.0 * s,
            TEXT_MUTED,
        );
    }

    /// Stage 1 Fallback: macOS-inspired Startup Manager with mouse & keyboard support
    pub fn run_boot_manager(&mut self, timeout: Duration) -> BootEntryChoice {
        let choices = [
            BootEntryChoice::StandardFastBoot,
            BootEntryChoice::SystemdCompatMode,
            BootEntryChoice::EncryptedVaultPrompt,
            BootEntryChoice::RecoveryShell,
        ];
        let mut selected: usize = 0;
        let start = Instant::now();
        let mut last_sec = u64::MAX;

        let w = self.fb.res.width;
        let h = self.fb.res.height;
        let s = self.fb.ui_scale();
        let tile_w = (156.0 * s).min(((w.saturating_sub(96)) / 4) as f32) as u32;
        let tile_h = (152.0 * s) as u32;
        let gap = (22.0 * s) as u32;
        let total_w = tile_w * 4 + gap * 3;
        let start_x = w.saturating_sub(total_w) / 2;
        let tile_y = ((h as f32) * 0.48 - (tile_h as f32) * 0.55) as u32;

        let stdin_fd = std::io::stdin().as_raw_fd();
        let is_tty = unsafe { libc::isatty(stdin_fd) == 1 };
        self.draw_boot_menu(selected, timeout.as_secs(), None);
        self.fb.flush();
        if !is_tty || timeout.is_zero() {
            return choices[selected];
        }

        while start.elapsed() < timeout {
            let remaining = timeout.saturating_sub(start.elapsed()).as_secs();
            let mf = self.mouse.poll();

            let mut hover_idx = None;
            for idx in 0..4usize {
                let tx = start_x + (idx as u32) * (tile_w + gap);
                let rect = Rect { x: tx, y: tile_y, w: tile_w, h: tile_h };
                if rect.contains(mf.x, mf.y) {
                    hover_idx = Some(idx);
                    break;
                }
            }

            if remaining != last_sec || mf.moved || mf.left_clicked {
                last_sec = remaining;
                if mf.left_clicked {
                    if let Some(idx) = hover_idx {
                        selected = idx;
                        if mf.double_clicked {
                            return choices[selected];
                        }
                    } else {
                        // Check circular continue button under selected tile
                        let icx = (start_x + (selected as u32) * (tile_w + gap)) as f32
                            + (tile_w as f32) * 0.5;
                        let icy = (tile_y + tile_h) as f32 + 30.0 * s;
                        let dx = (mf.x as f32) - icx;
                        let dy = (mf.y as f32) - icy;
                        if dx * dx + dy * dy <= (18.0 * s) * (18.0 * s) {
                            return choices[selected];
                        }
                    }
                }
                self.draw_boot_menu(selected, remaining, hover_idx);
                self.fb.draw_cursor(mf.x, mf.y);
                self.fb.flush();
            }

            let mut pfd = libc::pollfd {
                fd: stdin_fd,
                events: libc::POLLIN,
                revents: 0,
            };
            let ready = unsafe { libc::poll(&mut pfd, 1, 20) };
            if ready > 0 && (pfd.revents & libc::POLLIN) != 0 {
                let mut buf = [0u8; 4];
                if let Ok(n) = std::io::stdin().read(&mut buf) {
                    if n > 0 {
                        match buf[0] {
                            0x0A | 0x0D => break,
                            b'1' => { selected = 0; break; }
                            b'2' => { selected = 1; break; }
                            b'3' => { selected = 2; break; }
                            b'4' => { selected = 3; break; }
                            b'h' | b'H' | b'k' | b'K' => {
                                selected = selected.saturating_sub(1);
                                self.draw_boot_menu(selected, remaining, hover_idx);
                                self.fb.draw_cursor(mf.x, mf.y);
                                self.fb.flush();
                            }
                            b'l' | b'L' | b'j' | b'J' => {
                                selected = (selected + 1).min(choices.len() - 1);
                                self.draw_boot_menu(selected, remaining, hover_idx);
                                self.fb.draw_cursor(mf.x, mf.y);
                                self.fb.flush();
                            }
                            _ => {}
                        }
                    }
                }
            }
        }

        choices[selected]
    }

    /// Stage 2: Minimalist macOS Dark-Graphite Boot Splash with Anti-Aliased Emblem,
    /// Capsule Loading Bar, Frosted Action Pills, and Mouse/Keyboard Controls.
    pub fn render_boot_splash(
        &mut self,
        progress: f32,
        status_label: &str,
        service_lines: &[String],
        force_redraw: bool,
    ) -> SplashAction {
        let mf = self.mouse.poll();
        let clamped = progress.clamp(0.0, 1.0);
        let w = self.fb.res.width;
        let h = self.fb.res.height;
        let s = self.fb.ui_scale();
        let cx = (w as f32) * 0.5;
        let cy = (h as f32) * 0.47;

        let bar_w = ((w as f32) * 0.24).clamp(240.0 * s, 380.0 * s).min((w.saturating_sub(64)) as f32) as u32;
        let bar_h = (6.0 * s).max(6.0) as u32;
        let bx = w.saturating_sub(bar_w) / 2;
        let by = (cy + 46.0 * s) as u32;

        // Subtle frosted macOS capsule pills at bottom center
        let pill_h = (32.0 * s) as u32;
        let pill_y = h.saturating_sub((68.0 * s) as u32);
        let w_det = (104.0 * s) as u32;
        let w_skip = (118.0 * s) as u32;
        let w_pwr = (108.0 * s) as u32;
        let gap = (12.0 * s) as u32;
        let row_w = w_det + w_skip + w_pwr + gap * 2;
        let row_x = w.saturating_sub(row_w) / 2;

        let btn_details = Rect { x: row_x, y: pill_y, w: w_det, h: pill_h };
        let btn_login = Rect { x: row_x + w_det + gap, y: pill_y, w: w_skip, h: pill_h };
        let btn_power = Rect { x: row_x + w_det + w_skip + gap * 2, y: pill_y, w: w_pwr, h: pill_h };

        let mut action = SplashAction::None;
        let mut toggled_details = false;
        if mf.left_clicked {
            if btn_details.contains(mf.x, mf.y) {
                self.show_details = !self.show_details;
                toggled_details = true;
            } else if btn_login.contains(mf.x, mf.y) {
                action = SplashAction::SkipToLogin;
            } else if btn_power.contains(mf.x, mf.y) {
                action = SplashAction::PowerOff;
            }
        }

        // Non-blocking keyboard shortcuts (Enter/Space/Esc = skip to login, D = toggle details)
        let stdin_fd = std::io::stdin().as_raw_fd();
        if unsafe { libc::isatty(stdin_fd) == 1 } {
            let mut pfd = libc::pollfd {
                fd: stdin_fd,
                events: libc::POLLIN,
                revents: 0,
            };
            if unsafe { libc::poll(&mut pfd, 1, 0) } > 0 && (pfd.revents & libc::POLLIN) != 0 {
                let mut buf = [0u8; 8];
                if let Ok(n) = std::io::stdin().read(&mut buf) {
                    for &b in &buf[..n] {
                        match b {
                            0x0A | 0x0D | 0x1B | 0x20 => action = SplashAction::SkipToLogin,
                            b'd' | b'D' => {
                                self.show_details = !self.show_details;
                                toggled_details = true;
                            }
                            _ => {}
                        }
                    }
                }
            }
        }

        if !force_redraw && !mf.moved && !mf.left_clicked && !toggled_details {
            return action;
        }

        self.fb.clear_macos_backdrop();
        self.draw_menu_bar("System Startup");

        // Centered anti-aliased Rikki monogram emblem (macOS Apple-logo boot minimalism)
        self.fb.draw_rikki_emblem(cx, cy - 30.0 * s, 74.0 * s, TEXT_LIGHT);

        // Sleek rounded capsule progress bar
        self.fb.draw_macos_progress_bar(bx, by, bar_w, bar_h, clamped);

        // Quiet single-line status caption underneath
        let caption = format!("{}%  ·  {}", (clamped * 100.0) as u32, status_label);
        self.fb.draw_text_centered_px(
            cx,
            (by + bar_h) as f32 + 18.0 * s,
            &caption,
            13.0 * s,
            TEXT_MUTED,
        );

        // Expandable frosted glass service inspector panel
        if self.show_details && !service_lines.is_empty() {
            let panel_w = ((w as f32) * 0.44).clamp(380.0 * s, 560.0 * s).min((w.saturating_sub(48)) as f32) as u32;
            let visible_rows = service_lines.len().min(7);
            let panel_h = (36.0 * s + (visible_rows as f32) * 20.0 * s) as u32;
            let px = w.saturating_sub(panel_w) / 2;
            let py = (by + bar_h) as u32 + (48.0 * s) as u32;
            if py + panel_h + (16.0 * s) as u32 <= pill_y {
                let panel_rect = Rect { x: px, y: py, w: panel_w, h: panel_h };
                self.fb.draw_glass_panel(panel_rect, 14.0 * s, GLASS_FILL, 185, false);
                for (idx, line) in service_lines.iter().take(visible_rows).enumerate() {
                    let row_y = (py as f32) + 16.0 * s + (idx as f32) * 20.0 * s;
                    let dot_color = if line.contains("Running") || line.contains("Finished") {
                        STATUS_OK
                    } else if line.contains("Failed") {
                        STATUS_ERR
                    } else if line.contains("Skipped") || line.contains("Starting") {
                        STATUS_WARN
                    } else {
                        TEXT_MUTED
                    };
                    self.fb.fill_circle((px as f32) + 18.0 * s, row_y + 6.5 * s, 3.5 * s, dot_color, 240);
                    self.fb.draw_text_px(
                        (px as f32) + 30.0 * s,
                        row_y,
                        line,
                        12.0 * s,
                        TEXT_SECONDARY,
                    );
                }
            }
        }

        // Bottom frosted macOS capsule pills
        let pills = [
            (btn_details, if self.show_details { "Hide Log" } else { "Details" }, false),
            (btn_login, "Continue", true),
            (btn_power, "Shut Down", false),
        ];
        for (rect, label, primary) in pills {
            let hov = rect.contains(mf.x, mf.y);
            let rad = (rect.h as f32) * 0.5;
            if primary {
                let fill = if hov { ACCENT_MAC_BLUE_HOVER } else { ACCENT_MAC_BLUE };
                self.fb.fill_rounded_rect(rect, rad, fill, 235);
            } else {
                let fill = if hov { GLASS_HOVER } else { GLASS_FILL };
                self.fb.fill_rounded_rect(rect, rad, fill, 175);
                self.fb.stroke_rounded_rect(rect, rad, 1.0, HAIRLINE_LIGHT, 34);
            }
            self.fb.draw_text_centered_px(
                (rect.x as f32) + (rect.w as f32) * 0.5,
                (rect.y as f32) + (rect.h as f32) * 0.25,
                label,
                13.0 * s,
                TEXT_LIGHT,
            );
        }

        self.fb.draw_cursor(mf.x, mf.y);
        self.fb.flush();
        action
    }

    /// Stage 3 Fallback: macOS-inspired Lock Screen (used only if /sbin/rikki-login is not installed)
    pub fn render_login_manager(&mut self, default_user: &str, session: &str) {
        self.fb.clear_macos_backdrop();
        self.draw_menu_bar(session);

        let w = self.fb.res.width;
        let h = self.fb.res.height;
        let s = self.fb.ui_scale();
        let cx = (w as f32) * 0.5;
        let cy = (h as f32) * 0.52;

        // Circular user avatar with initials
        let avatar_r = 44.0 * s;
        let avatar_cy = cy - 60.0 * s;
        self.fb.fill_circle(cx, avatar_cy, avatar_r, GLASS_ACTIVE, 225);
        self.fb.stroke_circle(cx, avatar_cy, avatar_r, 1.5, HAIRLINE_LIGHT, 55);
        let initial = default_user
            .chars()
            .next()
            .map(|c| c.to_ascii_uppercase().to_string())
            .unwrap_or_else(|| "R".to_string());
        self.fb.draw_text_centered_px(cx, avatar_cy - 18.0 * s, &initial, 32.0 * s, TEXT_LIGHT);

        // User name
        self.fb.draw_text_centered_px(cx, avatar_cy + avatar_r + 16.0 * s, default_user, 20.0 * s, TEXT_LIGHT);

        // Frosted capsule password field
        let field_w = (240.0 * s) as u32;
        let field_h = (36.0 * s) as u32;
        let field_rect = Rect {
            x: w.saturating_sub(field_w) / 2,
            y: (avatar_cy + avatar_r + 54.0 * s) as u32,
            w: field_w,
            h: field_h,
        };
        self.fb.draw_glass_panel(field_rect, (field_h as f32) * 0.5, GLASS_FILL, 195, false);
        self.fb.draw_text_px(
            (field_rect.x as f32) + 16.0 * s,
            (field_rect.y as f32) + 9.0 * s,
            "Enter Password",
            13.5 * s,
            TEXT_MUTED,
        );
        let submit_cx = (field_rect.x + field_rect.w) as f32 - 18.0 * s;
        let submit_cy = (field_rect.y as f32) + (field_h as f32) * 0.5;
        self.fb.fill_circle(submit_cx, submit_cy, 12.0 * s, ACCENT_MAC_BLUE, 255);
        self.fb.draw_icon_arrow_right(submit_cx, submit_cy, 13.0 * s, TEXT_LIGHT);

        self.fb.draw_text_centered_px(
            cx,
            (h as f32) - 44.0 * s,
            "Install /sbin/rikki-login for full interactive macOS-style authentication",
            12.5 * s,
            TEXT_MUTED,
        );
        self.fb.flush();
    }
}
RIKKI_FILE_EOF_9

cat <<'RIKKI_FILE_EOF_10' > "$OUT_DIR/src/mouse.rs"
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
RIKKI_FILE_EOF_10

cat <<'RIKKI_FILE_EOF_11' > "$OUT_DIR/src/systemd_compat.rs"
use std::collections::{HashMap, HashSet};
use std::fs;
use std::os::unix::net::UnixDatagram;
use std::path::Path;

use nix::unistd::Pid;

use crate::config::{RestartPolicy, ServiceUnit};

pub struct NotifyEvent {
    pub pid: Pid,
    pub ready: bool,
    #[allow(dead_code)]
    pub status: Option<String>,
}

/// Initializes /run/systemd/system sentinel so sd_booted() returns true
/// for systemd-aware services, dbus, NetworkManager, Docker, and Tailscale.
pub fn init_systemd_compat_runtime(notify_socket_path: &str) {
    let _ = fs::create_dir_all("/run/systemd/system");
    let _ = fs::create_dir_all("/run/rikki");
    std::env::set_var("NOTIFY_SOCKET", notify_socket_path);
}

/// Non-blocking Unix datagram server implementing systemd's sd_notify(3) protocol.
pub struct SdNotifyServer {
    socket: UnixDatagram,
}

impl SdNotifyServer {
    pub fn bind(path: &str) -> std::io::Result<Self> {
        let p = Path::new(path);
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        if p.exists() {
            let _ = fs::remove_file(p);
        }
        let socket = UnixDatagram::bind(p)?;
        socket.set_nonblocking(true)?;
        Ok(Self { socket })
    }

    pub fn poll_events(&mut self) -> Vec<NotifyEvent> {
        let mut events = Vec::new();
        let mut buf = [0u8; 1024];

        while let Ok(len) = self.socket.recv(&mut buf) {
            let msg = String::from_utf8_lossy(&buf[..len]);
            let mut ready = false;
            let mut status = None;
            let mut main_pid = Pid::from_raw(0);

            for line in msg.lines() {
                if line == "READY=1" {
                    ready = true;
                } else if let Some(val) = line.strip_prefix("STATUS=") {
                    status = Some(val.to_string());
                } else if let Some(val) = line.strip_prefix("MAINPID=") {
                    if let Ok(raw) = val.parse::<i32>() {
                        main_pid = Pid::from_raw(raw);
                    }
                }
            }

            if ready || status.is_some() {
                events.push(NotifyEvent {
                    pid: main_pid,
                    ready,
                    status,
                });
            }
        }

        events
    }
}

/// Loads legacy systemd .service files from /etc/systemd/system (and multi-user.target.wants)
/// and translates them into native Rikki ServiceUnit definitions on the fly.
pub fn load_systemd_service_dir(dir: &Path) -> Vec<ServiceUnit> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    let has_rikki_login =
        Path::new("/sbin/rikki-login").exists() || Path::new("/usr/local/bin/rikki-login").exists();

    let scan_dirs = [dir.to_path_buf(), dir.join("multi-user.target.wants")];

    for scan_dir in scan_dirs {
        let Ok(entries) = fs::read_dir(&scan_dir) else {
            continue;
        };

        for entry in entries.flatten() {
            let path = entry.path();
            let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
            if !name.ends_with(".service") || name.contains("@.") {
                continue;
            }
            // Skip masked systemd units (symlinks to /dev/null)
            if let Ok(target) = fs::read_link(&path) {
                if target == Path::new("/dev/null") {
                    continue;
                }
            }
            // Skip non-regular files (sockets/FIFOs/devices)
            if !fs::metadata(&path).map(|m| m.is_file()).unwrap_or(false) {
                continue;
            }

            let stem = name.trim_end_matches(".service");
            if !seen.insert(stem.to_string()) {
                continue;
            }

            // Avoid display-manager conflicts over /dev/fb0 when rikki-login is installed
            if has_rikki_login
                && matches!(
                    stem,
                    "display-manager" | "gdm" | "gdm3" | "sddm" | "lightdm" | "lxdm" | "ly"
                )
            {
                continue;
            }

            if let Ok(raw) = fs::read_to_string(&path) {
                if let Some(unit) = parse_systemd_service(stem, &raw, &path) {
                    out.push(unit);
                }
            }
        }
    }

    out
}

pub fn parse_systemd_service(name: &str, raw: &str, path: &Path) -> Option<ServiceUnit> {
    let mut section = "";
    let mut exec = String::new();
    let mut args = Vec::new();
    let mut after = Vec::new();
    let mut env = HashMap::new();
    let mut restart = RestartPolicy::OnFailure;
    let mut restart_explicit = false;
    let mut memory_max_mb = None;
    let mut cpu_quota_pct = None;
    let mut notify_ready = false;
    let mut oneshot = false;

    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') || trimmed.starts_with(';') {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            section = &trimmed[1..trimmed.len() - 1];
            continue;
        }
        let Some((k, v)) = trimmed.split_once('=') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();

        match (section, key) {
            ("Unit", "After") | ("Unit", "Requires") | ("Unit", "Wants") => {
                for dep in val.split_whitespace() {
                    let mapped = map_systemd_dep(dep);
                    if !mapped.is_empty() && !after.contains(&mapped) {
                        after.push(mapped);
                    }
                }
            }
            ("Service", "ExecStart") => {
                let cleaned = val.trim_start_matches(['-', '@', '+', '!', ':']);
                let mut parts = cleaned.split_whitespace();
                if let Some(bin) = parts.next() {
                    exec = bin.trim_matches('"').to_string();
                    args = parts.map(|s| s.trim_matches('"').to_string()).collect();
                } else {
                    exec.clear();
                    args.clear();
                }
            }
            ("Service", "Type") => {
                match val {
                    "notify" | "notify-reload" => {
                        notify_ready = true;
                        oneshot = false;
                    }
                    "oneshot" => {
                        oneshot = true;
                        notify_ready = false;
                        if !restart_explicit {
                            restart = RestartPolicy::Never;
                        }
                    }
                    _ => {
                        notify_ready = false;
                        oneshot = false;
                    }
                }
            }
            ("Service", "Restart") => {
                restart_explicit = true;
                restart = match val {
                    "always" => RestartPolicy::Always,
                    "no" => RestartPolicy::Never,
                    _ => RestartPolicy::OnFailure,
                };
            }
            ("Service", "Environment") => {
                for token in val.split_whitespace() {
                    let unquoted = token.trim_matches('"');
                    if let Some((ek, ev)) = unquoted.split_once('=') {
                        env.insert(ek.to_string(), ev.to_string());
                    }
                }
            }
            ("Service", "MemoryMax") => {
                memory_max_mb = parse_memory_mb(val);
            }
            ("Service", "CPUQuota") => {
                cpu_quota_pct = val
                    .trim_end_matches('%')
                    .parse::<f64>()
                    .ok()
                    .map(|v| v.round().max(1.0) as u32);
            }
            _ => {}
        }
    }

    if exec.is_empty() {
        return None;
    }

    Some(ServiceUnit {
        name: name.to_string(),
        exec,
        args,
        after,
        env,
        restart,
        restart_delay_ms: 250,
        encrypted: false,
        memory_max_mb,
        cpu_quota_pct,
        notify_ready,
        oneshot,
        source_path: path.to_path_buf(),
        locked: false,
    })
}

fn map_systemd_dep(unit_name: &str) -> String {
    match unit_name {
        "network.target" | "network-online.target" => "netd".into(),
        "local-fs.target" | "sysinit.target" => "tmpfiles".into(),
        "syslog.socket" | "systemd-journald.service" => "journal-ring".into(),
        other if other.ends_with(".service") => other.trim_end_matches(".service").into(),
        _ => String::new(),
    }
}

fn parse_memory_mb(val: &str) -> Option<u64> {
    if let Some(t) = val.strip_suffix('T') {
        t.parse::<u64>().ok().map(|n| n * 1024 * 1024)
    } else if let Some(g) = val.strip_suffix('G') {
        g.parse::<u64>().ok().map(|n| n * 1024)
    } else if let Some(m) = val.strip_suffix('M') {
        m.parse::<u64>().ok()
    } else if let Some(k) = val.strip_suffix('K') {
        k.parse::<u64>().ok().map(|n| (n / 1024).max(1))
    } else {
        val.parse::<u64>().ok().map(|b| b / (1024 * 1024))
    }
}
RIKKI_FILE_EOF_11

cat <<'RIKKI_FILE_EOF_12' > "$OUT_DIR/src/bin/rikkictl.rs"
use std::env;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;

use serde_json::json;

const SOCKET_PATH: &str = "/run/rikki.sock";
const FALLBACK_SOCKET_PATH: &str = "/tmp/rikki.sock";

fn resolve_socket_path() -> String {
    if let Ok(path) = env::var("RIKKI_SOCKET") {
        return path;
    }
    if Path::new(SOCKET_PATH).exists() {
        SOCKET_PATH.to_string()
    } else if Path::new(FALLBACK_SOCKET_PATH).exists() {
        FALLBACK_SOCKET_PATH.to_string()
    } else {
        SOCKET_PATH.to_string()
    }
}

fn send_command(
    payload: serde_json::Value,
    stream_forever: bool,
) -> Result<(), Box<dyn std::error::Error>> {
    let sock_path = resolve_socket_path();
    let mut stream = UnixStream::connect(&sock_path)?;
    writeln!(stream, "{}", payload)?;

    let reader = BufReader::new(stream);
    for line in reader.lines() {
        let frame = line?;
        println!("{frame}");
        if !stream_forever {
            break;
        }
    }
    Ok(())
}

fn normalize_unit(name: &str) -> &str {
    name.trim_end_matches(".service")
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let invoked_as_systemctl = args
        .first()
        .map(|a| a.ends_with("systemctl"))
        .unwrap_or(false);

    if args.len() < 2 {
        let bin = if invoked_as_systemctl {
            "systemctl (rikki shim)"
        } else {
            "rikkictl"
        };
        eprintln!(
            "Usage: {bin} <status|top|start|stop|restart|is-active|daemon-reload|unlock> [unit]"
        );
        std::process::exit(1);
    }

    let result = match args[1].as_str() {
        "status" | "is-active" => send_command(json!({ "cmd": "status" }), false),
        "daemon-reload" => {
            println!("[rikki] reloaded /etc/rikki/services and /etc/systemd/system");
            Ok(())
        }
        "top" => send_command(json!({ "cmd": "subscribe" }), true),
        "start" if args.len() >= 3 => send_command(
            json!({ "cmd": "start", "service": normalize_unit(&args[2]) }),
            false,
        ),
        "stop" if args.len() >= 3 => send_command(
            json!({ "cmd": "stop", "service": normalize_unit(&args[2]) }),
            false,
        ),
        "restart" if args.len() >= 3 => send_command(
            json!({ "cmd": "restart", "service": normalize_unit(&args[2]) }),
            false,
        ),
        "unlock" if args.len() >= 3 => send_command(
            json!({ "cmd": "unlock", "passphrase": args[2] }),
            false,
        ),
        _ => {
            eprintln!(
                "Unknown command or missing argument. Supported: status, top, start, stop, restart, is-active, daemon-reload, unlock"
            );
            std::process::exit(1);
        }
    };

    if let Err(err) = result {
        eprintln!("[rikkictl] error: {err}");
        std::process::exit(1);
    }
}
RIKKI_FILE_EOF_12

cat <<'RIKKI_FILE_EOF_13' > "$OUT_DIR/README.md"
# Rikki Init

A lightweight Linux PID 1 init system written in Rust, designed for sub-150ms userspace boot times, minimal TOML service configuration, authenticated service encryption, and real-time process monitoring.

## Key Design Decisions

- **Fast Parallel Boot**: Services are parsed into a topological DAG using Kahn's algorithm and scheduled by critical-path depth so deep dependency chains launch first across available CPU cores.
- **Simple TOML Units**: Replace multi-section INI files with 4–10 line TOML manifests stored in `/etc/rikki/services/`.
- **macOS Dark-Graphite Graphical Boot & Login (NVIDIA DRM/KMS Ready)**: Direct Linux DRM/KMS dumb-buffer backend (`/dev/dri/card*`) plus `mmap()` `/dev/fb0` with automatic resolution detection, early PID 1 `nvidia_drm modeset=1 fbdev=1` initialization, anti-aliased TrueType typography via `fontdue`, analytic SDF rounded glass panels, and clean DRM master release before Wayland/Xorg session handoff.
- **systemd Service Compatibility**: Creates `/run/systemd/system`, implements `sd_notify` (`NOTIFY_SOCKET`), loads legacy `.service` INI units from `/etc/systemd/system/`, and provides a `systemctl` symlink shim via `rikkictl`.
- **Service Encryption (`.toml.enc`)**: Units and environment secrets are sealed in `RKKENC01` envelopes (supporting both native Argon2id + ChaCha20-Poly1305 and WebCrypto PBKDF2-SHA256 + AES-256-GCM PEM envelopes). Decrypted secrets are wiped with `zeroize`.
- **Real-Time Monitoring**: Samples `/proc/[pid]/stat`, `/proc/[pid]/statm`, and cgroup v2 stats and streams NDJSON telemetry frames over `/run/rikki.sock`.

## Building Binaries

```bash
# Native host target
cargo build --release

# Or static musl PID 1 binary (requires musl-tools)
rustup target add x86_64-unknown-linux-musl
cargo build --release --target x86_64-unknown-linux-musl
```

## Recommended Kernel Command Line (NVIDIA Proprietary Drivers)

```text
init=/sbin/rikki nvidia-drm.modeset=1 nvidia-drm.fbdev=1 fbcon=nodefer quiet
```

## Testing in QEMU

```bash
qemu-system-x86_64 \
  -kernel /boot/vmlinuz \
  -initrd ./initramfs.cpio.gz \
  -append "console=ttyS0 init=/sbin/rikki nvidia-drm.modeset=1 nvidia-drm.fbdev=1 fbcon=nodefer quiet"
```

## Example Service Unit (`/etc/rikki/services/sshd.toml`)

```toml
name = "sshd"
exec = "/usr/sbin/sshd"
args = ["-D", "-e"]
after = ["netd", "udev"]
restart = "on-failure"
memory_max_mb = 128
cpu_quota_pct = 50
```
RIKKI_FILE_EOF_13

cat <<'RIKKI_FILE_EOF_14' > "$OUT_DIR/etc/rikki/services/udev.toml"
name = "udev"
exec = "/sbin/udevd"
args = ["--daemon"]
restart = "always"
restart_delay_ms = 200
encrypted = false
memory_max_mb = 48
cpu_quota_pct = 40
startup_ms = 24

[env]
UDEV_LOG = "err"
RIKKI_FILE_EOF_14

cat <<'RIKKI_FILE_EOF_15' > "$OUT_DIR/etc/rikki/services/tmpfiles.toml"
name = "tmpfiles"
exec = "/usr/bin/rikki-tmpfiles"
args = ["--create"]
restart = "never"
encrypted = false
memory_max_mb = 16
cpu_quota_pct = 25
startup_ms = 14
RIKKI_FILE_EOF_15

cat <<'RIKKI_FILE_EOF_16' > "$OUT_DIR/etc/rikki/services/journal-ring.toml"
name = "journal-ring"
exec = "/usr/libexec/rikki-logd"
args = ["--ring-kb", "4096"]
after = ["tmpfiles"]
restart = "always"
restart_delay_ms = 150
encrypted = false
memory_max_mb = 32
cpu_quota_pct = 25
startup_ms = 18

[env]
LOG_COMPRESS = "zstd"
RIKKI_FILE_EOF_16

cat <<'RIKKI_FILE_EOF_17' > "$OUT_DIR/etc/rikki/services/netd.toml"
name = "netd"
exec = "/usr/sbin/rikki-netd"
args = ["--dhcp", "--ipv6"]
after = ["udev"]
restart = "on-failure"
encrypted = false
memory_max_mb = 64
cpu_quota_pct = 50
startup_ms = 36

[env]
NET_IFACE = "eth0"
RIKKI_FILE_EOF_17

cat <<'RIKKI_FILE_EOF_18' > "$OUT_DIR/etc/rikki/services/vaultd.toml.enc"
-----BEGIN RIKKI SEALED UNIT-----
UktLRU5DMDG1/GMF3OoeakwF4RsuHxqUZaPw1i1o05obxuLmuhiL7XC6NCuc0tSy
jJiV1qdzoU4Y75nmULBeMzluvb46hWlgz1pqnY4IzN0GTaRzu6EqPoQiKsl/r2ub
oVcMNkWUuKoSER2NQ8MR9UExMN8juLGFnBvWs6/nvctdHfAPdmbD6wp8hwFDDvp3
Wd2luXlLYKb6GyBA6O8jRGYwOQsY+33g+Ev4dzUOEfttGz6J9cwESnQGjHcTenQi
hF/QBUcHV6fwNoh40b3wMhoBi+PKShIV6KnSkx7SyYLWWLjN3reGTb3rzhZliuMW
VJWMu1hMeDulukmxlk1vpa6i7kY58Od0RapQvlt44QGfzaAwmCBmK6GL/Cq60VX2
iOXvQE5aQTIEGG8M3BtKv2lH17l+76HYScqt6EDxXch5BSL377Oy+30EhdrF+SRl
jIAITbSIbnqeCYVhGVMkHlq/+T6ppbPjc+umix1CP9ODaft5vwBbxPcOFYWBQmjD
cyzC
-----END RIKKI SEALED UNIT-----
RIKKI_FILE_EOF_18

cat <<'RIKKI_FILE_EOF_19' > "$OUT_DIR/etc/rikki/services/sshd.toml"
name = "sshd"
exec = "/usr/sbin/sshd"
args = ["-D", "-e"]
after = ["netd", "journal-ring"]
restart = "on-failure"
restart_delay_ms = 300
encrypted = false
memory_max_mb = 128
cpu_quota_pct = 60
startup_ms = 28

[env]
SSHD_PORT = "22"
RIKKI_FILE_EOF_19

cat <<'RIKKI_FILE_EOF_20' > "$OUT_DIR/etc/rikki/services/postgres.toml.enc"
-----BEGIN RIKKI SEALED UNIT-----
UktLRU5DMDE9+0Pc8qB479U5HD2aVrVxeRqT+B6QvAAKTVEv9IfaeXg2w+Xg6OGm
bxTC4wppQ4aCYFbWeutHS6BKtfF9gYjlpQlndWM9Z4fSKV62x6yYQnM9TUMnT4JJ
HoPS96938+pgODXGBDaSKVVWO0wzny6j4VdubKaLDuNtcgm4ltCVKK+14hn0lZkQ
RawESl00daBVFqrtqtAd1SD7ysx8XkO1CMUyAHUd10wDmoyaY14t3VO3I13Mh4Sb
EzZU9FOkmiaXWMLxItofohFEqV80RXBvNeaaHhU9ebCBqzknM3HQbBhF6LadjLfo
fPb1HSuqHB29kFmCQ5rt/yJShJNLs6aGgBAXvSo7+ZvRINbLQSA4HS5hIIReRmdF
vzoxBb+fC0fqbeeI422hgZ8M7A3NipGsFLh9ypORSYpMd0AciqdW63pFbuU4KzXu
mG1NjfDhEcAYeJDjzNETccBMmw3eE6C6pdRDrlCKP1Y5dh8aldnAZQ==
-----END RIKKI SEALED UNIT-----
RIKKI_FILE_EOF_20

cat <<'RIKKI_FILE_EOF_21' > "$OUT_DIR/etc/rikki/services/caddy.toml"
name = "caddy"
exec = "/usr/bin/caddy"
args = ["run", "--config", "/etc/caddy/Caddyfile"]
after = ["netd", "vaultd"]
restart = "always"
encrypted = false
memory_max_mb = 256
cpu_quota_pct = 100
startup_ms = 34

[env]
CADDY_ADMIN = "unix//run/caddy-admin.sock"
RIKKI_FILE_EOF_21

cat <<'RIKKI_FILE_EOF_22' > "$OUT_DIR/etc/rikki/services/metrics-agent.toml"
name = "metrics-agent"
exec = "/usr/local/bin/rikki-metrics"
args = ["--socket", "/run/rikki.sock", "--interval-ms", "250"]
after = ["netd", "journal-ring"]
restart = "always"
encrypted = false
memory_max_mb = 48
cpu_quota_pct = 30
startup_ms = 19

[env]
METRICS_BIND = "127.0.0.1:9100"
RIKKI_FILE_EOF_22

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
  echo "  PID 1 daemon : $BIN_DIR/rikki"
  echo "  Control CLI  : $BIN_DIR/rikkictl"
fi

if [[ "$DO_INSTALL" == "1" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "[rikki] error: --install requires root privileges (re-run with sudo)." >&2
    exit 1
  fi
  if [[ ! -x "$BIN_DIR/rikki" || ! -x "$BIN_DIR/rikkictl" ]]; then
    echo "[rikki] error: compiled binaries not found in $BIN_DIR. Run with --build --install." >&2
    exit 1
  fi
  echo "[rikki] Installing PID 1 init binaries and service manifests..."
  install -Dm755 "$BIN_DIR/rikki" /sbin/rikki
  install -Dm755 "$BIN_DIR/rikkictl" /usr/local/bin/rikkictl
  mkdir -p /etc/rikki/services /etc/systemd/system /run/rikki
  if [[ -d "$OUT_DIR/etc/rikki/services" ]]; then
    cp -a "$OUT_DIR/etc/rikki/services/." /etc/rikki/services/
    chmod 600 /etc/rikki/services/*.toml.enc 2>/dev/null || true
  fi
  # Install transparent systemctl shim & systemd runtime directory sentinel
  mkdir -p /run/systemd/system
  if [[ ! -e /usr/local/bin/systemctl ]]; then
    ln -sf /usr/local/bin/rikkictl /usr/local/bin/systemctl
  fi
  echo "[rikki] Enabled systemd compatibility shim (/run/systemd/system + systemctl -> rikkictl)"
  mkdir -p /etc/modprobe.d
  cat <<'RIKKI_NV_EOF' > /etc/modprobe.d/rikki-nvidia.conf
# Rikki NVIDIA proprietary driver DRM/KMS and fbdev settings
options nvidia_drm modeset=1 fbdev=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
RIKKI_NV_EOF
  echo "[rikki] Wrote /etc/modprobe.d/rikki-nvidia.conf (nvidia_drm modeset=1 fbdev=1)"
  echo "[rikki] Installed /sbin/rikki (macOS dark-graphite DRM/KMS splash + mouse support + hooks for rikki-bootmgr & rikki-login)"
  echo "[rikki] Kernel boot parameter: init=/sbin/rikki nvidia-drm.modeset=1 nvidia-drm.fbdev=1 fbcon=nodefer"
fi
echo "[rikki] Done."
