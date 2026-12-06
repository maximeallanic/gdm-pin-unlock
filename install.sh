#!/usr/bin/env bash
# gdm-pin-unlock: a PIN for the GDM login screen and the GNOME lock screen on Debian and Ubuntu.
#
#   curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash -s -- --dry-run
#   ./install.sh [options]            from a checkout or an unpacked release
#
# Run it as your normal user. It checks the system, shows the exact change to /etc/pam.d, replays the PIN scenarios
# on copies of your PAM stacks, asks for the PIN twice, then asks for sudo once to apply. Options: ./install.sh --help
# Docs: README.md and docs/. Uninstall: sudo gdm-pin-unlock uninstall. Checks: gdm-pin-unlock verify.
set -euo pipefail

# Pinned release fetched by the one-line install. scripts/release.sh fills both values when a release is made.
RELEASE_VERSION=0.1.0
RELEASE_SHA256='7732da31b16e878f67f89b7523083fd2a51a127c232b2b3ef4a7c6a358606640'
RELEASE_URL="https://github.com/maximeallanic/gdm-pin-unlock/releases/download/v${RELEASE_VERSION}/gdm-pin-unlock-${RELEASE_VERSION}.tar.gz"

# Runs when the script arrives through a pipe: download the pinned release, check it, hand over to its installer.
bootstrap() {
    local arg data dest
    if [[ -z $RELEASE_SHA256 ]]; then
        echo "error: no release of gdm-pin-unlock is pinned in this installer yet." >&2
        echo "       Use a checkout instead: git clone https://github.com/maximeallanic/gdm-pin-unlock && gdm-pin-unlock/install.sh" >&2
        return 1
    fi
    for arg in curl tar sha256sum; do
        command -v "$arg" >/dev/null || { echo "error: $arg is required (sudo apt install $arg)" >&2; return 1; }
    done
    data=${XDG_DATA_HOME:-$HOME/.local/share}/gdm-pin-unlock
    dest=$data/releases/$RELEASE_VERSION
    mkdir -p "$data/releases"
    # Global, not local: the EXIT trap runs after this function has returned.
    BOOTSTRAP_TMP=$(mktemp -d "$data/releases/.download.XXXXXX")
    trap 'rm -rf -- "$BOOTSTRAP_TMP"' EXIT
    local tmp=$BOOTSTRAP_TMP
    echo "Downloading gdm-pin-unlock $RELEASE_VERSION ..."
    curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp/release.tar.gz" "$RELEASE_URL"
    echo "$RELEASE_SHA256  $tmp/release.tar.gz" | sha256sum -c --quiet - ||
        { echo "error: the download does not match the pinned checksum; nothing was installed." >&2; return 1; }
    mkdir "$tmp/release"
    tar -xzf "$tmp/release.tar.gz" -C "$tmp/release" --strip-components=1 --no-same-owner
    rm -rf -- "$dest"
    mv "$tmp/release" "$dest"
    echo "Release unpacked in $dest."
    bash "$dest/install.sh" "$@"
}

# The whole file is read before anything runs: a truncated download cannot execute half a script.
if [[ -n ${BASH_SOURCE[0]:-} && -f "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh" ]]; then
    exec "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/bin/gdm-pin-unlock" install "$@"
else
    bootstrap "$@"
fi
