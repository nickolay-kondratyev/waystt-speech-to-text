#!/usr/bin/env bash
#
# waystt-ptt.sh — push-to-talk toggle for waystt, meant to be bound to a key.
#
# First press: starts waystt (begins recording).
# Second press: signals the running waystt to transcribe, emit the text, and exit.
#
# Output mode (arg or WAYSTT_PTT_MODE env, default "type"):
#   type   Type the text into the focused window via ydotool.
#   copy   Copy the text to the Wayland clipboard via wl-copy.
#
# Bound keybinds run in a minimal environment that does NOT source ~/.bashrc,
# so we set YDOTOOL_SOCKET here rather than relying on the login shell.

set -euo pipefail

export YDOTOOL_SOCKET="${YDOTOOL_SOCKET:-/tmp/.ydotool_socket}"
# waystt is installed to ~/.local/bin, which may be absent from a keybind's PATH.
export PATH="${HOME}/.local/bin:${PATH}"

readonly MODE="${1:-${WAYSTT_PTT_MODE:-type}}"

case "${MODE}" in
  type) pipe_cmd=(ydotool type --file -) ;;
  copy) pipe_cmd=(wl-copy) ;;
  *) echo "waystt-ptt: unknown mode '${MODE}' (use 'type' or 'copy')" >&2; exit 2 ;;
esac

if pgrep -x waystt >/dev/null 2>&1; then
  # Already recording -> stop, transcribe, and let it exit.
  pkill --signal SIGUSR1 waystt
else
  # Not running -> start recording, detached so it outlives this keybind process.
  setsid waystt --pipe-to "${pipe_cmd[@]}" >/dev/null 2>&1 < /dev/null &
fi
