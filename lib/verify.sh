# shellcheck shell=bash
# verify: reads the installed state and compares it with what the install writes, without changing anything.
# Runs as root (everything) or as a user (all but the PIN file's content and the counters). Sourced, never run.

# verify_main [--quiet]: OK/KO lines (KO only with --quiet); returns 1 if anything is KO.
verify_main() {
    local quiet=0 ko=0
    [[ ${1:-} == --quiet ]] && quiet=1
    ok() { ((quiet)) || printf '%sOK%s   %s\n' "$C_GREEN" "$C_OFF" "$1"; }
    bad() { printf '%sKO%s   %s\n' "$C_RED" "$C_OFF" "$1"; ko=1; }
    info() { ((quiet)) || printf '%sINFO%s %s\n' "$C_YELLOW" "$C_OFF" "$1"; }

    local pamdir
    pamdir=$(sys "$PAM_DIR")
    if detect_distro >/dev/null 2>&1; then ok "distribution supported"; else bad "distribution not supported"; fi
    if ! installed; then
        info "not installed: no gdm-pin-unlock lines in $PAM_DIR/$PWD_STACK or $FP_STACK"
        local p
        for p in "$PIN_FILE" "$CONF_FILE" "$RESET_HOOK" "$TALLY_DIR" "$LIB_DIR"; do
            [[ -e $(sys "$p") ]] && bad "leftover $p (sudo gdm-pin-unlock uninstall removes it)"
        done
        return "$ko"
    fi

    # The installed stacks must be exactly what the install writes on them: rebuild that from the stacks themselves
    # (PIN lines out, then in again) and compare, so a reordered, partial or hand-edited line is caught.
    local t f
    t=$(mktemp -d)
    if pin_pam_render "$pamdir" "$t" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK" 2>"$t/why"; then
        for f in "$PWD_STACK" "$FP_STACK"; do
            if cmp -s "$t/$f" "$pamdir/$f"; then
                ok "$PAM_DIR/$f has exactly the expected PIN lines"
            else
                bad "$PAM_DIR/$f differs from what the install writes:"
                diff -u --label expected --label "$PAM_DIR/$f" "$t/$f" "$pamdir/$f" | sed -n '3,$s/^/       /p'
            fi
        done
    else
        bad "the stacks around the PIN lines are no longer Debian's/Ubuntu's:"
        sed 's/^/       /' "$t/why"
    fi
    rm -rf -- "$t"
    for f in "$PWD_STACK" "$FP_STACK"; do
        [[ -e $pamdir/$f.dpkg-dist || -e $pamdir/$f.dpkg-new ]] &&
            info "$PAM_DIR/$f.dpkg-dist exists: a gdm3 update ships a new stack. Uninstall, merge it, install again."
    done
    if check_common_auth "$pamdir/common-auth" 2>/dev/null; then
        ok "common-auth holds nothing a PIN must not skip, and pam_unix (your password)"
    else
        bad "common-auth changed in a way the PIN would bypass:"
        check_common_auth "$pamdir/common-auth" 2>&1 | sed 's/^/       /'
    fi
    local m
    for m in pam_pwdfile.so pam_faillock.so pam_exec.so; do
        if pam_module_path "$m" >/dev/null; then ok "$m installed"; else bad "$m missing: the PIN is ignored"; fi
    done
    remote_login_enabled && info "GNOME Remote Login is enabled: the PIN also works over RDP"

    verify_files
    return "$ko"
}

# verify_files: the PIN file, counter configuration, hook and counter folder (helpers of verify_main).
verify_files() {
    local pin mode owner
    pin=$(sys "$PIN_FILE")
    if [[ -e $pin ]]; then
        mode=$(stat -c %a "$pin") owner=$(stat -c %U:%G "$pin")
        if [[ $mode == 600 ]] && { under_test_prefix || [[ $owner == root:root ]]; }; then
            ok "$PIN_FILE is mode 600, owned by root"
        else
            bad "$PIN_FILE is mode $mode, owner $owner: it must be 600 root:root (sudo chmod 600 $PIN_FILE; sudo chown root:root $PIN_FILE)"
        fi
        if [[ -r $pin ]]; then
            if [[ ! -s $pin ]]; then
                bad "$PIN_FILE is empty: nobody has a PIN (sudo gdm-pin-unlock set-pin)"
            elif pin_file_problems "$pin" >/dev/null; then
                ok "$PIN_FILE: every line is user:yescrypt-hash ($(cut -d: -f1 "$pin" | paste -sd, -))"
                verify_counters "$pin"
            else
                bad "$PIN_FILE has malformed lines ($(pin_file_problems "$pin" | paste -sd, -)): set the PIN again"
            fi
        else
            info "$PIN_FILE content not checked (run as root to check it)"
        fi
    else
        bad "$PIN_FILE missing: nobody has a PIN (sudo gdm-pin-unlock set-pin)"
    fi
    if cmp -s "$GPU_ROOT/share/faillock.conf" "$(sys "$CONF_FILE")"; then
        ok "$CONF_FILE as shipped"
    else
        bad "$CONF_FILE missing or changed (the PIN lockout depends on it)"
    fi
    if cmp -s "$GPU_ROOT/share/reset-counter" "$(sys "$RESET_HOOK")" && [[ -x $(sys "$RESET_HOOK") ]]; then
        ok "$RESET_HOOK as shipped"
    else
        bad "$RESET_HOOK missing, changed or not executable (the counter would never clear)"
    fi
    local g
    for g in "$APT_HOOK" "$GUARD_SERVICE" "$GUARD_PATH"; do
        if [[ -f $(sys "$g") ]]; then ok "$g present"; else bad "$g missing: nothing would withdraw the PIN if common-auth changes"; fi
    done
    if [[ -d $(sys "$TALLY_DIR") && $(stat -c %a "$(sys "$TALLY_DIR")") == 700 ]]; then
        ok "$TALLY_DIR exists, mode 700"
    else
        bad "$TALLY_DIR missing or not mode 700"
    fi
}

# verify_counters PINFILE: (root) each PIN user's failure count, and whether the PIN is locked out.
verify_counters() {
    local u n table
    [[ -r $(sys "$TALLY_DIR") && -x $FAILLOCK_BIN ]] || return 0
    while IFS=: read -r u _; do
        table=$("$FAILLOCK_BIN" --dir "$(sys "$TALLY_DIR")" --user "$u") || { bad "cannot read the PIN counter of $u"; continue; }
        # grep -c prints 0 and exits 1 when there is no record: that is a count, not an error.
        n=$(grep -cE '^[0-9]{4}-' <<<"$table") || true
        if ((n >= PIN_DENY)); then
            info "$u: PIN locked out after $n wrong attempts; it works again after an unlock with the password or fingerprint"
        else
            ok "$u: $n PIN failure(s) recorded (locked at $PIN_DENY)"
        fi
    done <"$1"
}
