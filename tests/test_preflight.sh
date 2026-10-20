#!/usr/bin/env bash
# Distribution detection, what common-auth may hold, remote login detection.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
load_libs

# distro_of OS-RELEASE-CONTENT -> detect_distro's output and stderr, under a fake root.
distro_of() {
    local r
    r=$(t_scratch root)
    mkdir -p "$r/etc"
    printf '%s\n' "$1" >"$r/etc/os-release"
    SYSROOT=$r detect_distro 2>&1
}

test_debian_and_ubuntu_are_detected() {
    t_eq "$(distro_of 'ID=debian')" debian
    t_eq "$(distro_of 'ID=ubuntu
ID_LIKE=debian')" ubuntu
    t_eq "$(distro_of 'ID=linuxmint
ID_LIKE="ubuntu debian"')" ubuntu
    t_eq "$(distro_of 'ID="raspbian"
ID_LIKE=debian')" debian
}

test_fedora_arch_and_others_are_refused_with_a_reason() {
    local out
    out=$(distro_of 'ID=fedora') && t_fail "fedora accepted"
    t_contains "$out" "pam_pwdfile"
    out=$(distro_of 'ID=rocky
ID_LIKE="rhel centos fedora"') && t_fail "rocky accepted"
    t_contains "$out" "not packaged in"
    out=$(distro_of 'ID=arch') && t_fail "arch accepted"
    t_contains "$out" "system-local-login"
    out=$(distro_of 'ID=endeavouros
ID_LIKE=arch') && t_fail "endeavouros accepted"
    out=$(distro_of 'ID=opensuse-tumbleweed
ID_LIKE="opensuse suse"') && t_fail "opensuse accepted"
    t_contains "$out" "Unsupported distribution"
}

# common_auth_with LINE... -> check_common_auth on a stock Debian common-auth with LINE(s) added; its stderr.
common_auth_with() {
    local f
    f=$(t_scratch ca)/common-auth
    cp "$FIXTURES/debian/common-auth" "$f"
    printf '%s\n' "$@" >>"$f"
    check_common_auth "$f" 2>&1
}

test_stock_common_auth_is_accepted() {
    check_common_auth "$FIXTURES/debian/common-auth"
    check_common_auth "$FIXTURES/debian-fprintd/common-auth"
    check_common_auth "$FIXTURES/ubuntu/common-auth"
    common_auth_with 'auth	optional			pam_cap.so' >/dev/null
}

test_modules_a_pin_must_not_skip_are_refused() {
    local out
    out=$(common_auth_with 'auth required pam_u2f.so') && t_fail "u2f accepted"
    t_contains "$out" "second factor"
    out=$(common_auth_with 'auth [default=die] pam_faillock.so authfail') && t_fail "faillock accepted"
    t_contains "$out" "system lockout"
    out=$(common_auth_with 'auth [success=end default=ignore] pam_sss.so use_first_pass') && t_fail "sss accepted"
    t_contains "$out" "network accounts"
    out=$(common_auth_with '-auth optional pam_systemd_home.so') && t_fail "homed accepted"
    t_contains "$out" "storage unlocked with the password"
    out=$(common_auth_with 'auth optional /usr/lib/security/pam_something.so') && t_fail "unknown accepted"
    t_contains "$out" "uses pam_something.so: unknown"
}

test_includes_and_missing_password_are_refused() {
    local out f
    out=$(common_auth_with '@include common-extra') && t_fail "@include accepted"
    t_contains "$out" "includes another file"
    out=$(common_auth_with 'auth substack extra') && t_fail "substack accepted"
    f=$(t_scratch ca)/common-auth
    printf '%s\n' 'auth required pam_permit.so' >"$f"
    out=$(check_common_auth "$f" 2>&1) && t_fail "no pam_unix accepted"
    t_contains "$out" "no pam_unix.so"
}

test_other_includes_must_not_add_auth_lines() {
    local d
    d=$(t_scratch inc)
    cp "$FIXTURES/debian"/* "$d/"
    printf 'account required pam_unix.so\n' >"$d/common-account"
    check_other_includes "$d" "$d/gdm-password" "$d/gdm-fingerprint"
    printf 'auth required pam_permit.so\n' >>"$d/common-account"
    t_false check_other_includes "$d" "$d/gdm-password" "$d/gdm-fingerprint" 2>/dev/null
}

test_remote_login_is_detected_from_the_enabled_unit() {
    local r
    r=$(t_scratch root)
    mkdir -p "$r/etc/systemd/system/graphical.target.wants"
    SYSROOT=$r t_false remote_login_enabled
    ln -s /usr/lib/systemd/system/gnome-remote-desktop.service "$r/etc/systemd/system/graphical.target.wants/"
    SYSROOT=$r remote_login_enabled
}

run_tests
