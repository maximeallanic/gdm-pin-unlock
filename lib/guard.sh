# shellcheck shell=bash
# guard: what keeps a PIN from silently going stale. A right PIN ends the auth phase before common-auth, so a module
# added to common-auth after the install (pam-auth-update, libpam-u2f, sssd...) would be skipped. dpkg (an apt hook)
# and systemd (a path unit on /etc/pam.d) run `gdm-pin-unlock guard` after every change; it runs verify and, when
# something is wrong, takes the PIN lines out of the two GDM stacks, which puts the password back in charge. Fail
# safe: a false alarm costs the PIN, never the way in. Sourced, never run.

# write_stacks DIR: DIR/{gdm-password,gdm-fingerprint} into /etc/pam.d, atomically each; 1 as soon as one fails.
write_stacks() {
    local f
    for f in "$PWD_STACK" "$FP_STACK"; do
        write_file_atomic "$(sys "$PAM_DIR")/$f" 644 <"$1/$f" || return 1
    done
}

guard_main() {
    need_root
    take_lock
    installed || return 0
    local report
    if report=$(verify_main --quiet 2>&1); then return 0; fi

    warn "the PAM stacks are no longer what gdm-pin-unlock installed, or no longer safe for a PIN:"
    printf '%s\n' "$report" | sed 's/^/    /' >&2
    local work
    work=$(mktemp -d)
    cp "$(sys "$PAM_DIR")/$PWD_STACK" "$(sys "$PAM_DIR")/$FP_STACK" "$work/"
    pin_pam_remove "$work/$PWD_STACK" "$work/$FP_STACK"
    if write_stacks "$work"; then
        rm -rf -- "$work"
        warn "the PIN is withdrawn from the GDM login and lock screens: the password and fingerprint are in charge again."
        warn "To get the PIN back: fix the cause above, then 'sudo gdm-pin-unlock uninstall' and run the installer again."
        return 0
    fi
    rm -rf -- "$work"
    die "could not withdraw the PIN lines from $PAM_DIR: remove the lines marked '$PIN_PAM_MARK' from $PWD_STACK and $FP_STACK by hand"
}

# install_guard: (root) the apt hook and the path unit.
install_guard() {
    install -d -m 755 "$(sys "$(dirname "$APT_HOOK")")" "$(sys "$(dirname "$GUARD_SERVICE")")"
    cat >"$(sys "$APT_HOOK")" <<EOF
// gdm-pin-unlock: after every dpkg run, check that the PIN is still safe (see docs/security.md).
DPkg::Post-Invoke { "if [ -x $CLI_LINK ]; then $CLI_LINK guard || true; fi"; };
EOF
    cat >"$(sys "$GUARD_SERVICE")" <<EOF
[Unit]
Description=gdm-pin-unlock: withdraw the PIN if the PAM stacks stopped being safe

[Service]
Type=oneshot
ExecStart=$CLI_LINK guard
EOF
    cat >"$(sys "$GUARD_PATH")" <<EOF
[Unit]
Description=gdm-pin-unlock: watch $PAM_DIR

[Path]
PathChanged=$PAM_DIR

[Install]
WantedBy=multi-user.target
EOF
    chmod 644 "$(sys "$APT_HOOK")" "$(sys "$GUARD_SERVICE")" "$(sys "$GUARD_PATH")"
    if ! under_test_prefix && [[ -d /run/systemd/system ]]; then
        { systemctl daemon-reload && systemctl enable --now "${GUARD_PATH##*/}" >/dev/null 2>&1; } ||
            warn "could not start ${GUARD_PATH##*/}: the apt hook still runs the guard after package changes"
    fi
}

# remove_guard: (root) the same files, by exact path.
remove_guard() {
    if ! under_test_prefix && [[ -d /run/systemd/system ]]; then
        systemctl disable --now "${GUARD_PATH##*/}" >/dev/null 2>&1 || true
    fi
    local p
    for p in "$APT_HOOK" "$GUARD_SERVICE" "$GUARD_PATH"; do rm -f -- "$(sys "$p")"; done
    if ! under_test_prefix && [[ -d /run/systemd/system ]]; then systemctl daemon-reload || true; fi
}
