# shellcheck shell=bash
# The PIN itself: asked twice on the terminal, checked, hashed with yescrypt, stored in a root-only file. The PIN is
# never written anywhere in clear, never passed on a command line (it would show in ps), never logged.
# Sourced, never run.

: "${PIN_MIN_LENGTH:=6}"
PIN_MAX_LENGTH=64
# yescrypt cost (mkpasswd -R). 7 takes about 0.1 s and 64 MiB per check on a 15 W laptop core (i7-1265U, measured):
# barely noticeable at the lock screen, and 4 times the time and memory of the default (5) for anyone who copies the
# file and tries every PIN offline. See docs/security.md for what that does and does not buy.
PIN_HASH_COST=7

valid_min_length() { [[ $PIN_MIN_LENGTH =~ ^[0-9]+$ ]] && ((PIN_MIN_LENGTH >= 4)); }

# pin_problem PIN: why this PIN is refused (empty output: accepted).
pin_problem() {
    local pin=$1 i d step up=1 down=1
    # ASCII digits only: what every keyboard layout types in GDM's password field. LC_ALL=C makes [0-9] ASCII.
    [[ $pin =~ ^[0-9]+$ ]] || { echo "a PIN is made of the digits 0-9 only"; return; }
    ((${#pin} >= PIN_MIN_LENGTH)) || { echo "a PIN has at least $PIN_MIN_LENGTH digits"; return; }
    ((${#pin} <= PIN_MAX_LENGTH)) || { echo "a PIN has at most $PIN_MAX_LENGTH digits"; return; }
    [[ $pin =~ ^(.)\1*$ ]] && { echo "the same digit repeated is the first thing anyone tries"; return; }
    for ((i = 1; i < ${#pin}; i++)); do
        d=$(( ${pin:i:1} - ${pin:i-1:1} ))
        step=$(( (d + 10) % 10 ))
        ((step == 1)) || up=0
        ((step == 9)) || down=0
    done
    ((up || down)) && echo "a run of consecutive digits (like 123456) is the second thing anyone tries"
    return 0
}

# ask_pin -> the PIN on stdout, typed twice without echo on the terminal. Dies after three mismatches or refusals.
ask_pin() {
    local a b why tries=0 fd
    tty_available || die "no terminal to type the PIN on: run this in a terminal"
    exec {fd}<"$TTY"
    while ((tries < 3)); do
        tries=$((tries + 1))
        prompt_out "New PIN ($PIN_MIN_LENGTH or more digits): "
        IFS= read -r -s -u "$fd" a || die "no PIN typed"
        prompt_out $'\n'"Same PIN again: "
        IFS= read -r -s -u "$fd" b || die "no PIN typed"
        prompt_out $'\n'
        if [[ $a != "$b" ]]; then warn "the two PINs differ"; continue; fi
        why=$(pin_problem "$a")
        if [[ -n $why ]]; then warn "PIN refused: $why"; continue; fi
        exec {fd}<&-
        printf '%s' "$a"
        return 0
    done
    exec {fd}<&-
    die "no PIN set"
}

# hash_pin: stdin PIN -> its yescrypt hash on stdout.
hash_pin() { mkpasswd -m yescrypt -R "$PIN_HASH_COST" -s; }

# valid_hash HASH: a yescrypt hash as mkpasswd writes it. An empty field would let any input in (pam_pwdfile treats
# an empty hash as "no password"), so nothing else is ever written.
valid_hash() { [[ $1 =~ ^\$y\$[./0-9A-Za-z]+\$[./0-9A-Za-z]+\$[./0-9A-Za-z]{43}$ ]]; }

# pin_file_problems FILE: every line is USER:yescrypt-hash. Prints each bad line number; returns 1 if any.
pin_file_problems() {
    awk -F: '
        !($0 ~ /^[a-z_][a-z0-9_.-]*[$]?:\$y\$[.\/0-9A-Za-z]+\$[.\/0-9A-Za-z]+\$[.\/0-9A-Za-z]+$/) {print "line " NR; bad = 1}
        END {exit bad}' "$1"
}

# store_pin_hash USER HASH: (root) the PIN file with USER's line replaced, written atomically, mode 600; then USER's
# failure counter cleared.
store_pin_hash() {
    local user=$1 hash=$2 file dir
    valid_hash "$hash" || die "refusing to store something that is not a yescrypt hash"
    file=$(sys "$PIN_FILE")
    dir=$(sys "$PIN_DIR")
    install -d -m 755 "$dir"
    {
        [[ -f $file ]] && awk -F: -v u="$user" '$1 != u' "$file"
        printf '%s:%s\n' "$user" "$hash"
    } | write_file_atomic "$file" 600
    clear_counter "$user"
}

# drop_pin USER: (root) removes USER's line from the PIN file. Returns 1 if USER had no PIN.
drop_pin() {
    local user=$1 file
    file=$(sys "$PIN_FILE")
    [[ -f $file ]] && awk -F: -v u="$user" '$1 == u {found = 1} END {exit !found}' "$file" || return 1
    awk -F: -v u="$user" '$1 != u' "$file" | write_file_atomic "$file" 600
}

# clear_counter USER: (root) empties USER's PIN failure counter, as the reset hook does after a successful unlock.
clear_counter() {
    local dir
    dir=$(sys "$TALLY_DIR")
    [[ -d $dir ]] || return 0
    "$FAILLOCK_BIN" --dir "$dir" --user "$1" --reset
}
