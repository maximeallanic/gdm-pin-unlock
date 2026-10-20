# shellcheck shell=bash
# The PIN lines of the two GDM stacks, in one place for everything that needs them: the install writes them into
# /etc/pam.d, verify rebuilds them to compare the installed stacks line for line, the scenario harness writes them
# into copies, and uninstall takes them out. Sourced, never run.

# Every line the tool adds ends with this marker, so removing them never touches a line of the distribution's stacks.
PIN_PAM_MARK='# gdm-pin-unlock'

# The auth phase of the stock Debian and Ubuntu GDM stacks (gdm3 package, identical on Debian 12, 13, testing and on
# Ubuntu 22.04, 24.04), whitespace collapsed. The install refuses any other shape: a line added before or after
# common-auth (a second factor, a lockout) would be skipped by a right PIN, so it must not be there.
STOCK_PWD_AUTH='auth requisite pam_nologin.so
auth required pam_succeed_if.so user != root quiet_success
@include common-auth
auth optional pam_gnome_keyring.so'
STOCK_FP_AUTH='auth requisite pam_nologin.so
auth required pam_succeed_if.so user != root quiet_success
auth required pam_fprintd.so
auth optional pam_gnome_keyring.so'

# The exact anchor lines (tabs as Debian writes them). sed matches these bytes, so uninstall gives back the same bytes.
ANCHOR_INCLUDE='@include common-auth'
FP_REQUIRED=$'auth\trequired\tpam_fprintd.so'
FP_DIE=$'auth\t[success=ok default=die]\tpam_fprintd.so'

# auth_lines FILE: the auth-phase lines of a stack (auth, -auth, @include common-auth), whitespace collapsed.
auth_lines() {
    awk '/^[[:space:]]*(#|$)/ {next}
         $1 == "auth" || $1 == "-auth" || ($1 == "@include" && $2 == "common-auth") {$1 = $1; print}' "$1"
}

# has_pin_lines FILE: the file carries lines of this tool.
has_pin_lines() { grep -qF -- "$PIN_PAM_MARK" "$1"; }

# foreign_pin_modules FILE: lines with PIN-like modules that this tool did not write (another PIN setup).
foreign_pin_modules() { grep -E 'pam_(pwdfile|faillock|exec|userdb)\.so' "$1" | grep -vF -- "$PIN_PAM_MARK"; }

# pin_pam_check PWD FP: both stacks are the stock shape, with no PIN lines. Prints why not, returns 1.
pin_pam_check() {
    local pwd=$1 fp=$2 bad=0 other
    for other in "$pwd" "$fp"; do
        if has_pin_lines "$other"; then echo "$other already has gdm-pin-unlock lines" >&2; bad=1; fi
        if foreign_pin_modules "$other" >/dev/null; then
            echo "$other already uses pam_pwdfile, pam_faillock, pam_exec or pam_userdb (another PIN setup?):" >&2
            foreign_pin_modules "$other" | sed 's/^/    /' >&2
            bad=1
        fi
    done
    if [[ $(auth_lines "$pwd") != "$STOCK_PWD_AUTH" ]]; then
        echo "The auth lines of $pwd are not Debian's/Ubuntu's:" >&2
        diff <(printf '%s\n' "$STOCK_PWD_AUTH") <(auth_lines "$pwd") | sed -n 's/^\([<>]\)/    \1/p' >&2
        bad=1
    fi
    if [[ $(auth_lines "$fp") != "$STOCK_FP_AUTH" ]]; then
        echo "The auth lines of $fp are not Debian's/Ubuntu's:" >&2
        diff <(printf '%s\n' "$STOCK_FP_AUTH") <(auth_lines "$fp") | sed -n 's/^\([<>]\)/    \1/p' >&2
        bad=1
    fi
    grep -qxF -- "$ANCHOR_INCLUDE" "$pwd" || { echo "$pwd has no exact line '$ANCHOR_INCLUDE'" >&2; bad=1; }
    grep -qxF -- "$FP_REQUIRED" "$fp" || { echo "$fp has no exact line 'auth<TAB>required<TAB>pam_fprintd.so'" >&2; bad=1; }
    ((bad == 0))
}

# pin_pam_insert PWD FP CONF PINFILE RESET: adds the PIN lines to stock stacks (checked by pin_pam_check first).
pin_pam_insert() {
    local pwd=$1 fp=$2 conf=$3 pinfile=$4 reset=$5 m=$PIN_PAM_MARK
    # Counter at the limit -> jump over the 4 PIN lines; wrong PIN -> jump to authfail (one failure counted), then
    # the usual stack (password); right PIN -> reset the counter, then pam_permit ends the auth phase with success.
    # The reset is optional and pam_permit returns success on its own: a failing hook never refuses a right PIN.
    sed -i "/^@include common-auth\$/i\\
auth\t[success=ignore default=4]\tpam_faillock.so preauth conf=$conf\t$m\\
auth\t[success=ignore default=2]\tpam_pwdfile.so pwdfile=$pinfile nodelay\t$m\\
auth\toptional\tpam_exec.so quiet $reset\t$m\\
auth\tsufficient\tpam_permit.so\t$m\\
auth\t[default=ignore]\tpam_faillock.so authfail conf=$conf\t$m" "$pwd"
    # Password accepted by common-auth -> clear the PIN counter too (common-auth ends the phase on a wrong password).
    sed -i "/^@include common-auth\$/a\\
auth\toptional\tpam_exec.so quiet $reset\t$m" "$pwd"
    # Fingerprint: stop at the first failure (the same result as required, nothing after it can succeed) so that the
    # reset line below only runs after a match.
    sed -i "s/^$FP_REQUIRED\$/$FP_DIE/" "$fp"
    sed -i "/^${FP_DIE//[/\\[}\$/a\\
auth\toptional\tpam_exec.so quiet $reset\t$m" "$fp"
    # The edits are anchored on exact lines: check that each one happened, so a silent no-op is an error.
    if [[ $(grep -cF -- "$m" "$pwd") != 6 || $(grep -cF -- "$m" "$fp") != 1 ]] || ! grep -qxF -- "$FP_DIE" "$fp"; then
        echo "PIN lines not inserted as expected in $pwd / $fp" >&2
        return 1
    fi
}

# pin_pam_remove PWD FP: back to the stock stacks (marked lines out, pam_fprintd required again).
pin_pam_remove() {
    sed -i "\\|${PIN_PAM_MARK}\$|d" "$1" "$2"
    sed -i "s/^${FP_DIE//[/\\[}\$/$FP_REQUIRED/" "$2"
}

# pin_pam_render SRCDIR DESTDIR CONF PINFILE RESET: DESTDIR/{gdm-password,gdm-fingerprint} = the stacks of SRCDIR
# with their PIN lines rebuilt (removed, checked, inserted). Used by install (preview), verify (comparison).
pin_pam_render() {
    local src=$1 dest=$2
    cp "$src/$PWD_STACK" "$src/$FP_STACK" "$dest/"
    pin_pam_remove "$dest/$PWD_STACK" "$dest/$FP_STACK"
    pin_pam_check "$dest/$PWD_STACK" "$dest/$FP_STACK" || return 1
    pin_pam_insert "$dest/$PWD_STACK" "$dest/$FP_STACK" "$3" "$4" "$5"
}
