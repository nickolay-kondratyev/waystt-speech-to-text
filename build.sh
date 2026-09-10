#!/usr/bin/env bash
# Rebuild waystt and install it over the copy in ~/.local/bin.
#
# Run this after changing Rust sources or build settings (Cargo.toml, .cargo/config.toml)
# so the keybind picks up the new binary. waystt is spawned per press by waystt-ptt,
# so there is no daemon to restart — the next press uses the new binary.
#
# Usage: ./build.sh
#
# The actual build/install steps live in setup_for_fedora.sh's 'build' phase; this
# script only exposes them under an obvious name (DRY: one definition of "how to build").

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# setup_for_fedora.sh only auto-runs main() when executed directly, so sourcing it
# just defines the phase functions.
source "${script_dir}/setup_for_fedora.sh"
phase_build
