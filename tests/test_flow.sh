#!/usr/bin/env bash
# install, verify, set-pin, uninstall end to end, into a test prefix holding stock stacks (GDM_PIN_UNLOCK_SYSROOT).
# The scenario harness runs for real on the prefix's stacks; nothing outside the prefix is written.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
PIN=482915

# prefix [DISTRO] -> a fake root with that distribution's stock stacks.
prefix() {
    local r d=${1:-debian}
    r=$(t_scratch root)
    mkdir -p "$r/etc/pam.d"
    cp "$FIXTURES/$d"/* "$r/etc/pam.d/"
    printf 'ID=%s\n' "${d%%-*}" >"$r/etc/os-release"
    printf '%s' "$r"
}
# answers LINE... -> a file standing for the terminal.
answers() { local f; f=$(t_scratch tty)/tty; printf '%s\n' "$@" >"$f"; printf '%s' "$f"; }
gpu() { GDM_PIN_UNLOCK_SYSROOT=$R GDM_PIN_UNLOCK_TTY=${TTY_FILE:-/nonexistent} "$ROOT/bin/gdm-pin-unlock" "$@"; }
# pin_matches PINFILE CODE: pam_pwdfile accepts CODE for the current user with that file.
pin_matches() {
    local c
    c=$(t_scratch conf)
    printf 'auth required pam_pwdfile.so pwdfile=%s nodelay\n' "$1" >"$c/check"
    python3 -I "$ROOT/lib/pam_auth.py" "$c" check "$(id -un)" "$2" >/dev/null
}
# tree DIR: a listing of every file with its checksum and mode, to prove that nothing changed.
# /run holds only the lock file, a runtime artefact that is not part of the installed state.
tree() { (cd "$1" && find . -xdev -path ./run -prune -o -type f -exec sha256sum {} + | sort && find . -xdev -path ./run -prune -o -printf '%p %m\n' | sort); }

test_dry_run_shows_the_diff_and_changes_nothing() {
    local R out before
    R=$(prefix)
    before=$(tree "$R")
    out=$(GDM_PIN_UNLOCK_SYSROOT=$R "$ROOT/install.sh" --dry-run 2>&1) || { printf '%s\n' "$out"; t_fail "dry run failed"; }
    t_contains "$out" "+auth	[success=ignore default=4]	pam_faillock.so preauth conf=/etc/security/gdm-pin-unlock/faillock.conf	# gdm-pin-unlock"
    t_contains "$out" "-auth	required	pam_fprintd.so"
    t_contains "$out" "ok 11 - a user without a PIN still unlocks with the password"
    t_contains "$out" "Dry run: nothing was changed."
    t_eq "$(tree "$R")" "$before" "the prefix changed"
}

test_install_verify_uninstall_round_trip() {
    local R out d me
    me=$(id -un)
    for d in debian ubuntu; do
        R=$(prefix "$d")
        TTY_FILE=$(answers "$PIN" "$PIN")
        out=$(TTY_FILE=$TTY_FILE gpu install --yes 2>&1) || { printf '%s\n' "$out"; t_fail "install failed on $d"; }
        t_contains "$out" "Rollback now: sudo cp -a /var/backups/gdm-pin-unlock/pam.d-"
        t_eq "$(grep -c '# gdm-pin-unlock$' "$R/etc/pam.d/gdm-password")" 6
        t_eq "$(stat -c %a "$R/etc/security/gdm-pin-unlock/pin.passwd")" 600
        t_eq "$(cut -d: -f1 "$R/etc/security/gdm-pin-unlock/pin.passwd")" "$me"
        # The stored hash is the PIN typed: pam_pwdfile itself accepts it and refuses another code.
        pin_matches "$R/etc/security/gdm-pin-unlock/pin.passwd" "$PIN"
        t_false pin_matches "$R/etc/security/gdm-pin-unlock/pin.passwd" 000000
        t_same_file "$ROOT/share/reset-counter" "$R/usr/local/libexec/gdm-pin-unlock-reset"
        t_same_file "$FIXTURES/$d/gdm-password" "$R/var/lib/gdm-pin-unlock/stock/gdm-password"
        t_same_file "$FIXTURES/$d/gdm-password" "$(echo "$R"/var/backups/gdm-pin-unlock/pam.d-*/gdm-password)"
        [[ -x $R/usr/local/lib/gdm-pin-unlock/bin/gdm-pin-unlock ]] || t_fail "program not installed"
        t_eq "$(readlink "$R/usr/local/sbin/gdm-pin-unlock")" /usr/local/lib/gdm-pin-unlock/bin/gdm-pin-unlock

        out=$(gpu verify 2>&1) || { printf '%s\n' "$out"; t_fail "verify failed after install on $d"; }
        t_contains "$out" "has exactly the expected PIN lines"
        t_contains "$out" "$me: 0 PIN failure(s) recorded"

        out=$(gpu install --yes 2>&1)
        t_contains "$out" "already installed"

        out=$(gpu uninstall 2>&1) || { printf '%s\n' "$out"; t_fail "uninstall failed on $d"; }
        t_contains "$out" "byte for byte what they were before the install"
        t_same_file "$FIXTURES/$d/gdm-password" "$R/etc/pam.d/gdm-password"
        t_same_file "$FIXTURES/$d/gdm-fingerprint" "$R/etc/pam.d/gdm-fingerprint"
        for f in etc/security/gdm-pin-unlock var/lib/gdm-pin-unlock usr/local/lib/gdm-pin-unlock \
            usr/local/libexec/gdm-pin-unlock-reset usr/local/sbin/gdm-pin-unlock; do
            [[ ! -e $R/$f && ! -L $R/$f ]] || t_fail "$f left after uninstall"
        done
        [[ -d $R/var/backups/gdm-pin-unlock ]] || t_fail "backups removed"
        out=$(gpu verify 2>&1)
        t_contains "$out" "not installed"
    done
}

# installed_prefix -> a prefix where install ran.
installed_prefix() {
    local R
    R=$(prefix)
    TTY_FILE=$(answers "$PIN" "$PIN") GDM_PIN_UNLOCK_SYSROOT=$R GDM_PIN_UNLOCK_TTY=$(answers "$PIN" "$PIN") \
        "$ROOT/bin/gdm-pin-unlock" install --yes >/dev/null 2>&1 || t_fail "install failed"
    printf '%s' "$R"
}

test_verify_catches_tampering() {
    local R out
    R=$(installed_prefix)
    # Swap the PIN check and the reset hook: same lines, wrong order.
    sed -i '4{h;d};5{G}' "$R/etc/pam.d/gdm-password"
    out=$(gpu verify 2>&1) && t_fail "verify passed a reordered stack"
    t_contains "$out" "differs from what the install writes"
    R=$(installed_prefix)
    chmod 644 "$R/etc/security/gdm-pin-unlock/pin.passwd"
    printf 'nobody:\n' >>"$R/etc/security/gdm-pin-unlock/pin.passwd"
    out=$(gpu verify 2>&1) && t_fail "verify passed a world-readable PIN file with an empty hash"
    t_contains "$out" "must be 600"
    t_contains "$out" "malformed lines (line 2)"
    R=$(installed_prefix)
    sed -i 's/^deny = 5$/deny = 9/' "$R/etc/security/gdm-pin-unlock/faillock.conf"
    out=$(gpu verify 2>&1) && t_fail "verify passed a changed counter configuration"
    t_contains "$out" "faillock.conf missing or changed"
}

test_set_pin_replaces_the_hash_and_remove_pin_drops_it() {
    local R before out
    R=$(installed_prefix)
    before=$(cat "$R/etc/security/gdm-pin-unlock/pin.passwd")
    out=$(TTY_FILE=$(answers 907153 907153) gpu set-pin 2>&1) || { printf '%s\n' "$out"; t_fail "set-pin failed"; }
    [[ $(cat "$R/etc/security/gdm-pin-unlock/pin.passwd") != "$before" ]] || t_fail "hash unchanged"
    t_eq "$(wc -l <"$R/etc/security/gdm-pin-unlock/pin.passwd")" 1
    gpu remove-pin >/dev/null
    t_eq "$(wc -c <"$R/etc/security/gdm-pin-unlock/pin.passwd")" 0
}

test_guard_withdraws_the_pin_when_common_auth_becomes_unsafe() {
    local R out f
    R=$(prefix debian)
    TTY_FILE=$(answers "$PIN" "$PIN")
    TTY_FILE=$TTY_FILE gpu install --yes >/dev/null 2>&1 || t_fail "install failed"
    for f in etc/apt/apt.conf.d/99gdm-pin-unlock etc/systemd/system/gdm-pin-unlock-guard.path \
        etc/systemd/system/gdm-pin-unlock-guard.service; do
        [[ -f $R/$f ]] || t_fail "$f not installed"
    done
    out=$(gpu guard 2>&1) || t_fail "guard failed on a healthy install"
    t_eq "$out" ""
    t_eq "$(grep -c '# gdm-pin-unlock$' "$R/etc/pam.d/gdm-password")" 6
    printf 'auth\trequired\tpam_u2f.so\n' >>"$R/etc/pam.d/common-auth"
    out=$(gpu guard 2>&1) || { printf '%s\n' "$out"; t_fail "guard failed on an unsafe common-auth"; }
    t_contains "$out" "pam_u2f.so"
    t_contains "$out" "PIN is withdrawn"
    t_false grep -q '# gdm-pin-unlock$' "$R/etc/pam.d/gdm-password" "$R/etc/pam.d/gdm-fingerprint"
    t_same_file "$FIXTURES/debian/gdm-password" "$R/etc/pam.d/gdm-password"
    t_same_file "$FIXTURES/debian/gdm-fingerprint" "$R/etc/pam.d/gdm-fingerprint"
    out=$(gpu guard 2>&1) || t_fail "guard failed once the PIN is withdrawn"
    t_eq "$out" ""
    out=$(gpu uninstall 2>&1) || { printf '%s\n' "$out"; t_fail "uninstall failed after a withdrawal"; }
    [[ ! -e $R/etc/apt/apt.conf.d/99gdm-pin-unlock && ! -e $R/etc/systemd/system/gdm-pin-unlock-guard.path ]] ||
        t_fail "guard files left after uninstall"
}

test_apply_refuses_stacks_changed_since_the_preview() {
    local R out before
    R=$(prefix)
    before=$(tree "$R")
    out=$(printf '%s\n' "$(printf %s "$PIN" | mkpasswd -m yescrypt -s)" |
        gpu _apply --user "$(id -un)" --sha 0 0 0 2>&1) && t_fail "applied on other stacks"
    t_contains "$out" "changed since they were shown and tested"
    t_eq "$(tree "$R")" "$before"
}

test_remote_login_needs_explicit_consent() {
    local R out
    R=$(prefix)
    mkdir -p "$R/etc/systemd/system/graphical.target.wants"
    ln -s /usr/lib/systemd/system/gnome-remote-desktop.service "$R/etc/systemd/system/graphical.target.wants/"
    out=$(gpu install --dry-run 2>&1) && t_fail "installed with remote login enabled"
    t_contains "$out" "--allow-remote-login"
    out=$(gpu install --dry-run --allow-remote-login 2>&1) || { printf '%s\n' "$out"; t_fail "flag ignored"; }
}

test_install_refuses_a_modified_common_auth() {
    local R out before
    R=$(prefix)
    printf 'auth required pam_u2f.so\n' >>"$R/etc/pam.d/common-auth"
    before=$(tree "$R")
    out=$(gpu install --dry-run 2>&1) && t_fail "accepted pam_u2f"
    t_contains "$out" "second factor"
    t_contains "$out" "Nothing was changed."
    t_eq "$(tree "$R")" "$before"
}

run_tests
