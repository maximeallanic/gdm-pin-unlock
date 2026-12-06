# shellcheck shell=bash
# Root side: _apply (the second half of install, run through sudo), set-pin and remove-pin. Sourced, never run.

need_root() { under_test_prefix || [[ $EUID == 0 ]] || die "this step runs as root"; }

# apply_main --user NAME --sha PWD FP COMMON-AUTH, the PIN hash on stdin. Applies exactly what install showed and
# tested: it refuses if any of the three stacks changed since (the checksums), then backs up /etc/pam.d, installs the
# files, writes the PIN and the stacks, verifies, and puts the stacks back if the verification fails.
apply_main() {
    local user='' sha_pwd='' sha_fp='' sha_ca=''
    while (($#)); do
        case $1 in
        --user) user=$2; shift 2 ;;
        --sha) sha_pwd=$2 sha_fp=$3 sha_ca=$4; shift 4 ;;
        *) die "_apply: unknown argument $1" ;;
        esac
    done
    need_root
    take_lock
    [[ -n $user && -n $sha_ca ]] || die "_apply is called by install.sh, not by hand"
    detect_distro >/dev/null || exit 1
    check_target_user "$user"
    local pamdir hash
    pamdir=$(sys "$PAM_DIR")
    installed && die "already installed"
    [[ $(sha_of "$pamdir/$PWD_STACK") == "$sha_pwd" && $(sha_of "$pamdir/$FP_STACK") == "$sha_fp" &&
        $(sha_of "$pamdir/common-auth") == "$sha_ca" ]] ||
        die "the PAM stacks changed since they were shown and tested: run the installer again. Nothing was changed."
    preflight "$pamdir" || die "the PAM stacks cannot take a PIN. Nothing was changed."
    IFS= read -r hash || die "no PIN hash on stdin"
    valid_hash "$hash" || die "refusing a PIN hash that is not yescrypt. Nothing was changed."

    local backup
    backup=$(sys "$BACKUP_ROOT")/pam.d-$(date +%Y%m%d-%H%M%S)
    install -d -m 700 "$(sys "$BACKUP_ROOT")"
    [[ ! -e $backup ]] || die "$backup already exists; wait a second and run again"
    cp -a "$pamdir" "$backup"
    note "backup of $PAM_DIR: ${backup#"$SYSROOT"}"

    install_program_files
    install -d -m 755 "$(sys "$STATE_DIR")"
    install -d -m 700 "$(sys "$TALLY_DIR")" "$(sys "$STOCK_DIR")"
    install -m 644 "$pamdir/$PWD_STACK" "$pamdir/$FP_STACK" "$(sys "$STOCK_DIR")/"
    # The PIN file before the PAM lines, so that the stack never points at a missing file (it would only fall back
    # to the password, but there is no reason to go through that state).
    store_pin_hash "$user" "$hash"
    note "PIN stored for $user (yescrypt, ${PIN_FILE}, root only)"

    local work f
    work=$(mktemp -d "$(sys "$STATE_DIR")/.render.XXXXXX")
    pin_pam_render "$pamdir" "$work" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK" || { rm -rf -- "$work"; die "could not build the stacks"; }
    # A failure on the second stack must not leave the first one changed: both go back from the backup.
    if ! write_stacks "$work"; then
        write_stacks "$backup" || warn "could not restore the stacks: copy them back from ${backup#"$SYSROOT"}"
        rm -rf -- "$work"
        die "writing the stacks failed, so both were put back from the backup. Remove the other files with: sudo $CLI_LINK uninstall"
    fi
    rm -rf -- "$work"

    if ! verify_main --quiet; then
        write_stacks "$backup" || warn "could not restore the stacks: copy them back from ${backup#"$SYSROOT"}"
        die "the installed stacks did not verify, so $PAM_DIR/$PWD_STACK and $FP_STACK were put back from the backup. Remove the other files with: sudo $CLI_LINK uninstall"
    fi

    local b=${backup#"$SYSROOT"}
    say ""
    say "${C_GREEN}Done.${C_OFF} The GDM login screen and the GNOME lock screen accept $user's PIN in the password field."
    say "Your password and fingerprint work as before. After $PIN_DENY wrong PINs in a row, only they do, until one succeeds."
    say ""
    say "  Check:        gdm-pin-unlock verify"
    say "  Change PIN:   sudo gdm-pin-unlock set-pin"
    say "  Uninstall:    sudo gdm-pin-unlock uninstall"
    say "  Rollback now: sudo cp -a $b/$PWD_STACK $b/$FP_STACK $PAM_DIR/"
    say ""
    say "Logging in with the PIN does not unlock the GNOME keyring (it is encrypted with your password): log in with"
    say "your password after a reboot, use the PIN on the lock screen. See https://github.com/maximeallanic/gdm-pin-unlock/blob/main/docs/security.md"
}

# install_program_files: (root) this release under /usr/local/lib/gdm-pin-unlock, the command in /usr/local/sbin,
# the counter configuration and the reset hook. Every path is fixed; nothing is expanded from a pattern.
install_program_files() {
    local lib
    lib=$(sys "$LIB_DIR")
    if [[ $(readlink -f "$GPU_ROOT") != "$(readlink -f "$lib" 2>/dev/null)" ]]; then
        rm -rf -- "$lib"
        install -d -m 755 "$lib" "$lib/bin" "$lib/lib" "$lib/share"
        install -m 755 "$GPU_ROOT/bin/$GPU_NAME" "$lib/bin/"
        install -m 644 "$GPU_ROOT"/lib/*.sh "$GPU_ROOT/lib/pam_auth.py" "$lib/lib/"
        install -m 644 "$GPU_ROOT/share/faillock.conf" "$lib/share/"
        install -m 755 "$GPU_ROOT/share/reset-counter" "$lib/share/"
    fi
    install -d -m 755 "$(sys "$(dirname "$CLI_LINK")")" "$(sys "$(dirname "$RESET_HOOK")")" "$(sys "$PIN_DIR")"
    ln -sfn "$LIB_DIR/bin/$GPU_NAME" "$(sys "$CLI_LINK")"
    install -m 644 "$GPU_ROOT/share/faillock.conf" "$(sys "$CONF_FILE")"
    install -m 755 "$GPU_ROOT/share/reset-counter" "$(sys "$RESET_HOOK")"
    install_guard
}

# set_pin_main [--user NAME] [--min-length N]: (root) a new PIN for an installed system.
set_pin_main() {
    local user=''
    while (($#)); do
        case $1 in
        --user) user=${2:?--user needs a name}; shift 2 ;;
        --min-length) PIN_MIN_LENGTH=${2:?}; shift 2 ;;
        *) die "set-pin: unknown argument $1" ;;
        esac
    done
    valid_min_length || die "--min-length must be a number, 4 or more"
    need_root
    installed || die "gdm-pin-unlock is not installed: run install.sh first"
    user=${user:-$(default_target_user)}
    check_target_user "$user"
    local hash
    say "PIN for $user"
    hash=$(ask_pin | hash_pin) || die "could not hash the PIN"
    store_pin_hash "$user" "$hash"
    say "PIN set for $user; its failure counter is cleared."
}

# remove_pin_main [--user NAME]: (root) USER logs in with the password and fingerprint only; the stacks stay.
remove_pin_main() {
    local user=''
    [[ ${1:-} == --user ]] && user=${2:?--user needs a name}
    need_root
    user=${user:-$(default_target_user)}
    drop_pin "$user" || die "$user has no PIN"
    clear_counter "$user"
    say "PIN removed for $user (password and fingerprint unchanged)."
}
