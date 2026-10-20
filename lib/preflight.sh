# shellcheck shell=bash
# Read-only checks that decide whether this system can take a PIN safely: distribution, GDM stacks, what the PIN
# would skip in common-auth, remote login, packages. Sourced, never run. Each check prints why it refuses.

# os_release_field KEY FILE: the value of KEY=, quotes removed.
os_release_field() { sed -n "s/^$1=[\"']\{0,1\}\([^\"']*\)[\"']\{0,1\}\$/\1/p" "$2" | head -n1; }

# The distribution, from os-release: "debian", "ubuntu", or the reason it is refused (on stderr, return 1).
detect_distro() {
    local file id like
    file=$(sys /etc/os-release)
    [[ -r $file ]] || { echo "cannot read $file: unknown distribution" >&2; return 1; }
    # Parsed, not sourced: verify runs as root and has no reason to execute a configuration file.
    id=$(os_release_field ID "$file")
    like=$(os_release_field ID_LIKE "$file")
    case " $id $like " in
    *" debian "* | *" ubuntu "*)
        [[ $id == ubuntu || " $like " == *" ubuntu "* ]] && { printf ubuntu; return 0; }
        printf debian
        return 0 ;;
    *" fedora "* | *" rhel "* | *" centos "*)
        cat >&2 <<'EOF'
Fedora and the Red Hat family are not supported: pam_pwdfile, the module that checks the PIN, is not packaged in
Fedora or EPEL, and this tool does not build PAM modules from source. (Their GDM stacks also differ: authselect
substacks and SELinux labels.) Nothing was changed.
EOF
        return 1 ;;
    *" arch "*)
        cat >&2 <<'EOF'
Arch Linux is not supported yet. pam_pwdfile is packaged (libpam_pwdfile in extra), but Arch's gdm-password runs
system-local-login, whose auth phase holds the system lockout (pam_faillock preauth), pam_shells and pam_nologin.
A PIN placed before it would skip them; placing it inside means editing system-auth, shared by every service.
Neither is safe, so nothing was changed. See docs/distributions.md.
EOF
        return 1 ;;
    *)
        echo "Unsupported distribution \"${id:-unknown}\": only Debian, Ubuntu and their derivatives with GDM are supported. Nothing was changed." >&2
        return 1 ;;
    esac
}

# Modules common-auth may hold. A right PIN ends the auth phase before common-auth runs, so everything in it is
# skipped: these are the modules whose skipping costs nothing (the password check itself, its fallbacks, the other
# way to log in). Anything else is refused by name.
COMMON_AUTH_ALLOWED='pam_unix.so pam_deny.so pam_permit.so pam_cap.so pam_fprintd.so pam_faildelay.so'

# why_refused MODULE: why a right PIN must not skip this module.
why_refused() {
    case $1 in
    pam_u2f.so | pam_yubico.so | pam_google_authenticator.so | pam_oath.so | pam_duo.so | pam_pkcs11.so | pam_p11.so)
        echo "a second factor: the PIN would log in without it" ;;
    pam_faillock.so | pam_tally2.so | pam_tally.so)
        echo "the system lockout after wrong passwords: the PIN would bypass it" ;;
    pam_sss.so | pam_krb5.so | pam_winbind.so | pam_ldap.so)
        echo "network accounts: a PIN login gets no Kerberos ticket or cached credentials" ;;
    pam_systemd_home.so | pam_ecryptfs.so | pam_mount.so | pam_fscrypt.so | pam_gnome_keyring.so)
        echo "storage unlocked with the password: a PIN login cannot unlock it" ;;
    *)
        echo "unknown to this tool: the PIN would skip it" ;;
    esac
}

# check_common_auth FILE: every auth module of common-auth may be skipped by a right PIN.
check_common_auth() {
    local file=$1 bad=0 line module
    local -a f
    [[ -r $file ]] || { echo "cannot read $file" >&2; return 1; }
    while IFS= read -r line; do
        # The control field may be [a b c]: replace it by one word before splitting.
        line=${line/\[*\]/CTRL}
        read -r -a f <<<"$line"
        case ${f[0]} in
        auth | -auth) ;;
        @include)
            echo "$file includes another file (${f[*]}): not supported" >&2; bad=1; continue ;;
        *) continue ;;
        esac
        [[ ${f[1]:-} == include || ${f[1]:-} == substack ]] && { echo "$file: '${f[*]}' is not supported" >&2; bad=1; continue; }
        module=${f[2]:-}
        module=${module##*/}
        if [[ " $COMMON_AUTH_ALLOWED " != *" $module "* ]]; then
            echo "$file uses $module: $(why_refused "$module")." >&2
            bad=1
        fi
    done < <(grep -vE '^[[:space:]]*(#|$)' "$file")
    grep -qE '^[^#]*pam_unix\.so' "$file" || { echo "$file has no pam_unix.so: the password fallback is missing" >&2; bad=1; }
    ((bad == 0))
}

# check_other_includes DIR STACK...: the files the GDM stacks @include besides common-auth add no auth lines.
check_other_includes() {
    local dir=$1 inc bad=0
    shift
    while read -r inc; do
        [[ $inc == common-auth ]] && continue
        [[ -r $dir/$inc ]] || continue
        if grep -qE '^[[:space:]]*-?auth[[:space:]]' "$dir/$inc"; then
            echo "$dir/$inc, included by the GDM stacks, has auth lines: not supported" >&2
            bad=1
        fi
    done < <(sed -n 's/^@include[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$@" | sort -u)
    ((bad == 0))
}

# remote_login_enabled: GNOME Remote Desktop's system service (remote login through GDM over RDP) is enabled. The
# GDM greeter it serves uses gdm-password, so a PIN would be accepted over the network.
remote_login_enabled() {
    local link
    for link in "$(sys /etc/systemd/system)"/*.wants/gnome-remote-desktop.service; do
        [[ -e $link || -L $link ]] && return 0
    done
    return 1
}

# Packages, by what the tool needs from them. Debian and Ubuntu use the same names (libpam-pwdfile is in universe).
missing_packages() {
    local -a pkgs=()
    pam_module_path pam_pwdfile.so >/dev/null || pkgs+=(libpam-pwdfile)
    { pam_module_path pam_faillock.so && pam_module_path pam_exec.so && pam_module_path pam_permit.so; } >/dev/null ||
        pkgs+=(libpam-modules)
    [[ -x $FAILLOCK_BIN ]] || pkgs+=(libpam-modules-bin)
    command -v mkpasswd >/dev/null || pkgs+=(whois)
    command -v python3 >/dev/null || pkgs+=(python3)
    ((${#pkgs[@]} == 0)) || printf '%s\n' "${pkgs[@]}"
}

# yescrypt_works: mkpasswd and libcrypt can make and check a yescrypt hash (libxcrypt; Debian 11+, Ubuntu 22.04+).
yescrypt_works() {
    local h
    h=$(printf '%s' 0000 | mkpasswd -m yescrypt -s 2>/dev/null) || return 1
    [[ $h == "\$y\$"* ]]
}
