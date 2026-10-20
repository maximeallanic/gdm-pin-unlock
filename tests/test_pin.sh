#!/usr/bin/env bash
# PIN rules, hash format, PIN file handling.
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"
load_libs

test_good_pins_are_accepted() {
    local p
    for p in 482915 907153 1357913579 000001 7700770; do
        t_eq "$(pin_problem "$p")" "" "PIN $p"
    done
    PIN_MIN_LENGTH=4
    t_eq "$(pin_problem 4821)" ""
}

test_bad_pins_are_refused_with_a_reason() {
    t_contains "$(pin_problem 48291)" "at least 6 digits"
    t_contains "$(pin_problem 48a915)" "digits 0-9 only"
    t_contains "$(pin_problem '482 915')" "digits 0-9 only"
    # Non-ASCII digits (Arabic-Indic, fullwidth) are refused: GDM's field receives what the layout types.
    t_contains "$(pin_problem '٤٨٢٩١٥')" "digits 0-9 only"
    t_contains "$(pin_problem '４８２９１５')" "digits 0-9 only"
    t_contains "$(pin_problem 111111)" "same digit"
    t_contains "$(pin_problem 123456)" "consecutive"
    t_contains "$(pin_problem 890123)" "consecutive"
    t_contains "$(pin_problem 654321)" "consecutive"
    t_contains "$(pin_problem "$(printf '1%.0s' {1..64})")" "same digit"
    t_contains "$(pin_problem "$(printf '%s' {10..50})")" "at most 64"
}

test_hash_is_yescrypt_and_checks_the_format() {
    local h
    h=$(printf %s 482915 | hash_pin)
    valid_hash "$h"
    # shellcheck disable=SC2016 # literal hash prefixes, not expansions
    t_contains "$h" '$y$'
    t_false valid_hash ''
    # shellcheck disable=SC2016 # literal hash, not an expansion
    t_false valid_hash '$6$salt$abc'
    t_false valid_hash "$h:extra"
}

test_pin_file_lines_are_checked() {
    local f h
    f=$(t_scratch pin)/pin.passwd
    h=$(printf %s 482915 | hash_pin)
    printf 'alice:%s\nbob:%s\n' "$h" "$h" >"$f"
    pin_file_problems "$f"
    # An empty hash would let anything in (pam_pwdfile treats it as "no password").
    printf 'carol:\n' >>"$f"
    t_eq "$(pin_file_problems "$f")" "line 3"
}

# A test prefix with an empty counter folder; the PIN belongs to the user running the tests.
prefix() {
    local r
    r=$(t_scratch root)
    mkdir -p "$r$TALLY_DIR"
    printf '%s' "$r"
}

test_store_replaces_only_that_users_line_mode_600() {
    local r me h1 h2 other
    r=$(prefix) me=$(id -un)
    h1=$(printf %s 482915 | hash_pin) h2=$(printf %s 907153 | hash_pin) other=$(printf %s 135792 | hash_pin)
    mkdir -p "$r$PIN_DIR"
    printf 'nobody:%s\n' "$other" >"$r$PIN_FILE"
    SYSROOT=$r store_pin_hash "$me" "$h1"
    SYSROOT=$r store_pin_hash "$me" "$h2"
    t_eq "$(stat -c %a "$r$PIN_FILE")" 600
    t_eq "$(grep -c "^$me:" "$r$PIN_FILE")" 1
    t_eq "$(grep "^$me:" "$r$PIN_FILE")" "$me:$h2"
    t_eq "$(grep '^nobody:' "$r$PIN_FILE")" "nobody:$other"
}

test_store_refuses_anything_but_a_hash() {
    local r
    r=$(prefix)
    (SYSROOT=$r store_pin_hash "$(id -un)" '' 2>/dev/null) && t_fail "empty hash stored"
    [[ ! -e $r$PIN_FILE ]] || t_fail "PIN file written"
}

test_drop_pin_removes_one_user() {
    local r me h
    r=$(prefix) me=$(id -un) h=$(printf %s 482915 | hash_pin)
    mkdir -p "$r$PIN_DIR"
    printf '%s:%s\nnobody:%s\n' "$me" "$h" "$h" >"$r$PIN_FILE"
    SYSROOT=$r drop_pin "$me"
    t_eq "$(cut -d: -f1 "$r$PIN_FILE")" nobody
    SYSROOT=$r t_false drop_pin "$me"
}

test_ask_pin_reads_twice_and_rejects_mismatch() {
    local f out
    f=$(t_scratch tty)/answers
    printf '482915\n482915\n' >"$f"
    t_eq "$(GDM_PIN_UNLOCK_TTY=$f TTY=$f ask_pin 2>/dev/null)" 482915
    printf '482915\n482916\n482915\n482915\n' >"$f"
    out=$(TTY=$f ask_pin 2>&1)
    t_contains "$out" "the two PINs differ"
    t_contains "$out" 482915
    printf '123456\n123456\n' >"$f"
    out=$(TTY=$f ask_pin 2>&1) && t_fail "consecutive PIN accepted"
    t_contains "$out" "consecutive"
}

run_tests
