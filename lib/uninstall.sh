# shellcheck shell=bash
# uninstall: the PIN lines out of the two GDM stacks (which gives back the distribution's stacks byte for byte), then
# every file the install created, by exact path. The /etc/pam.d backups are kept. Sourced, never run.

uninstall_main() {
    local dry=0
    case ${1:-} in
    --dry-run) dry=1 ;;
    '') ;;
    -h | --help) say "Usage: uninstall.sh [--dry-run]   (removes the PIN; password and fingerprint unchanged)"; return 0 ;;
    *) die "unknown option $1" ;;
    esac
    ((dry)) || require_root "$GPU_ROOT/bin/$GPU_NAME" uninstall "$@"
    ((dry)) || take_lock

    local pamdir work f
    pamdir=$(sys "$PAM_DIR")
    work=$(mktemp -d)
    # Global: the EXIT trap runs after this function has returned.
    UNINSTALL_WORK=$work
    trap 'rm -rf -- "$UNINSTALL_WORK"' EXIT
    if installed; then
        step "PIN lines out of $PAM_DIR/$PWD_STACK and $FP_STACK"
        cp "$pamdir/$PWD_STACK" "$pamdir/$FP_STACK" "$work/"
        pin_pam_remove "$work/$PWD_STACK" "$work/$FP_STACK"
        show_diff "$pamdir" "$work" || die "could not compare the stacks"
        ((dry)) || write_stacks "$work" || die "could not write the stacks back"
        local stock
        stock=$(sys "$STOCK_DIR")
        if cmp -s "$work/$PWD_STACK" "$stock/$PWD_STACK" && cmp -s "$work/$FP_STACK" "$stock/$FP_STACK"; then
            note "the stacks are now byte for byte what they were before the install"
        elif [[ -r $stock/$PWD_STACK ]]; then
            note "the stacks differ from the copy taken at install time (a gdm3 update since?):"
            for f in "$PWD_STACK" "$FP_STACK"; do
                diff -u --label "at install" --label "now" "$stock/$f" "$work/$f" | sed 's/^/        /'
                ((PIPESTATUS[0] <= 1)) || die "could not compare $f"
            done
        fi
    else
        note "no PIN lines in $PAM_DIR: the stacks are left as they are"
    fi

    step "Files"
    local p any=0
    if [[ -e $(sys "$APT_HOOK") || -e $(sys "$GUARD_PATH") ]]; then
        any=1
        note "remove $APT_HOOK, ${GUARD_SERVICE##*/}, ${GUARD_PATH##*/}"
        ((dry)) || remove_guard
    fi
    for p in "$PIN_FILE" "$CONF_FILE" "$RESET_HOOK" "$CLI_LINK"; do
        [[ -e $(sys "$p") || -L $(sys "$p") ]] || continue
        any=1
        note "remove $p"
        ((dry)) || rm -f -- "$(sys "$p")"
    done
    for p in "$TALLY_DIR" "$STOCK_DIR" "$LIB_DIR"; do
        [[ -d $(sys "$p") ]] || continue
        any=1
        note "remove $p/"
        ((dry)) || rm -rf -- "$(sys "$p")"
    done
    for p in "$PIN_DIR" "$STATE_DIR"; do
        [[ -d $(sys "$p") ]] || continue
        any=1
        note "remove $p/ (if empty)"
        ((dry)) || rmdir -- "$(sys "$p")" 2>/dev/null || warn "$p is not empty: left in place"
    done
    ((any)) || note "none left"
    if ((dry)); then
        say "Dry run: nothing was changed."
        return 0
    fi
    if installed; then die "PIN lines are still in $PAM_DIR: check it with gdm-pin-unlock verify"; fi
    say "${C_GREEN}PIN removed.${C_OFF} Password and fingerprint work as before."
    [[ -d $(sys "$BACKUP_ROOT") ]] && say "The /etc/pam.d backups taken at install are kept in $BACKUP_ROOT/."
    return 0
}
