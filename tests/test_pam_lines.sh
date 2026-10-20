#!/usr/bin/env bash
# The PIN lines: inserted exactly, removed exactly (byte for byte back to the stock files), refused on any other shape.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
load_libs

# stacks DISTRO -> a scratch copy of a fixture directory.
stacks() { local d; d=$(t_scratch "$1"); cp "$FIXTURES/$1"/* "$d/"; printf '%s' "$d"; }
insert() { pin_pam_insert "$1/gdm-password" "$1/gdm-fingerprint" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK"; }

test_stock_stacks_pass_the_check() {
    local d
    for d in debian debian-fprintd ubuntu; do
        pin_pam_check "$FIXTURES/$d/gdm-password" "$FIXTURES/$d/gdm-fingerprint"
    done
}

test_insert_then_remove_gives_back_the_same_bytes() {
    local d s
    for d in debian ubuntu; do
        s=$(stacks "$d")
        insert "$s"
        t_false cmp -s "$s/gdm-password" "$FIXTURES/$d/gdm-password"
        pin_pam_remove "$s/gdm-password" "$s/gdm-fingerprint"
        t_same_file "$FIXTURES/$d/gdm-password" "$s/gdm-password"
        t_same_file "$FIXTURES/$d/gdm-fingerprint" "$s/gdm-fingerprint"
    done
}

test_inserted_lines_are_the_documented_ones() {
    local s expected
    s=$(stacks debian)
    insert "$s"
    expected=$(printf '%s\n' \
        'auth	required	pam_succeed_if.so user != root quiet_success' \
        'auth	[success=ignore default=4]	pam_faillock.so preauth conf=/etc/security/gdm-pin-unlock/faillock.conf	# gdm-pin-unlock' \
        'auth	[success=ignore default=2]	pam_pwdfile.so pwdfile=/etc/security/gdm-pin-unlock/pin.passwd nodelay	# gdm-pin-unlock' \
        'auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset	# gdm-pin-unlock' \
        'auth	sufficient	pam_permit.so	# gdm-pin-unlock' \
        'auth	[default=ignore]	pam_faillock.so authfail conf=/etc/security/gdm-pin-unlock/faillock.conf	# gdm-pin-unlock' \
        '@include common-auth' \
        'auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset	# gdm-pin-unlock' \
        'auth    optional        pam_gnome_keyring.so')
    t_eq "$(sed -n '3,11p' "$s/gdm-password")" "$expected"
    t_eq "$(sed -n '4,5p' "$s/gdm-fingerprint")" "$(printf '%s\n' \
        'auth	[success=ok default=die]	pam_fprintd.so' \
        'auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset	# gdm-pin-unlock')"
}

test_render_is_idempotent() {
    local s a b
    s=$(stacks debian) a=$(t_scratch a) b=$(t_scratch b)
    pin_pam_render "$s" "$a" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK"
    pin_pam_render "$a" "$b" "$CONF_FILE" "$PIN_FILE" "$RESET_HOOK"
    t_same_file "$a/gdm-password" "$b/gdm-password"
    t_same_file "$a/gdm-fingerprint" "$b/gdm-fingerprint"
}

# refused_after SED-SCRIPT FILE TEXT: that edit of a stock stack makes the check refuse, saying TEXT.
refused_after() {
    local s out
    s=$(stacks debian)
    sed -i "$1" "$s/$2"
    out=$(pin_pam_check "$s/gdm-password" "$s/gdm-fingerprint" 2>&1) && t_fail "accepted after '$1' on $2"
    t_contains "$out" "$3"
}

test_refuses_a_second_factor_after_common_auth() {
    refused_after '/^@include common-auth$/a auth required pam_u2f.so' gdm-password "not Debian's/Ubuntu's"
}

test_refuses_a_line_before_common_auth() {
    refused_after '/^@include common-auth$/i auth requisite pam_faillock.so preauth' gdm-password "pam_faillock"
}

test_refuses_another_pin_setup() {
    refused_after '/^@include common-auth$/i auth sufficient pam_pwdfile.so pwdfile=/etc/pin' gdm-password "another PIN setup"
}

test_refuses_existing_lines_of_this_tool() {
    local s out
    s=$(stacks debian)
    insert "$s"
    out=$(pin_pam_check "$s/gdm-password" "$s/gdm-fingerprint" 2>&1) && t_fail "accepted twice"
    t_contains "$out" "already has gdm-pin-unlock lines"
}

test_refuses_spaces_instead_of_tabs_on_the_anchor() {
    # Same auth lines once whitespace is collapsed, but uninstall could not give back these exact bytes.
    refused_after 's/^auth\trequired\tpam_fprintd.so$/auth    required    pam_fprintd.so/' gdm-fingerprint "pam_fprintd"
}

test_refuses_a_fingerprint_stack_without_fprintd_required() {
    refused_after 's/^auth\trequired\tpam_fprintd.so$/auth\tsufficient\tpam_fprintd.so/' gdm-fingerprint "not Debian's/Ubuntu's"
}

run_tests
