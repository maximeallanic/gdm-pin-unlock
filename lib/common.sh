# shellcheck shell=bash
# Shared helpers: version, system paths, output, prompts, privilege boundary. Sourced by bin/gdm-pin-unlock and the
# tests; never executed on its own.

GPU_VERSION=0.1.0
GPU_NAME=gdm-pin-unlock

# Machine-parsed tool output (faillock, apt-cache, stat) must not depend on the desktop language.
export LC_ALL=C
# A failure inside $(...) fails the assignment that uses it, instead of passing an empty value along.
shopt -s inherit_errexit
# faillock, mkpasswd's companions and apt-get live in sbin, which a normal user's PATH lacks on some releases.
for _d in /usr/local/sbin /usr/sbin /sbin; do
    [[ :$PATH: == *":$_d:"* ]] || PATH=$PATH:$_d
done
unset _d

# Testing only: every system path below is read and written under this prefix instead of /, and no sudo is used.
# The PAM lines still name the real paths, because they are what the real stacks must contain.
: "${GDM_PIN_UNLOCK_SYSROOT:=}"
SYSROOT=$GDM_PIN_UNLOCK_SYSROOT

# Real system paths. Every file the tool owns has "gdm-pin-unlock" in its path, so removal never guesses.
PAM_DIR=/etc/pam.d
PIN_DIR=/etc/security/gdm-pin-unlock
PIN_FILE=$PIN_DIR/pin.passwd
CONF_FILE=$PIN_DIR/faillock.conf
STATE_DIR=/var/lib/gdm-pin-unlock
TALLY_DIR=$STATE_DIR/tally
STOCK_DIR=$STATE_DIR/stock
RESET_HOOK=/usr/local/libexec/gdm-pin-unlock-reset
LIB_DIR=/usr/local/lib/gdm-pin-unlock
CLI_LINK=/usr/local/sbin/gdm-pin-unlock
BACKUP_ROOT=/var/backups/gdm-pin-unlock
# The guard: after any dpkg run, and whenever /etc/pam.d changes, it checks that the PIN is still safe.
APT_HOOK=/etc/apt/apt.conf.d/99gdm-pin-unlock
GUARD_SERVICE=/etc/systemd/system/gdm-pin-unlock-guard.service
GUARD_PATH=/etc/systemd/system/gdm-pin-unlock-guard.path
LOCK_FILE=/run/gdm-pin-unlock.lock
FAILLOCK_BIN=/usr/sbin/faillock
# The two GDM services the tool edits. gdm-password serves both the login screen and the GNOME lock screen.
PWD_STACK=gdm-password
FP_STACK=gdm-fingerprint
# Consecutive wrong PINs before the PIN is ignored (must match share/faillock.conf).
PIN_DENY=5

# sys PATH: where a system path really is (under the test prefix when there is one).
sys() { printf '%s%s' "$SYSROOT" "$1"; }

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    C_BOLD=$'\e[1m' C_DIM=$'\e[2m' C_RED=$'\e[31m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_BLUE=$'\e[34m' C_OFF=$'\e[0m'
else
    C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE='' C_OFF=''
fi

say()  { printf '%s\n' "$*"; }
step() { printf '%s==>%s %s%s%s\n' "$C_BLUE" "$C_OFF" "$C_BOLD" "$*" "$C_OFF"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

# The terminal to talk to. Under `curl ... | bash` stdin is the script itself, so prompts read the terminal.
# GDM_PIN_UNLOCK_TTY replaces it in the tests (a file holding the answers).
TTY=${GDM_PIN_UNLOCK_TTY:-/dev/tty}
tty_available() { [[ -r $TTY ]] && { : <"$TTY"; } 2>/dev/null; }
# The prompt goes to the terminal when there is one, else to stderr (tests).
prompt_out() { if [[ -w /dev/tty ]] && { : >/dev/tty; } 2>/dev/null; then printf '%s' "$1" >/dev/tty; else printf '%s' "$1" >&2; fi; }

: "${ASSUME_YES:=0}"
# ask_yes_no QUESTION -> 0 for yes. Default no; --yes answers yes without asking.
ask_yes_no() {
    local answer
    [[ $ASSUME_YES == 1 ]] && return 0
    tty_available || die "no terminal to ask \"$1\": run it in a terminal, or pass --yes"
    prompt_out "$1 [y/N] "
    IFS= read -r answer <"$TTY" || answer=''
    answer=${answer,,}
    [[ $answer == y || $answer == yes ]]
}

# under_test_prefix: running against a test prefix, never against the real system.
under_test_prefix() { [[ -n $SYSROOT ]]; }

# require_root CMD...: the command needs root. Re-executes itself through sudo when run as a user.
require_root() {
    under_test_prefix && return 0
    [[ $EUID == 0 ]] && return 0
    command -v sudo >/dev/null || die "this needs root and sudo is not installed: run it as root"
    exec sudo -- "$@"
}

# The user the PIN belongs to: --user, else the one who ran sudo, else the caller.
default_target_user() {
    if [[ $EUID == 0 && -n ${SUDO_USER:-} ]]; then printf '%s' "$SUDO_USER"; else id -un; fi
}

# check_target_user NAME: an existing, non-system, non-root account (GDM never lets root log in anyway).
check_target_user() {
    local name=$1 entry uid uid_min
    [[ $name =~ ^[a-z_][a-z0-9_.-]*[$]?$ ]] || die "\"$name\" is not a valid user name"
    entry=$(getent passwd "$name") || die "no user named \"$name\" on this system"
    uid=$(cut -d: -f3 <<<"$entry")
    uid_min=1000
    [[ -r $(sys /etc/login.defs) ]] && uid_min=$(awk '$1 == "UID_MIN" && $2 ~ /^[0-9]+$/ {v = $2} END {print v + 0 ? v : 1000}' "$(sys /etc/login.defs)")
    ((uid != 0)) || die "root cannot have a PIN (GDM refuses root logins)"
    ((uid >= uid_min)) || die "\"$name\" is a system account (uid $uid < $uid_min)"
}

# pam_module_path NAME.so: the installed PAM module, wherever the distribution keeps them.
pam_module_path() {
    local d
    for d in /usr/lib/*/security /lib/*/security /usr/lib64/security /usr/lib/security; do
        [[ -e $d/$1 ]] && { printf '%s' "$d/$1"; return 0; }
    done
    return 1
}

# sha_of FILE: its SHA-256, the way the install records which stacks it tested.
sha_of() { sha256sum "$1" | cut -d' ' -f1; }

# take_lock: (root) one writer of the GDM stacks at a time, so the guard never judges a half-applied install. Held
# until the process exits.
take_lock() {
    mkdir -p "$(dirname "$(sys "$LOCK_FILE")")"
    exec 8>"$(sys "$LOCK_FILE")" || die "cannot open $LOCK_FILE"
    flock 8 || die "cannot lock $LOCK_FILE"
}

# write_file_atomic DEST MODE: stdin -> DEST through a temporary file in the same directory, then rename. PAM never
# reads a half-written file. Owner root when running as root.
write_file_atomic() {
    local dest=$1 mode=$2 tmp
    # Every step reports its own failure: callers run this inside conditions, where set -e does not apply.
    tmp=$(mktemp "$(dirname "$dest")/.${dest##*/}.XXXXXX") || return 1
    if ! { cat >"$tmp" && chmod "$mode" "$tmp" && { [[ $EUID != 0 ]] || chown root:root "$tmp"; } && mv -f "$tmp" "$dest"; }; then
        rm -f -- "$tmp"
        return 1
    fi
}
