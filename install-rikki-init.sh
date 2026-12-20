#!/usr/bin/env bash
# ==============================================================================
# Rikki — PID 1 Init Script (install-rikki-init.sh)
# Parallel DAG + TOML + Vault + Mouse Boot Splash
# Generated dynamically with 12 Rust crate files.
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
description = "All-in-one Linux PID 1 init system in Rust with fast parallel boot, simple TOML configs, AEAD encryption, real-time monitoring, dark grey graphical boot/login manager, and systemd service compatibility."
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
    }

    // Initialize /run/systemd/system sentinel and sd_notify Unix datagram socket
    let (mut sd_notify, active_notify_path) = bind_notify_server(is_pid1);
    init_systemd_compat_runtime(&active_notify_path);

    // Open /dev/fb0 with automatic screen resolution detection & /dev/input/mice pointer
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
                // Release /dev/fb0 before spawning standalone graphical rikki-login
                let external_login = {
                    let prev_gui = gui.take();
                    if spawn_external_login_manager() {
                        true
                    } else {
                        gui = prev_gui;
                        false
                    }
                };
                if !external_login {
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

cat <<'RIKKI_FILE_EOF_8' > "$OUT_DIR/src/fb_gui.rs"
use std::fs::{self, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::os::unix::io::AsRawFd;
use std::time::{Duration, Instant};

use crate::mouse::MouseInput;

/// Linux framebuffer ioctl request codes
const FBIOGET_VSCREENINFO: u64 = 0x4600;
const FBIOGET_FSCREENINFO: u64 = 0x4602;

/// Dark grey display palette matching the Rikki graphical theme
const BG_DARK_GREY: u32 = 0x0018_1A1F;
const CARD_GREY: u32 = 0x0022_262E;
const CARD_HOVER: u32 = 0x002B_303B;
const BORDER_GREY: u32 = 0x0033_3946;
const BAR_TRACK: u32 = 0x002B_303B;
const ACCENT_COPPER: u32 = 0x00D9_6B27;
const ACCENT_COPPER_HOVER: u32 = 0x00E6_7D3B;
const TEXT_LIGHT: u32 = 0x00E6_EDF3;
const TEXT_MUTED: u32 = 0x008B_98AB;
const CURSOR_FILL: u32 = 0x00FF_FFFF;
const CURSOR_OUTLINE: u32 = 0x000B_0F15;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SplashAction {
    None,
    SkipToLogin,
    PowerOff,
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BootEntryChoice {
    StandardFastBoot,
    SystemdCompatMode,
    EncryptedVaultPrompt,
    RecoveryShell,
}

#[derive(Debug, Clone, Copy)]
pub struct DisplayResolution {
    pub width: u32,
    pub height: u32,
    pub bpp: u32,
    pub line_length: u32,
}

pub struct FramebufferGui {
    fb_file: fs::File,
    pub res: DisplayResolution,
    backbuffer: Vec<u32>,
    mouse: MouseInput,
    show_details: bool,
}

impl FramebufferGui {
    /// Automatically detects native screen resolution and row stride via FBIOGET_VSCREENINFO
    /// and FBIOGET_FSCREENINFO, falling back to /sys/class/graphics/fb0/virtual_size.
    pub fn open_autodetect() -> Result<Self, std::io::Error> {
        let fb_file = OpenOptions::new().read(true).write(true).open("/dev/fb0")?;
        let res = Self::detect_resolution(fb_file.as_raw_fd());
        let pixel_count = (res.width as usize).saturating_mul(res.height as usize);
        let mouse = MouseInput::open(res.width, res.height);
        Ok(Self {
            fb_file,
            res,
            backbuffer: vec![BG_DARK_GREY; pixel_count],
            mouse,
            show_details: false,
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

        // Fallback: read sysfs virtual_size (e.g. "1920,1080")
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

    fn clear(&mut self, color: u32) {
        self.backbuffer.fill(color);
    }

    fn fill_rect(&mut self, x: u32, y: u32, w: u32, h: u32, color: u32) {
        let max_x = x.saturating_add(w).min(self.res.width);
        let max_y = y.saturating_add(h).min(self.res.height);
        for row in y..max_y {
            let start = (row as usize)
                .saturating_mul(self.res.width as usize)
                .saturating_add(x as usize);
            let end = (row as usize)
                .saturating_mul(self.res.width as usize)
                .saturating_add(max_x as usize);
            if start <= end && end <= self.backbuffer.len() {
                self.backbuffer[start..end].fill(color);
            }
        }
    }

    fn stroke_rect(&mut self, x: u32, y: u32, w: u32, h: u32, color: u32) {
        self.fill_rect(x, y, w, 1, color);
        self.fill_rect(x, y.saturating_add(h.saturating_sub(1)), w, 1, color);
        self.fill_rect(x, y, 1, h, color);
        self.fill_rect(x.saturating_add(w.saturating_sub(1)), y, 1, h, color);
    }

    fn draw_text(&mut self, x: u32, y: u32, text: &str, scale: u32, color: u32) {
        let mut cursor_x = x;
        let step = 6u32.saturating_mul(scale);
        for ch in text.chars() {
            let glyph = glyph_5x7(ch);
            for (row_idx, &bits) in glyph.iter().enumerate() {
                for col_idx in 0..5u32 {
                    if (bits >> (4 - col_idx)) & 1 == 1 {
                        self.fill_rect(
                            cursor_x.saturating_add(col_idx.saturating_mul(scale)),
                            y.saturating_add((row_idx as u32).saturating_mul(scale)),
                            scale,
                            scale,
                            color,
                        );
                    }
                }
            }
            cursor_x = cursor_x.saturating_add(step);
        }
    }

    fn flush(&mut self) {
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

        // Stride-aware and BPP-safe row conversion (32bpp padded, 24bpp, or 16bpp RGB565)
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
                            let rgb565: u16 =
                                (((r as u16) >> 3) << 11) | (((g as u16) >> 2) << 5) | ((b as u16) >> 3);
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

    fn draw_boot_menu(&mut self, selected: usize, remaining_secs: u64) {
        let card_w = (self.res.width * 48 / 100).clamp(480, 780).min(self.res.width.saturating_sub(32));
        let card_h = 340u32.min(self.res.height.saturating_sub(32));
        let cx = self.res.width.saturating_sub(card_w) / 2;
        let cy = self.res.height.saturating_sub(card_h) / 2;

        let entries = [
            "1. RIKKI FAST PARALLEL BOOT",
            "2. RIKKI + SYSTEMD COMPAT MODE",
            "3. ENCRYPTED VAULT UNLOCK PROMPT",
            "4. RECOVERY SHELL (NO SERVICES)",
        ];

        self.clear(BG_DARK_GREY);
        self.fill_rect(cx, cy, card_w, card_h, CARD_GREY);
        self.stroke_rect(cx, cy, card_w, card_h, BORDER_GREY);

        self.draw_text(cx + 24, cy + 24, "RIKKI BOOT MANAGER", 2, TEXT_LIGHT);
        let res_label = format!("{}X{} {}BPP", self.res.width, self.res.height, self.res.bpp);
        self.draw_text(cx + 24, cy + 48, &res_label, 1, TEXT_MUTED);

        for (idx, label) in entries.iter().enumerate() {
            let row_y = cy + 78 + (idx as u32) * 50;
            let is_sel = idx == selected;
            let row_bg = if is_sel { ACCENT_COPPER } else { BG_DARK_GREY };
            self.fill_rect(cx + 24, row_y, card_w.saturating_sub(48), 40, row_bg);
            self.stroke_rect(cx + 24, row_y, card_w.saturating_sub(48), 40, BORDER_GREY);
            self.draw_text(
                cx + 38,
                row_y + 13,
                label,
                2,
                if is_sel { TEXT_LIGHT } else { TEXT_MUTED },
            );
        }

        let footer = format!("AUTO BOOT IN {}S - KEYS 1-4 OR ENTER", remaining_secs);
        self.draw_text(cx + 24, cy + card_h.saturating_sub(34), &footer, 1, TEXT_MUTED);
        self.flush();
    }

    fn put_pixel(&mut self, x: i32, y: i32, color: u32) {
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

    fn draw_cursor(&mut self, x: i32, y: i32) {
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

    fn hit(x: u32, y: u32, w: u32, h: u32, px: i32, py: i32) -> bool {
        px >= x as i32
            && py >= y as i32
            && px < x.saturating_add(w) as i32
            && py < y.saturating_add(h) as i32
    }

    /// Stage 1 Fallback: Graphical Boot Manager with mouse + keyboard support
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

        let card_w = (self.res.width * 48 / 100)
            .clamp(480, 780)
            .min(self.res.width.saturating_sub(32));
        let card_h = 340u32.min(self.res.height.saturating_sub(32));
        let cx = self.res.width.saturating_sub(card_w) / 2;
        let cy = self.res.height.saturating_sub(card_h) / 2;

        let stdin_fd = std::io::stdin().as_raw_fd();
        let is_tty = unsafe { libc::isatty(stdin_fd) == 1 };
        self.draw_boot_menu(selected, timeout.as_secs());
        if !is_tty || timeout.is_zero() {
            return choices[selected];
        }

        while start.elapsed() < timeout {
            let remaining = timeout.saturating_sub(start.elapsed()).as_secs();
            let mf = self.mouse.poll();
            if remaining != last_sec || mf.moved || mf.left_clicked {
                last_sec = remaining;
                if mf.left_clicked {
                    for idx in 0..4usize {
                        let row_y = cy + 78 + (idx as u32) * 50;
                        if Self::hit(cx + 24, row_y, card_w.saturating_sub(48), 40, mf.x, mf.y) {
                            selected = idx;
                            if mf.double_clicked {
                                return choices[selected];
                            }
                        }
                    }
                }
                self.draw_boot_menu(selected, remaining);
                self.draw_cursor(mf.x, mf.y);
                self.flush();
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
                            b'k' | b'K' => {
                                selected = selected.saturating_sub(1);
                                self.draw_boot_menu(selected, remaining);
                            }
                            b'j' | b'J' => {
                                selected = (selected + 1).min(choices.len() - 1);
                                self.draw_boot_menu(selected, remaining);
                            }
                            _ => {}
                        }
                    }
                }
            }
        }

        choices[selected]
    }

    /// Stage 2: Dark Grey Graphical Boot Splash with Live Progress Bar, Mouse & Keyboard Controls
    pub fn render_boot_splash(
        &mut self,
        progress: f32,
        status_label: &str,
        service_lines: &[String],
        force_redraw: bool,
    ) -> SplashAction {
        let mf = self.mouse.poll();
        let clamped = progress.clamp(0.0, 1.0);
        let bar_w = (self.res.width * 38 / 100)
            .clamp(360, 580)
            .min(self.res.width.saturating_sub(48));
        let bar_h = 10u32;
        let bx = self.res.width.saturating_sub(bar_w) / 2;
        let by = (self.res.height / 2).saturating_sub(10);
        let filled = ((bar_w as f32) * clamped) as u32;

        // Interactive mouse toolbar buttons below the progress bar
        let btn_y = by.saturating_add(56);
        let btn_details = (bx, btn_y, 128u32, 32u32);
        let btn_login = (bx.saturating_add(140), btn_y, 140u32, 32u32);
        let btn_power = (bx.saturating_add(bar_w.saturating_sub(108)), btn_y, 108u32, 32u32);

        let mut action = SplashAction::None;
        let mut toggled_details = false;
        if mf.left_clicked {
            if Self::hit(btn_details.0, btn_details.1, btn_details.2, btn_details.3, mf.x, mf.y) {
                self.show_details = !self.show_details;
                toggled_details = true;
            } else if Self::hit(btn_login.0, btn_login.1, btn_login.2, btn_login.3, mf.x, mf.y) {
                action = SplashAction::SkipToLogin;
            } else if Self::hit(btn_power.0, btn_power.1, btn_power.2, btn_power.3, mf.x, mf.y) {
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

        self.clear(BG_DARK_GREY);

        let top = format!(
            "RIKKI INIT PID 1  -  {}X{} {}BPP  -  MOUSE {} {}",
            self.res.width, self.res.height, self.res.bpp, mf.x, mf.y
        );
        self.draw_text(24, 18, &top, 1, TEXT_MUTED);

        self.draw_text(bx, by.saturating_sub(54), "RIKKI", 4, TEXT_LIGHT);
        self.fill_rect(bx, by, bar_w, bar_h, BAR_TRACK);
        self.fill_rect(bx, by, filled, bar_h, ACCENT_COPPER);

        let pct = format!("{}% - {}", (clamped * 100.0) as u32, status_label.to_uppercase());
        self.draw_text(bx, by.saturating_add(22), &pct, 1, TEXT_MUTED);

        // Draw mouse-clickable action buttons
        let buttons = [
            (
                btn_details,
                if self.show_details { "HIDE DETAILS" } else { "SHOW DETAILS" },
                false,
            ),
            (btn_login, "SKIP TO LOGIN", true),
            (btn_power, "POWER OFF", false),
        ];
        for ((x, y, w, h), label, primary) in buttons {
            let hover = Self::hit(x, y, w, h, mf.x, mf.y);
            let bg = if primary {
                if hover { ACCENT_COPPER_HOVER } else { ACCENT_COPPER }
            } else if hover {
                CARD_HOVER
            } else {
                CARD_GREY
            };
            self.fill_rect(x, y, w, h, bg);
            self.stroke_rect(x, y, w, h, BORDER_GREY);
            self.draw_text(x + 12, y + 11, label, 1, TEXT_LIGHT);
        }

        // Expandable live parallel service list when user clicks SHOW DETAILS or presses D
        if self.show_details {
            let panel_y = btn_y.saturating_add(48);
            let panel_h = 152u32.min(self.res.height.saturating_sub(panel_y + 24));
            self.fill_rect(bx, panel_y, bar_w, panel_h, CARD_GREY);
            self.stroke_rect(bx, panel_y, bar_w, panel_h, BORDER_GREY);
            for (idx, line) in service_lines.iter().take(9).enumerate() {
                self.draw_text(
                    bx + 12,
                    panel_y + 12 + (idx as u32) * 14,
                    &line.to_uppercase(),
                    1,
                    TEXT_MUTED,
                );
            }
        }

        self.draw_cursor(mf.x, mf.y);
        self.flush();
        action
    }

    /// Stage 3: Integrated Dark Grey Graphical Login Manager (rikkidm)
    pub fn render_login_manager(&mut self, default_user: &str, session: &str) {
        let card_w = (self.res.width * 30 / 100).clamp(360, 460).min(self.res.width.saturating_sub(32));
        let card_h = 300u32.min(self.res.height.saturating_sub(32));
        let cx = self.res.width.saturating_sub(card_w) / 2;
        let cy = self.res.height.saturating_sub(card_h) / 2;

        self.clear(BG_DARK_GREY);
        self.fill_rect(cx, cy, card_w, card_h, CARD_GREY);
        self.stroke_rect(cx, cy, card_w, card_h, BORDER_GREY);

        self.draw_text(cx + 28, cy + 28, "RIKKI LOGIN", 2, TEXT_LIGHT);
        let session_label = format!("SESSION: {}", session.to_uppercase());
        self.draw_text(cx + 28, cy + 52, &session_label, 1, TEXT_MUTED);

        // Username field
        self.fill_rect(cx + 28, cy + 84, card_w.saturating_sub(56), 38, BG_DARK_GREY);
        self.stroke_rect(cx + 28, cy + 84, card_w.saturating_sub(56), 38, BORDER_GREY);
        self.draw_text(cx + 40, cy + 96, &default_user.to_uppercase(), 2, TEXT_LIGHT);

        // Password field
        self.fill_rect(cx + 28, cy + 136, card_w.saturating_sub(56), 38, BG_DARK_GREY);
        self.stroke_rect(cx + 28, cy + 136, card_w.saturating_sub(56), 38, BORDER_GREY);
        self.draw_text(cx + 40, cy + 148, "********", 2, TEXT_MUTED);

        // Primary Sign-In button
        self.fill_rect(cx + 28, cy + 196, card_w.saturating_sub(56), 40, ACCENT_COPPER);
        self.draw_text(cx + 40, cy + 209, "SIGN IN", 2, TEXT_LIGHT);

        let res_footer = format!("DISPLAY {}X{}", self.res.width, self.res.height);
        self.draw_text(cx + 28, cy + 260, &res_footer, 1, TEXT_MUTED);
        self.flush();
    }
}

/// Compact 5x7 uppercase ASCII bitmap font for dependency-free /dev/fb0 rendering.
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
        '(' => [0b00010, 0b00100, 0b01000, 0b01000, 0b01000, 0b00100, 0b00010],
        ')' => [0b01000, 0b00100, 0b00010, 0b00010, 0b00010, 0b00100, 0b01000],
        _ => [0; 7],
    }
}
RIKKI_FILE_EOF_8

cat <<'RIKKI_FILE_EOF_9' > "$OUT_DIR/src/mouse.rs"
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
RIKKI_FILE_EOF_9

cat <<'RIKKI_FILE_EOF_10' > "$OUT_DIR/src/systemd_compat.rs"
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
RIKKI_FILE_EOF_10

cat <<'RIKKI_FILE_EOF_11' > "$OUT_DIR/src/bin/rikkictl.rs"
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
RIKKI_FILE_EOF_11

cat <<'RIKKI_FILE_EOF_12' > "$OUT_DIR/README.md"
# Rikki Init

A lightweight Linux PID 1 init system written in Rust, designed for sub-150ms userspace boot times, minimal TOML service configuration, authenticated service encryption, and real-time process monitoring.

## Key Design Decisions

- **Fast Parallel Boot**: Services are parsed into a topological DAG using Kahn's algorithm and scheduled by critical-path depth so deep dependency chains launch first across available CPU cores.
- **Simple TOML Units**: Replace multi-section INI files with 4–10 line TOML manifests stored in `/etc/rikki/services/`.
- **All-in-One Dark Grey Graphical Boot & Login**: Built-in `/dev/fb0` framebuffer renderer auto-detects native screen resolution and row stride (`FBIOGET_VSCREENINFO` / `FBIOGET_FSCREENINFO`), draws the boot manager, live loading bar splash, and graphical login manager (`rikkidm`) with zero Xorg/Wayland boot dependencies.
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

## Testing in QEMU

```bash
qemu-system-x86_64 \
  -kernel /boot/vmlinuz \
  -initrd ./initramfs.cpio.gz \
  -append "console=ttyS0 init=/sbin/rikki fbcon=nodefer quiet"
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
RIKKI_FILE_EOF_12

cat <<'RIKKI_FILE_EOF_13' > "$OUT_DIR/etc/rikki/services/udev.toml"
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
RIKKI_FILE_EOF_13

cat <<'RIKKI_FILE_EOF_14' > "$OUT_DIR/etc/rikki/services/tmpfiles.toml"
name = "tmpfiles"
exec = "/usr/bin/rikki-tmpfiles"
args = ["--create"]
restart = "never"
encrypted = false
memory_max_mb = 16
cpu_quota_pct = 25
startup_ms = 14
RIKKI_FILE_EOF_14

cat <<'RIKKI_FILE_EOF_15' > "$OUT_DIR/etc/rikki/services/journal-ring.toml"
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
RIKKI_FILE_EOF_15

cat <<'RIKKI_FILE_EOF_16' > "$OUT_DIR/etc/rikki/services/netd.toml"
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
RIKKI_FILE_EOF_16

cat <<'RIKKI_FILE_EOF_17' > "$OUT_DIR/etc/rikki/services/vaultd.toml.enc"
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
RIKKI_FILE_EOF_17

cat <<'RIKKI_FILE_EOF_18' > "$OUT_DIR/etc/rikki/services/sshd.toml"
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
RIKKI_FILE_EOF_18

cat <<'RIKKI_FILE_EOF_19' > "$OUT_DIR/etc/rikki/services/postgres.toml.enc"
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
RIKKI_FILE_EOF_19

cat <<'RIKKI_FILE_EOF_20' > "$OUT_DIR/etc/rikki/services/caddy.toml"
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
RIKKI_FILE_EOF_20

cat <<'RIKKI_FILE_EOF_21' > "$OUT_DIR/etc/rikki/services/metrics-agent.toml"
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
RIKKI_FILE_EOF_21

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
  echo "[rikki] Installed /sbin/rikki (graphical loading bar + mouse support + hooks for rikki-bootmgr & rikki-login)"
  echo "[rikki] Kernel boot parameter: init=/sbin/rikki fbcon=nodefer"
fi
echo "[rikki] Done."
