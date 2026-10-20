#!/usr/bin/env bash
# The scenario harness: passes on every stock stack, and fails when the PIN lines are wrong (mutations), so that a
# green run before an install means something.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

test_scenarios_pass_on_every_stock_stack() {
    local d out
    for d in debian debian-fprintd ubuntu; do
        out=$("$ROOT/bin/gdm-pin-unlock" test "$FIXTURES/$d") || { printf '%s\n' "$out"; t_fail "$d"; }
        t_contains "$out" "1..11"
        t_not_contains "$out" "not ok"
    done
}

# mutant FILE SED-SCRIPT -> a copy of the tool with that edit, for one test.
mutant() {
    local m
    m=$(t_scratch mutant)
    cp -r "$ROOT/bin" "$ROOT/lib" "$ROOT/share" "$m/"
    sed -i "$2" "$m/$1"
    cmp -s "$ROOT/$1" "$m/$1" && { t_fail "mutation '$2' changed nothing in $1"; return 1; }
    printf '%s' "$m"
}

# caught FILE SED-SCRIPT EXPECTED-FAILURE: the harness of the mutant fails, on that scenario among others.
caught() {
    local m out
    m=$(mutant "$1" "$2") || return 1
    out=$("$m/bin/gdm-pin-unlock" test "$FIXTURES/debian" 2>&1) && t_fail "mutation '$2' passed the harness"
    t_contains "$out" "not ok" "mutation '$2'"
    t_contains "$out" "$3" "mutation '$2'"
}

# (default=3 is not a mutation worth testing: it lands on authfail, which records nothing once the PIN is locked.)
test_lockout_jump_past_common_auth_is_caught() {
    # Would let anything in once the PIN is locked out: the jump skips the password check itself.
    caught lib/pam-lines.sh 's/default=4\]/default=5]/' "lock the PIN out"
}

test_lockout_jump_onto_permit_is_caught() {
    caught lib/pam-lines.sh 's/default=4\]/default=2]/' "lock the PIN out"
}

test_permit_not_sufficient_is_caught() {
    caught lib/pam-lines.sh 's/sufficient\\tpam_permit/optional\\tpam_permit/' "right PIN unlocks"
}

test_pin_check_not_skipping_on_failure_is_caught() {
    # default=2 -> default=ignore: a wrong PIN would fall through to pam_permit.
    caught lib/pam-lines.sh 's/\[success=ignore default=2\]/[default=ignore]/' "wrong code refused"
}

test_required_reset_hook_is_caught() {
    # shellcheck disable=SC2016 # a sed program matching the source text of lib/pam-lines.sh, not an expansion
    caught lib/pam-lines.sh 's/optional\\tpam_exec.so quiet $reset\\t$m\\\\$/required\\tpam_exec.so quiet $reset\\t$m\\\\/' \
        "even when the reset hook fails"
}

test_missing_fingerprint_reset_is_caught() {
    # shellcheck disable=SC2016 # a sed program matching the source text of lib/pam-lines.sh, not an expansion
    caught lib/pam-lines.sh 's/pam_exec.so quiet $reset\\t$m" "$fp"/pam_permit.so\\t$m" "$fp"/' "fingerprint match clears"
}

test_lax_counter_limit_is_caught() {
    caught share/faillock.conf 's/^deny = 5$/deny = 50/' "lock the PIN out"
}

test_harness_refuses_root_and_odd_paths() {
    local out
    out=$(XDG_CACHE_HOME="$TEST_TMPDIR/with space" "$ROOT/bin/gdm-pin-unlock" test "$FIXTURES/debian" 2>&1) &&
        t_fail "ran in a path with a space"
    t_contains "$out" "PAM arguments cannot hold"
}

run_tests
