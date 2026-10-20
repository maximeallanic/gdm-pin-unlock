#!/usr/bin/env bash
# Removes the PIN: the GDM stacks go back to the distribution's, byte for byte, and every installed file is removed.
#   ./uninstall.sh [--dry-run]       (same as: sudo gdm-pin-unlock uninstall)
set -euo pipefail
exec "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/bin/gdm-pin-unlock" uninstall "$@"
