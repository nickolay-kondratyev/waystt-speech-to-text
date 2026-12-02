#!/usr/bin/env bash
#
# waystt-ptt.sh — push-to-talk toggle for waystt, meant to be bound to a key.
#
# First press: starts waystt (begins recording).
# Second press: signals the running waystt to transcribe, emit the text, and exit.
#
# Output mode (arg or WAYSTT_PTT_MODE env, default "type"):
#   type   Type the text into the focused window via ydotool.
#   paste  Put the text on the clipboard and send Ctrl+V — fastest, inserts the
#          whole block at once regardless of length. Replaces clipboard contents
#          and needs the target app to support Ctrl+V paste.
#   copy   Copy the text to the Wayland clipboard via wl-copy (no auto-paste).
#
# Log file (WAYSTT_PTT_LOG_FILE env, default ~/.local/state/waystt/waystt-ptt.log):
# waystt's output is appended there. A failed run also raises a desktop notification.
#
# Bound keybinds run in a minimal environment that does NOT source ~/.bashrc,
# so we set YDOTOOL_SOCKET here rather than relying on the login shell.

set -euo pipefail

export YDOTOOL_SOCKET="${YDOTOOL_SOCKET:-/tmp/.ydotool_socket}"
# waystt is installed to ~/.local/bin, which may be absent from a keybind's PATH.
export PATH="${HOME}/.local/bin:${PATH}"

# Per-key delay (ms) for 'type' mode. ydotool defaults to ~20ms, which is slow
# for long transcriptions; 0 types as fast as the daemon allows.
readonly KEY_DELAY="${WAYSTT_KEY_DELAY:-0}"

readonly MODE="${1:-${WAYSTT_PTT_MODE:-type}}"

# waystt's own output (transcription errors, API error codes) is appended here.
readonly LOG_FILE="${WAYSTT_PTT_LOG_FILE:-${XDG_STATE_HOME:-${HOME}/.local/state}/waystt/waystt-ptt.log}"

case "${MODE}" in
  type)  pipe_cmd=(ydotool type --key-delay "${KEY_DELAY}" --file -) ;;
  # Ctrl+V via evdev keycodes: leftctrl=29, v=47 (press ctrl, tap v, release ctrl).
  paste) pipe_cmd=(sh -c 'wl-copy && ydotool key 29:1 47:1 47:0 29:0') ;;
  copy)  pipe_cmd=(wl-copy) ;;
  *) echo "waystt-ptt: unknown mode '${MODE}' (use 'type', 'paste', or 'copy')" >&2; exit 2 ;;
esac

if pgrep -x waystt >/dev/null 2>&1; then
  # Already recording -> stop, transcribe, and let it exit.
  pkill --signal SIGUSR1 waystt
else
  # Not running -> start recording, detached so it outlives this keybind process.
  #
  # WHY log + notify: waystt runs detached from a keybind, so without this an API
  # failure (bad key, quota used up, network) is invisible: "pressed the key,
  # nothing happened". waystt prints the HTTP status and API error code to stderr
  # and exits non-zero on failure.
  mkdir -p "${LOG_FILE%/*}"
  echo "$(date -Is) waystt-ptt: starting waystt mode=[${MODE}]" >> "${LOG_FILE}"
  WAYSTT_PTT_LOG_FILE="${LOG_FILE}" setsid bash -c '
    waystt "$@" >> "${WAYSTT_PTT_LOG_FILE}" 2>&1
    exit_code=$?
    echo "$(date -Is) waystt-ptt: waystt exited exit_code=[${exit_code}]" >> "${WAYSTT_PTT_LOG_FILE}"
    if [[ "${exit_code}" -ne 0 ]] && command -v notify-send > /dev/null; then
      notify-send --urgency=critical "Speech-to-text failed" \
        "waystt exit_code=[${exit_code}]. Details: tail ${WAYSTT_PTT_LOG_FILE}"
    fi
  ' waystt-ptt-runner --pipe-to "${pipe_cmd[@]}" > /dev/null 2>&1 < /dev/null &
fi
