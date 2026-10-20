# How it works

GNOME has no PIN of its own (a `pam_gnome_shell_pin` design exists, nothing shipped). This tool builds one from
maintained PAM modules and changes only the two GDM services. Everything below is what `install.sh` writes; the
same code rebuilds it in `verify` and in the scenario harness, so the three cannot drift apart.

## The lines added to `/etc/pam.d/gdm-password`

The stock Debian/Ubuntu file starts its auth phase like this:

```
auth    requisite       pam_nologin.so
auth	required	pam_succeed_if.so user != root quiet_success
@include common-auth
auth    optional        pam_gnome_keyring.so
```

After install (every added line ends with `# gdm-pin-unlock`):

```
auth    requisite       pam_nologin.so
auth	required	pam_succeed_if.so user != root quiet_success
auth	[success=ignore default=4]	pam_faillock.so preauth conf=/etc/security/gdm-pin-unlock/faillock.conf	(1)
auth	[success=ignore default=2]	pam_pwdfile.so pwdfile=/etc/security/gdm-pin-unlock/pin.passwd nodelay	(2)
auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset				(3)
auth	sufficient	pam_permit.so										(4)
auth	[default=ignore]	pam_faillock.so authfail conf=/etc/security/gdm-pin-unlock/faillock.conf		(5)
@include common-auth
auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset				(6)
auth    optional        pam_gnome_keyring.so
```

1. **Is the PIN locked out?** `pam_faillock preauth` reads the PIN counter. Below 5 failures it succeeds and the
   next line runs. At 5 it fails, and `default=4` jumps over lines 2 to 5: straight to `common-auth`, the password.
   For an unknown user it returns "ignore", which also jumps.
2. **Is it the PIN?** `pam_pwdfile` hashes what was typed and compares it with the user's line in the PIN file. A
   match goes on to line 3. Anything else (wrong PIN, a password, no PIN for this user, no PIN file) jumps two lines,
   to line 5.
3. **Right PIN: clear the counter.** `optional`, so whatever the hook does, it cannot refuse the login.
4. **Right PIN: done.** `sufficient pam_permit` ends the auth phase with success (the `required` line before it
   succeeded too).
5. **Not the PIN: count one failure**, then carry on with `common-auth`, which checks the same typed text as your
   password (`pam_unix` reuses it; there is one field and one prompt).
6. **Password accepted: clear the counter.** A wrong password stops inside `common-auth` (`requisite pam_deny`), so
   this line only runs after a success.

## The change to `/etc/pam.d/gdm-fingerprint`

```
-auth	required	pam_fprintd.so
+auth	[success=ok default=die]	pam_fprintd.so
+auth	optional	pam_exec.so quiet /usr/local/libexec/gdm-pin-unlock-reset	# gdm-pin-unlock
```

A fingerprint match also clears the PIN counter. `[success=ok default=die]` gives the same result as `required`
(nothing after it can make a failed scan succeed) but stops at once on a failure, so the reset only runs after a
match.

## Files

| Path | Owner, mode | What |
|---|---|---|
| `/etc/security/gdm-pin-unlock/pin.passwd` | root, 600 | `user:$y$...` lines, one per user with a PIN |
| `/etc/security/gdm-pin-unlock/faillock.conf` | root, 644 | the counter: `deny = 5`, `unlock_time = never`, its own `dir` |
| `/var/lib/gdm-pin-unlock/tally/` | root, 700 | the counter files (one per user), kept across reboots |
| `/var/lib/gdm-pin-unlock/stock/` | root, 700 | the two stacks as they were before the install |
| `/usr/local/libexec/gdm-pin-unlock-reset` | root, 755 | `faillock --reset` for the user who just authenticated |
| `/usr/local/lib/gdm-pin-unlock/`, `/usr/local/sbin/gdm-pin-unlock` | root | the tool itself, for `set-pin`, `verify`, `uninstall` |
| `/var/backups/gdm-pin-unlock/pam.d-<date>/` | root, 700 | a copy of `/etc/pam.d` taken before the change; kept after uninstall |

## The install, step by step

1. **Checks (as you, read-only)**: distribution, your account, the two GDM stacks are exactly the stock shape, nothing
   in `common-auth` that a PIN must not skip, no other PIN setup, GNOME Remote Login off. See
   [security.md](security.md) for why each one matters.
2. **Packages**: `libpam-pwdfile` and `whois` (for `mkpasswd`), plus `libpam-modules-bin` and `python3` if missing,
   with `apt-get install --no-install-recommends` after you confirm.
3. **The exact diff** of both stacks.
4. **The scenario harness** on copies of your stacks (below). Any failure stops the install.
5. **Confirmation**, then **the PIN**, typed twice without echo, hashed with yescrypt by `mkpasswd`.
6. **One `sudo` call** (`gdm-pin-unlock _apply`) that refuses if a stack changed since step 3, backs up `/etc/pam.d`,
   installs the files, writes the PIN file and then the stacks atomically, runs `verify`, and restores the two stacks
   from the backup if verification fails.

## The scenario harness

`gdm-pin-unlock test [PAMDIR]` (and step 4 of the install) replays 11 scenarios on copies of a system's GDM stacks:

```
ok 1 - right PIN unlocks
ok 2 - password unlocks with one prompt, counter cleared
ok 3 - wrong code refused, one PIN failure counted
ok 4 - fingerprint match clears the PIN counter
ok 5 - right PIN still unlocks after 4 wrong codes
ok 6 - 5 wrong codes lock the PIN out: right PIN refused
ok 7 - password still unlocks after the lockout, counter cleared
ok 8 - PIN works again after the unlock
ok 9 - right PIN unlocks even when the reset hook fails
ok 10 - a user without a PIN cannot use someone else's PIN
ok 11 - a user without a PIN still unlocks with the password
1..11
```

It runs as your user, without root, and writes only under `~/.cache/gdm-pin-unlock/`. `pamtester` cannot do this (it
only opens services in `/etc/pam.d`), so `lib/pam_auth.py` calls `pam_start_confdir()` (Linux-PAM 1.4 and later),
which reads a service from a private folder. In the copies, and only there:

- the PIN lines are inserted by the same function the install uses, pointing at a test PIN file, counter and hook;
- `pam_unix` in `common-auth` becomes `pam_pwdfile` with a test password (same control field, so the jumps of your
  real `common-auth` are exercised), `pam_fprintd` in `common-auth` becomes `pam_deny`;
- `pam_fprintd` in `gdm-fingerprint` becomes `pam_pwdfile` with a test "finger";
- `pam_gnome_keyring` is dropped (it would pass the test secrets to your running keyring daemon);
- `@include` lines are inlined, which is how Linux-PAM reads them. (libpam up to 1.5.2, in Debian 12 and Ubuntu
  22.04, resolves `@include` against `/etc/pam.d` even under `pam_start_confdir()`, which would test your real
  `common-auth` instead of the copy.)

Every attempt also fails if the stack asks for the secret more than once, since GDM shows a single field.

The test suite runs mutations of the PIN lines (wrong jumps, `pam_permit` not `sufficient`, a `required` hook, no
fingerprint reset, a higher `deny`) and checks that the harness catches each one, so a green run means something.

## Tests

- `tests/run.sh`: unit tests (PAM lines byte for byte, refusals, PIN rules, PIN file), the harness on stock Debian,
  Ubuntu and Debian-with-fprintd stacks, the mutations, a full install / verify / set-pin / uninstall into a test
  prefix, and the one-line bootstrap with a stub `curl`. No root, nothing outside `~/.cache`.
- `tests/e2e/container.sh`: in a throwaway container, as root: the real installer run by a user through `sudo`, then
  the **installed** stacks driven with the real `pam_unix` and a real password (PIN, password, lockout, recovery,
  `set-pin`, PAM module removed), then `uninstall` and a byte comparison of `/etc/pam.d` with its state before the
  install. CI runs it on Debian 12, 13 and testing, Ubuntu 22.04 and 24.04. It refuses to run outside a container.
