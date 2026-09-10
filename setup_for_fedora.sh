#!/usr/bin/env bash
#
# setup_for_fedora.sh — one-shot setup for waystt push-to-talk speech-to-text
# on Fedora + Wayland, using the OpenAI Whisper provider.
#
# Idempotent: safe to re-run. Each phase checks before acting.
#
# Phases:
#   1. deps       Install system packages via dnf (needs sudo)
#   2. ydotool    Configure ydotool so transcribed text types into focused window
#   3. build      cargo build --release and install the binary to ~/.local/bin
#   4. config     Write ~/.config/waystt/.env from the OpenAI key env var
#   5. keybind    Print compositor-specific push-to-talk keybind instructions
#
# Usage:
#   OPEN_AI_API_KEY=sk-... ./setup_for_fedora.sh            # run all phases
#   ./setup_for_fedora.sh deps ydotool build config keybind # run selected phases
#   ./setup_for_fedora.sh --help
#
# The OpenAI key is read from $OPEN_AI_API_KEY (falling back to $OPENAI_API_KEY).
# It is written to the config file with 0600 perms and never printed.

set -euo pipefail

# --- constants ---------------------------------------------------------------
readonly BIN_DIR="${HOME}/.local/bin"
readonly CONFIG_DIR="${HOME}/.config/waystt"
readonly CONFIG_FILE="${CONFIG_DIR}/.env"
# System packages:
#   pipewire-pulseaudio  runtime audio
#   rust cargo clang cmake gcc-c++  build toolchain (clang/cmake for whisper-rs)
#   alsa-lib-devel pkgconf-pkg-config  cpal links ALSA via pkg-config
#   openssl-devel  reqwest's native TLS
#   ydotool wl-clipboard  typing + clipboard output
readonly DNF_PACKAGES=(
  pipewire-pulseaudio
  rust cargo clang cmake gcc-c++
  alsa-lib-devel pkgconf-pkg-config openssl-devel
  ydotool wl-clipboard
)
readonly YDOTOOL_SOCKET_LINE='export YDOTOOL_SOCKET=/tmp/.ydotool_socket'

# --- logging -----------------------------------------------------------------
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# --- phase: deps -------------------------------------------------------------
phase_deps() {
  log "Installing system packages"
  command -v dnf >/dev/null 2>&1 || die "dnf not found — this script targets Fedora."
  # dnf install is idempotent: already-present packages are a no-op.
  sudo dnf install -y "${DNF_PACKAGES[@]}"
  ok "System packages present"
}

# --- phase: ydotool ----------------------------------------------------------
phase_ydotool() {
  log "Configuring ydotool (types transcribed text into the focused window)"

  if id -nG "${USER}" | tr ' ' '\n' | grep -qx input; then
    ok "User already in 'input' group"
  else
    sudo usermod -a -G input "${USER}"
    warn "Added ${USER} to 'input' group — log out and back in for this to take effect."
  fi

  # Fedora runs ydotoold as root, which creates the socket root-only (0600) so a
  # normal user cannot connect. Override ExecStart to pin the socket path and
  # hand its ownership to this user via --socket-own.
  local override_dir="/etc/systemd/system/ydotool.service.d"
  sudo mkdir -p "${override_dir}"
  sudo tee "${override_dir}/override.conf" >/dev/null <<EOF
[Service]
ExecStart=
ExecStart=/usr/bin/ydotoold --socket-path=/tmp/.ydotool_socket --socket-own=$(id -u):$(id -g)
EOF
  sudo systemctl daemon-reload
  ok "Installed ydotoold socket-ownership override"

  sudo systemctl enable ydotool.service
  sudo systemctl restart ydotool.service
  ok "ydotool.service enabled and (re)started"

  # YDOTOOL_SOCKET must be exported in the shell that launches waystt.
  local rc="${HOME}/.bashrc"
  if grep -qF "${YDOTOOL_SOCKET_LINE}" "${rc}" 2>/dev/null; then
    ok "YDOTOOL_SOCKET already set in ${rc}"
  else
    printf '%s\n' "${YDOTOOL_SOCKET_LINE}" >> "${rc}"
    ok "Appended YDOTOOL_SOCKET to ${rc} (open a new shell to pick it up)"
  fi
}

# --- phase: build ------------------------------------------------------------
phase_build() {
  log "Building waystt (release)"
  # rustup installs cargo into ~/.cargo/bin, which non-login shells (and keybind/cron
  # environments) do not have on PATH.
  [[ -x "${HOME}/.cargo/bin/cargo" ]] && PATH="${HOME}/.cargo/bin:${PATH}"
  command -v cargo >/dev/null 2>&1 || die "cargo not found — run the 'deps' phase first, or install rustup."
  local script_dir
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [[ -f "${script_dir}/Cargo.toml" ]] || die "Cargo.toml not found in ${script_dir} — run this script from the waystt repo."

  ( cd "${script_dir}" && cargo build --release )

  mkdir -p "${BIN_DIR}"
  install -m 0755 "${script_dir}/target/release/waystt" "${BIN_DIR}/waystt"
  ok "Installed waystt -> ${BIN_DIR}/waystt"

  # Install the push-to-talk launcher (the thing you actually bind to a key).
  install -m 0755 "${script_dir}/waystt-ptt.sh" "${BIN_DIR}/waystt-ptt"
  ok "Installed waystt-ptt -> ${BIN_DIR}/waystt-ptt"

  case ":${PATH}:" in
    *":${BIN_DIR}:"*) ok "${BIN_DIR} is on PATH" ;;
    *) warn "${BIN_DIR} is not on PATH — add: export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
  esac
}

# --- phase: config -----------------------------------------------------------
# Writes CONFIG_FILE for the OpenAI provider. Reads the key from
# OPEN_AI_API_KEY (preferred) or OPENAI_API_KEY. Never prints the key.
phase_config() {
  log "Writing waystt config"
  local key="${OPEN_AI_API_KEY:-${OPENAI_API_KEY:-}}"
  [[ -n "${key}" ]] || die "No API key found. Set OPEN_AI_API_KEY (or OPENAI_API_KEY) and re-run the 'config' phase."

  mkdir -p "${CONFIG_DIR}"
  # Create with restrictive perms *before* writing the secret.
  umask 077
  cat > "${CONFIG_FILE}" <<EOF
# Generated by setup_for_fedora.sh
TRANSCRIPTION_PROVIDER=openai
OPENAI_API_KEY=${key}
ENABLE_AUDIO_FEEDBACK=true
BEEP_VOLUME=0.1
EOF
  chmod 600 "${CONFIG_FILE}"
  ok "Wrote ${CONFIG_FILE} (0600, key not printed)"
}

# --- phase: keybind ----------------------------------------------------------
phase_keybind() {
  log "Push-to-talk keybind (manual — compositor-specific)"
  local launcher="${BIN_DIR}/waystt-ptt"
  local desktop="${XDG_CURRENT_DESKTOP:-unknown}"

  cat <<EOF

Bind a key to the launcher script. It toggles recording: first press starts,
second press transcribes and types the result into the focused window.
Pass 'copy' instead of 'type' to send the text to the clipboard.

Command to bind:
  ${launcher} type

Detected desktop: ${desktop}
EOF

  case "${desktop,,}" in
    *gnome*)
      cat <<EOF
GNOME: Settings → Keyboard → View and Customize Shortcuts → Custom Shortcuts →
add a shortcut. Set the command to (use the full path — the keybind env has no PATH):
  ${launcher} type
Assign a key such as Super+R.
EOF
      ;;
    *hyprland*)
      cat <<EOF
Hyprland: add to ~/.config/hypr/hyprland.conf:
  bind = SUPER, R, exec, ${launcher} type
EOF
      ;;
    *niri*)
      cat <<EOF
Niri: add to ~/.config/niri/config.kdl under binds { }:
  Mod+R { spawn "${launcher}" "type"; }
EOF
      ;;
    *)
      warn "Unknown compositor — bind '${launcher} type' using your desktop's keyboard settings."
      ;;
  esac

  cat <<EOF

Quick test before binding (clipboard mode, no ydotool needed):
  ${launcher} copy   # start (listen for "ding dong"), then speak
  ${launcher} copy   # run again to transcribe; then check with: wl-paste
EOF
}

# --- orchestration -----------------------------------------------------------
usage() {
  sed -n '3,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

main() {
  local phases=("$@")
  if [[ ${#phases[@]} -eq 0 ]]; then
    phases=(deps ydotool build config keybind)
  fi
  for p in "${phases[@]}"; do
    case "${p}" in
      -h|--help) usage; return 0 ;;
      deps)    phase_deps ;;
      ydotool) phase_ydotool ;;
      build)   phase_build ;;
      config)  phase_config ;;
      keybind) phase_keybind ;;
      *) die "Unknown phase: ${p} (valid: deps ydotool build config keybind)" ;;
    esac
  done
  log "Done."
}

# Only auto-run when executed directly (so functions can be sourced for tests).
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
