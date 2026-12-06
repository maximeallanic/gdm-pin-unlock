# shellcheck shell=bash
# install (as the user): checks, packages, preview of the exact PAM diff, scenario harness on copies of this
# machine's stacks, PIN typed twice, then one sudo call to apply (root) what was shown and tested.
# Sourced, never run.

# preflight PAMDIR: every read-only check; prints the reasons and returns 1 when the system cannot take a PIN.
preflight() {
    local dir=$1 ok=0
    [[ -f $dir/$PWD_STACK && -f $dir/$FP_STACK ]] ||
        { echo "GDM is not installed ($dir/$PWD_STACK or $dir/$FP_STACK missing): nothing to do" >&2; return 1; }
    pin_pam_check "$dir/$PWD_STACK" "$dir/$FP_STACK" || ok=1
    check_common_auth "$dir/common-auth" || ok=1
    check_other_includes "$dir" "$dir/$PWD_STACK" "$dir/$FP_STACK" || ok=1
    return "$ok"
}

# installed: the stacks carry this tool's lines.
installed() { has_pin_lines "$(sys "$PAM_DIR/$PWD_STACK")" || has_pin_lines "$(sys "$PAM_DIR/$FP_STACK")"; }

install_usage() {
    cat <<EOF
Usage: install.sh [options]

Adds a PIN to the GDM login screen and the GNOME lock screen of this Debian/Ubuntu system. Run it as your normal
user: it asks for sudo once, after showing the exact change and testing it on copies of your PAM stacks.

  --dry-run             show the checks, the exact PAM diff and the scenario results; change nothing
  --user NAME           whose PIN it is (default: you)
  --min-length N        shortest PIN accepted (default $PIN_MIN_LENGTH, never less than 4)
  --allow-remote-login  install even though GNOME Remote Login is enabled (the PIN then works over RDP too)
  -y, --yes             do not ask for confirmation (the PIN is still typed on the terminal)
  -h, --help, --version
EOF
}

install_main() {
    local dry=0 user='' allow_remote=0 arg
    while (($#)); do
        arg=$1
        shift
        case $arg in
        --dry-run) dry=1 ;;
        --user) user=${1:?--user needs a name}; shift ;;
        --min-length) PIN_MIN_LENGTH=${1:?--min-length needs a number}; shift ;;
        --allow-remote-login) allow_remote=1 ;;
        -y | --yes) ASSUME_YES=1 ;;
        -h | --help) install_usage; return 0 ;;
        --version) say "$GPU_NAME $GPU_VERSION"; return 0 ;;
        *) install_usage >&2; die "unknown option $arg" ;;
        esac
    done
    valid_min_length || die "--min-length must be a number, 4 or more"
    if [[ $EUID == 0 ]] && ! under_test_prefix; then
        die "run the installer as your normal user (it asks for sudo itself): the scenario harness must run unprivileged"
    fi

    GPU_TREE_HASH=$(tree_hash "$GPU_ROOT")
    step "Checking this system"
    local distro
    distro=$(detect_distro) || exit 1
    note "distribution: $distro"
    user=${user:-$(default_target_user)}
    check_target_user "$user"
    note "PIN for: $user"
    local pamdir
    pamdir=$(sys "$PAM_DIR")
    if installed; then
        say "gdm-pin-unlock is already installed. Change the PIN: sudo gdm-pin-unlock set-pin"
        say "Check it: gdm-pin-unlock verify. Remove it: sudo gdm-pin-unlock uninstall"
        return 0
    fi
    preflight "$pamdir" || die "this system's PAM stacks cannot take a PIN safely (see above). Nothing was changed."
    note "GDM stacks are Debian's/Ubuntu's; common-auth holds nothing a PIN must not skip"
    if remote_login_enabled; then
        if ((allow_remote)); then
            warn "GNOME Remote Login is enabled: the PIN will also unlock remote (RDP) logins"
        else
            die "GNOME Remote Login (gnome-remote-desktop.service) is enabled: its GDM screen uses the same stack, so a PIN would log in over the network. Disable it, or pass --allow-remote-login if that is what you want."
        fi
    fi

    local -a pkgs
    mapfile -t pkgs < <(missing_packages)
    if ((${#pkgs[@]})); then
        step "Packages"
        note "needed: ${pkgs[*]}"
        if ((dry)); then
            note "would run: sudo apt-get install --no-install-recommends ${pkgs[*]}"
        else
            ask_yes_no "Install ${pkgs[*]} with apt-get?" || die "the packages are needed. Nothing was changed."
            install_packages "${pkgs[@]}"
        fi
    fi

    step "Proposed change to $PAM_DIR (exact diff)"
    local work
    mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/$GPU_NAME"
    work=$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/$GPU_NAME/install.XXXXXX")
    # Global: the EXIT trap runs after this function has returned.
    INSTALL_WORK=$work
    trap 'rm -rf -- "$INSTALL_WORK"' EXIT
    mkdir "$work/stock" "$work/new"
    cp "$pamdir/$PWD_STACK" "$pamdir/$FP_STACK" "$pamdir/common-auth" "$work/stock/"
    pin_pam_render "$work/stock" "$work/new" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK"
    show_diff "$work/stock" "$work/new" || die "could not compare the stacks"
    note "New files (all root-owned):"
    local -a files=("$PIN_FILE" "the PIN's yescrypt hash, mode 600"
        "$CONF_FILE" "the PIN failure counter's settings"
        "$RESET_HOOK" "clears the counter after a successful unlock"
        "$TALLY_DIR/" "the counter, mode 700"
        "$STOCK_DIR/" "copies of the two stacks as they are now"
        "$LIB_DIR/" "this tool"
        "$CLI_LINK" "the command")
    local i
    for ((i = 0; i < ${#files[@]}; i += 2)); do
        note "$(printf '  %-46s %s' "${files[i]}" "${files[i + 1]}")"
    done
    note "Backup of $PAM_DIR before the change: $BACKUP_ROOT/pam.d-<date>/"

    step "Scenario harness on copies of this machine's stacks (no root, writes only under ${work%/*})"
    if ((${#pkgs[@]})) && ((dry)); then
        note "skipped: it needs ${pkgs[*]}, which the real install would add first"
    else
        yescrypt_works || die "mkpasswd cannot make yescrypt hashes here (libxcrypt too old?). Nothing was changed."
        run_scenarios "$work/stock" | sed 's/^/    /' ||
            die "a scenario failed on this machine's stacks: nothing was changed. Please report it with the lines above."
    fi

    if ((dry)); then
        say "Dry run: nothing was changed."
        return 0
    fi
    ask_yes_no "Apply this change to $PAM_DIR and set $user's PIN?" || die "cancelled. Nothing was changed."

    step "PIN for $user"
    local hash
    hash=$(ask_pin | hash_pin) || die "could not hash the PIN"
    valid_hash "$hash" || die "mkpasswd did not return a yescrypt hash"

    step "Applying (root)"
    local -a args=(_apply --user "$user"
        --sha "$(sha_of "$work/stock/$PWD_STACK")" "$(sha_of "$work/stock/$FP_STACK")" "$(sha_of "$work/stock/common-auth")")
    if under_test_prefix; then
        printf '%s\n' "$hash" | "$GPU_ROOT/bin/$GPU_NAME" "${args[@]}"
        return
    fi
    # The code that runs as root must not be code a process of yours can still edit: copy this tool to a root-owned
    # directory first (by root-run cp/chmod), check the copy is byte for byte the tree the previews and the scenario
    # harness ran from, then run the copy.
    local stage
    stage=$(sudo -- mktemp -d /run/gdm-pin-unlock.XXXXXX) || die "could not create a staging directory (sudo)"
    sudo -- cp -r --no-preserve=all "$GPU_ROOT/bin" "$GPU_ROOT/lib" "$GPU_ROOT/share" "$stage/" ||
        { sudo -- rm -rf -- "$stage"; die "could not stage the tool"; }
    sudo -- chmod -R go-w,a+rX "$stage"
    if [[ $(tree_hash "$stage") != "$GPU_TREE_HASH" ]]; then
        sudo -- rm -rf -- "$stage"
        die "the tool's files changed while the installer ran (they differ from the ones that were tested). Nothing was changed."
    fi
    local rc=0
    printf '%s\n' "$hash" | sudo -- bash "$stage/bin/$GPU_NAME" "${args[@]}" || rc=$?
    sudo -- rm -rf -- "$stage"
    return "$rc"
}

# tree_hash DIR: one hash over the files of the tool (bin, lib, share) under DIR, names and contents.
tree_hash() {
    (cd "$1" && find bin lib share -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -d' ' -f1)
}

# show_diff OLDDIR NEWDIR: unified diff of the two stacks, labelled with their real paths. diff says 1 when the
# files differ, which is expected here; 2 is a real error.
show_diff() {
    local f rc
    for f in "$PWD_STACK" "$FP_STACK"; do
        diff -u --label "$PAM_DIR/$f" --label "$PAM_DIR/$f" "$1/$f" "$2/$f" | sed 's/^/    /'
        rc=${PIPESTATUS[0]}
        ((rc <= 1)) || return 1
    done
}

install_packages() {
    if under_test_prefix; then die "test mode cannot install packages: ${*}"; fi
    local p
    for p in "$@"; do
        apt-cache policy "$p" 2>/dev/null | grep -q 'Candidate: [^(]' || {
            [[ $p == libpam-pwdfile ]] && die "libpam-pwdfile is not available from apt. On Ubuntu it is in universe: sudo add-apt-repository universe"
            die "package $p is not available from apt"
        }
    done
    sudo -- apt-get install -y --no-install-recommends "$@"
}
