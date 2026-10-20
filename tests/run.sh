#!/usr/bin/env bash
# Runs every test. Nothing touches the system: stacks are copies, installs go into a test prefix.
#   tests/run.sh             all test files
#   tests/run.sh pin         only tests/test_pin.sh
set -uo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# Scratch space on disk, not in /tmp (it can be RAM-backed or noexec); removed at exit.
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}"
TEST_TMPDIR=$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/gdm-pin-unlock-tests.XXXXXX")
export TEST_TMPDIR
export PYTHONDONTWRITEBYTECODE=1
trap 'rm -rf -- "$TEST_TMPDIR"' EXIT
failed=()
pattern=${1:-*}
for t in "$ROOT"/tests/test_$pattern.sh; do
    printf '\n== %s\n' "${t#"$ROOT"/}"
    bash "$t" || failed+=("${t#"$ROOT"/}")
done
printf '\n'
if ((${#failed[@]})); then
    printf 'FAILED: %s\n' "${failed[@]}"
    exit 1
fi
echo "All tests passed."
