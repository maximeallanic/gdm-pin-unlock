#!/usr/bin/env bash
# The one-line installer (`curl ... | bash`): refuses without a pinned release, refuses a download that does not match
# the pin, and hands over to the unpacked release when it matches. curl is replaced by a stub that serves a local
# tarball, so nothing is downloaded.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

test_refuses_without_a_pinned_release() {
    local out
    # The pin is emptied here, as scripts/release.sh does when it builds the tarball: the test does not depend on
    # whether the checkout is a release commit. The pin check stops it before any download.
    out=$(sed "s/^RELEASE_SHA256=.*/RELEASE_SHA256=''/" "$ROOT/install.sh" | bash -s -- --dry-run 2>&1) &&
        t_fail "bootstrap succeeded"
    t_contains "$out" "no release of gdm-pin-unlock is pinned"
    t_not_contains "$out" "Downloading"
}

# release_setup -> a scratch dir holding release.tar.gz (this tree), a curl stub serving it, a home and a fake root.
release_setup() {
    local w
    w=$(t_scratch boot)
    mkdir -p "$w/gdm-pin-unlock-9.9.9" "$w/bin" "$w/home" "$w/root/etc/pam.d"
    cp -r "$ROOT/bin" "$ROOT/lib" "$ROOT/share" "$ROOT/install.sh" "$w/gdm-pin-unlock-9.9.9/"
    tar -C "$w" -czf "$w/release.tar.gz" gdm-pin-unlock-9.9.9
    # curl stub: copies the local tarball to the -o target, whatever the URL.
    cat >"$w/bin/curl" <<STUB
#!/bin/sh
while [ \$# -gt 0 ]; do [ "\$1" = -o ] && { cp "$w/release.tar.gz" "\$2"; exit 0; }; shift; done
exit 1
STUB
    chmod 755 "$w/bin/curl"
    cp "$FIXTURES/debian"/* "$w/root/etc/pam.d/"
    printf 'ID=debian\n' >"$w/root/etc/os-release"
    printf '%s' "$w"
}

# piped W SHA ARGS...: install.sh pinned to SHA, piped to bash as the one-liner does.
piped() {
    local w=$1 sha=$2
    shift 2
    sed -e "s/^RELEASE_SHA256=.*/RELEASE_SHA256='$sha'/" -e 's/^RELEASE_VERSION=.*/RELEASE_VERSION=9.9.9/' "$ROOT/install.sh" |
        PATH="$w/bin:$PATH" XDG_DATA_HOME="$w/home" GDM_PIN_UNLOCK_SYSROOT="$w/root" bash -s -- "$@" 2>&1
}

test_matching_download_is_unpacked_and_run() {
    local w out
    w=$(release_setup)
    out=$(piped "$w" "$(sha256sum "$w/release.tar.gz" | cut -d' ' -f1)" --dry-run) || { printf '%s\n' "$out"; t_fail "bootstrap failed"; }
    t_contains "$out" "Downloading gdm-pin-unlock 9.9.9"
    t_contains "$out" "Release unpacked in $w/home/gdm-pin-unlock/releases/9.9.9"
    t_contains "$out" "Dry run: nothing was changed."
    [[ -x $w/home/gdm-pin-unlock/releases/9.9.9/bin/gdm-pin-unlock ]] || t_fail "release not kept"
}

test_tampered_download_is_refused() {
    local w out
    w=$(release_setup)
    out=$(piped "$w" "$(printf '0%.0s' {1..64})" --dry-run) && t_fail "a tampered download ran"
    t_contains "$out" "does not match the pinned checksum"
    t_not_contains "$out" "Checking this system"
    [[ ! -e $w/home/gdm-pin-unlock/releases/9.9.9 ]] || t_fail "a tampered release was unpacked"
}

run_tests
