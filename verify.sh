#!/usr/bin/env bash
# Reads the installed state and compares it with what the install writes; changes nothing. Root sees more.
#   ./verify.sh                      (same as: gdm-pin-unlock verify)
set -euo pipefail
exec "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/bin/gdm-pin-unlock" verify "$@"
