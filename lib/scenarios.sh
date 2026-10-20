# shellcheck shell=bash
# The scenario harness: replays the PIN scenarios on copies of a system's GDM stacks, as an ordinary user, without
# root and without touching /etc. The PIN lines come from pam-lines.sh (the code the install runs), pointed at a
# private PIN file, counter and reset hook; pam_auth.py runs each attempt with pam_start_confdir() on the copies.
#
# What is replaced in the copies, and only that:
#   - common-auth: pam_unix becomes a pam_pwdfile holding a test password (same control field, so the jumps of the
#     real file are exercised), pam_fprintd becomes pam_deny (no finger on the reader);
#   - gdm-fingerprint: pam_fprintd becomes a pam_pwdfile holding a test "finger" (same control field);
#   - pam_gnome_keyring lines are dropped (they would hand the test secrets to a running keyring daemon);
#   - files @included for other phases become pam_permit stubs (authentication never reads them);
#   - every @include is inlined (see flatten), which is how Linux-PAM reads it anyway.
# The PIN, password and finger are made-up test values, never the user's.
# Sourced; run_scenarios is the entry point.

# flatten FILE DIR: every "@include NAME" line of FILE replaced by the content of DIR/NAME (one level: the stock
# common-* files include nothing; check_common_auth refuses a common-auth that does).
flatten() {
    awk -v dir="$2" '
        $1 == "@include" {f = dir "/" $2; while ((getline line < f) > 0) print line; close(f); next}
        {print}' "$1" >"$1.flat" && mv "$1.flat" "$1"
    ! grep -q '^@include' "$1" || { echo "$1: nested @include left after inlining" >&2; return 1; }
}

# run_scenarios STACKDIR: TAP lines on stdout; returns 1 if a scenario fails or the harness cannot run.
run_scenarios() {
    local src=$1 cache work
    [[ $EUID != 0 ]] || { echo "The harness runs as an ordinary user: the GDM stacks refuse root (pam_succeed_if)." >&2; return 1; }
    local mod
    for mod in pam_pwdfile.so pam_faillock.so pam_exec.so pam_permit.so pam_deny.so pam_succeed_if.so pam_nologin.so; do
        pam_module_path "$mod" >/dev/null || { echo "PAM module $mod is missing" >&2; return 1; }
    done
    [[ -x $FAILLOCK_BIN ]] || { echo "$FAILLOCK_BIN is missing (libpam-modules-bin)" >&2; return 1; }
    command -v mkpasswd >/dev/null || { echo "mkpasswd is missing (whois)" >&2; return 1; }
    command -v python3 >/dev/null || { echo "python3 is missing" >&2; return 1; }
    getent passwd nobody >/dev/null || { echo "the harness needs the standard user \"nobody\"" >&2; return 1; }
    [[ ! -e /etc/nologin && ! -e /run/nologin ]] || { echo "/etc/nologin or /run/nologin exists: every login is refused right now" >&2; return 1; }
    # On disk, not in /tmp: /tmp may be noexec (the reset hook must run) or RAM-backed.
    cache=${XDG_CACHE_HOME:-$HOME/.cache}/$GPU_NAME
    mkdir -p "$cache"
    work=$(mktemp -d "$cache/harness.XXXXXX")
    # The paths end up as PAM module arguments, which are split on whitespace.
    if [[ ! $work =~ ^[A-Za-z0-9/._-]+$ ]]; then
        rm -rf -- "$work"
        echo "the harness folder $work has characters PAM arguments cannot hold; set XDG_CACHE_HOME to a plain path" >&2
        return 1
    fi
    local rc=0
    _scenarios_in "$src" "$work" || rc=1
    rm -rf -- "$work"
    return "$rc"
}

# The scenario helpers inside are called through check, which shellcheck cannot follow.
# shellcheck disable=SC2329
_scenarios_in() {
    local src=$1 T=$2 U PIN=482915 PASSWORD=correct-horse-battery FINGER=finger-match WRONG=000000 OTHER=nobody
    local P F
    U=$(id -un)
    mkdir "$T/pam.d" "$T/tally" || return 1
    hash_line() { printf '%s:%s\n' "$1" "$(printf %s "$2" | mkpasswd -m yescrypt -s)"; }
    { hash_line "$U" "$PIN" >"$T/pin.passwd" &&
        { hash_line "$U" "$PASSWORD" && hash_line "$OTHER" "$PASSWORD"; } >"$T/password.passwd" &&
        hash_line "$U" "$FINGER" >"$T/finger.passwd"; } || { echo "mkpasswd failed" >&2; return 1; }

    # The shipped counter configuration and reset hook, with the counter folder moved.
    grep -qx "dir = $TALLY_DIR" "$GPU_ROOT/share/faillock.conf" || { echo "share/faillock.conf: dir line changed" >&2; return 1; }
    grep -qF -- "--dir $TALLY_DIR " "$GPU_ROOT/share/reset-counter" || { echo "share/reset-counter: --dir changed" >&2; return 1; }
    sed "s|^dir = $TALLY_DIR\$|dir = $T/tally|" "$GPU_ROOT/share/faillock.conf" >"$T/faillock.conf"
    sed "s|--dir $TALLY_DIR |--dir $T/tally |" "$GPU_ROOT/share/reset-counter" >"$T/reset-counter"
    chmod 755 "$T/reset-counter"

    # The stacks, PIN lines rebuilt by pam-lines.sh on the test paths.
    P=$T/pam.d/$PWD_STACK F=$T/pam.d/$FP_STACK
    cp "$src/$PWD_STACK" "$src/$FP_STACK" "$T/pam.d/" || return 1
    pin_pam_remove "$P" "$F"
    pin_pam_check "$P" "$F" || return 1
    pin_pam_insert "$P" "$F" "$T/faillock.conf" "$T/pin.passwd" "$T/reset-counter" || return 1
    sed -i "s|\tpam_fprintd.so\$|\tpam_pwdfile.so pwdfile=$T/finger.passwd nodelay|" "$F"
    grep -qF "pam_pwdfile.so pwdfile=$T/finger.passwd" "$F" || { echo "$FP_STACK: pam_fprintd line not found" >&2; return 1; }
    sed -i '/pam_gnome_keyring\.so/d' "$P" "$F"
    sed -e "s|pam_unix\.so.*\$|pam_pwdfile.so pwdfile=$T/password.passwd nodelay|" -e 's|pam_fprintd\.so.*$|pam_deny.so|' \
        "$src/common-auth" >"$T/pam.d/common-auth"
    grep -qF "pwdfile=$T/password.passwd" "$T/pam.d/common-auth" || { echo "common-auth: no pam_unix line" >&2; return 1; }
    local inc
    sed -n 's/^@include[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$P" "$F" | sort -u | while read -r inc; do
        [[ -e $T/pam.d/$inc ]] || printf '%s\n' 'account required pam_permit.so' 'session required pam_permit.so' \
            'password required pam_permit.so' >"$T/pam.d/$inc"
    done
    # @include is textual in Linux-PAM (the lines are read in place, jumps count across them), so inlining the
    # included files gives the same stack. It has to be done here: libpam up to 1.5.2 (Debian 12, Ubuntu 22.04)
    # resolves @include against /etc/pam.d even under pam_start_confdir(), which would test the system's real
    # common-auth instead of the copy.
    flatten "$P" "$T/pam.d" && flatten "$F" "$T/pam.d" || return 1

    local n=0 fails=0
    check() {  # check NAME CMD...
        n=$((n + 1))
        local name=$1
        shift
        if "$@"; then echo "ok $n - $name"; else echo "not ok $n - $name"; fails=$((fails + 1)); fi
    }
    # attempt SERVICE USER SECRET -> pam_auth.py's status (0 success, 1 refused, 2 asked twice, 3 error).
    attempt() { python3 -I "$GPU_ROOT/lib/pam_auth.py" "$T/pam.d" "$1" "$2" "$3" >/dev/null; }
    # Failures recorded in the PIN counter of USER: one line per record in faillock's table.
    # grep -c prints 0 and exits 1 when there is no record: that is a count, not an error.
    tally() { local t; t=$("$FAILLOCK_BIN" --dir "$T/tally" --user "$1") || return 1; grep -cE '^[0-9]{4}-' <<<"$t" || true; }
    # unlocks SERVICE USER SECRET COUNT: accepted, and the counter of USER holds COUNT failures afterwards.
    unlocks() { attempt "$1" "$2" "$3" && [[ $(tally "$2") == "$4" ]]; }
    refused() { local rc=0; attempt "$1" "$2" "$3" || rc=$?; [[ $rc == 1 && $(tally "$2") == "$4" ]]; }
    wrong_pins() { local i; for ((i = 0; i < $1; i++)); do attempt "$PWD_STACK" "$U" "$WRONG" || true; done; }

    check "right PIN unlocks" unlocks "$PWD_STACK" "$U" "$PIN" 0
    check "password unlocks with one prompt, counter cleared" unlocks "$PWD_STACK" "$U" "$PASSWORD" 0
    check "wrong code refused, one PIN failure counted" refused "$PWD_STACK" "$U" "$WRONG" 1
    check "fingerprint match clears the PIN counter" unlocks "$FP_STACK" "$U" "$FINGER" 0
    wrong_pins $((PIN_DENY - 1))
    check "right PIN still unlocks after $((PIN_DENY - 1)) wrong codes" unlocks "$PWD_STACK" "$U" "$PIN" 0
    wrong_pins "$PIN_DENY"
    check "$PIN_DENY wrong codes lock the PIN out: right PIN refused" refused "$PWD_STACK" "$U" "$PIN" "$PIN_DENY"
    check "password still unlocks after the lockout, counter cleared" unlocks "$PWD_STACK" "$U" "$PASSWORD" 0
    check "PIN works again after the unlock" unlocks "$PWD_STACK" "$U" "$PIN" 0
    # The reset hook is a side effect: when it fails, a right PIN must still unlock.
    mv "$T/reset-counter" "$T/reset-counter.ok"
    printf '#!/bin/sh\nexit 1\n' >"$T/reset-counter"
    chmod 755 "$T/reset-counter"
    check "right PIN unlocks even when the reset hook fails" attempt "$PWD_STACK" "$U" "$PIN"
    mv "$T/reset-counter.ok" "$T/reset-counter"
    check "a user without a PIN cannot use someone else's PIN" refused "$PWD_STACK" "$OTHER" "$PIN" 1
    check "a user without a PIN still unlocks with the password" unlocks "$PWD_STACK" "$OTHER" "$PASSWORD" 0
    echo "1..$n"
    ((fails == 0))
}
