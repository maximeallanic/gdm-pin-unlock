# Security model

A PIN is a shorter secret than a password. This page says what that costs, what the tool does to keep the cost
small, and what it cannot protect against. If you find a way around any promise on this page, please report it
privately (see [SECURITY.md](../SECURITY.md)).

## What the PIN can and cannot open

| | PIN | Password | Fingerprint |
|---|---|---|---|
| GNOME lock screen | yes, until locked out | yes | yes (if set up) |
| GDM login screen (after boot or log out) | yes, until locked out | yes | yes (if set up) |
| `sudo`, polkit administrator prompts, `su` | **no** | yes | as configured by your distribution |
| Text console (Ctrl+Alt+F3), SSH, any other PAM service | **no** | yes | as before |
| GNOME keyring (saved Wi-Fi, browser and app secrets) | **no**, see below | yes | no |
| Changing your password | **no** | yes | no |

Only the two GDM services are changed (`/etc/pam.d/gdm-password` and `/etc/pam.d/gdm-fingerprint`). The GNOME lock
screen goes through GDM's `gdm-password` service, so it is covered by the same lines.

## The PIN and the GNOME keyring

Your login keyring is encrypted with your account password. At a password login, `pam_gnome_keyring` receives the
password typed in GDM and unlocks the keyring with it. A PIN login never gets that far (a right PIN ends the
authentication early) and the PIN is not the keyring password anyway, so **after a PIN login at the GDM login
screen, the keyring stays locked**: GNOME asks for your password the first time an application needs a secret
(Wi-Fi, browser, mail, online accounts). Fingerprint logins have the same limit.

On the **lock screen** this does not matter: the keyring was unlocked when the session started and GNOME does not
lock it again when the screen locks. The intended use is therefore: password once after boot, PIN on the lock screen.

Do not work around this by setting an empty keyring password: that stores every secret unencrypted on disk.

## Guessing the PIN at the screen

- The PIN is checked by `pam_pwdfile` against a yescrypt hash. Each try is a full GDM authentication.
- A separate `pam_faillock` counter (its own folder, `/var/lib/gdm-pin-unlock/tally`, not the system one) records
  every failed attempt in the GDM password field (wrong PIN or wrong password: both pass through the PIN check
  first). After **5 consecutive failures** the PIN is skipped entirely: only the password and the fingerprint work.
- The lock is **not timed** (`unlock_time = never`) and **survives a reboot** (the counter lives in `/var/lib`, not in
  `/run`). It is lifted by the next successful unlock with the password or the fingerprint.
- Any successful unlock clears the counter, including one with the PIN. An attacker who can come back between your
  unlocks gets at most 4 guesses per visit without triggering the lockout (the 5th would lock the PIN and you would
  notice, because your PIN stops working).

| PIN | Possible values (a few trivial ones are refused) | Chance that 4 guesses hit a random PIN |
|---|---|---|
| 4 digits (`--min-length 4`) | 10,000 | 1 in 2,500 |
| 6 digits (default minimum) | 1,000,000 | 1 in 250,000 |
| 8 digits | 100,000,000 | 1 in 25,000,000 |

Those odds hold for a PIN chosen at random. Dates, years, repeated pairs and patterns on the keypad are guessed
first; pick digits with no meaning. The installer refuses a single repeated digit and runs of consecutive digits
(`123456`, `987654`, `890123`), nothing more: it cannot know which dates matter to you.

The account password is never locked by this counter, so the lockout cannot be used to lock you out of your
machine: someone typing 5 wrong codes only disables the PIN until you use your password.

## Offline attacks on the hash file

`/etc/security/gdm-pin-unlock/pin.passwd` is `root:root`, mode `600`. Only root (and GDM's worker, which runs as root)
can read it. `gdm-pin-unlock verify` checks the owner, the mode and that every line is a well-formed yescrypt hash.

Anyone who can read that file can try every PIN offline, and **a PIN does not survive that**: yescrypt at the cost
used here (`-R 7`, about 0.1 s and 64 MiB per try on one laptop core) means about 17 core-minutes for every 4-digit
PIN and about 28 core-hours for every 6-digit PIN, less with more cores. That is the nature of short PINs (Windows
and Android protect theirs with a TPM or a secure element; Linux GDM offers nothing comparable today). Who can read
the file:

- **root**: root can already do anything, including removing the PIN lines. Nothing is lost.
- **Someone with your disk and no disk encryption** (stolen laptop, booting another system): they can already read
  all your files. Use full-disk encryption (LUKS); then the file is as protected as everything else.
- **A backup that copies `/etc`**: treat such backups as sensitive (they already hold `/etc/shadow`).

Consequences: **do not reuse a PIN that protects something else** (bank card, phone SIM), and use full-disk
encryption.

## What a right PIN skips, and why the installer refuses some systems

A right PIN ends GDM's authentication before `common-auth` runs. Everything in `common-auth` (and after it in
`gdm-password`) is therefore skipped. That is harmless for the password check itself and for the fingerprint, and
harmful for anything else. So the installer reads your `common-auth` and refuses to install when it holds anything
besides `pam_unix`, `pam_deny`, `pam_permit`, `pam_cap`, `pam_fprintd` or `pam_faildelay`, for example:

- a **second factor** (`pam_u2f`, `pam_yubico`, `pam_google_authenticator`, `pam_oath`, smart cards): the PIN would
  log in without it;
- a **system lockout** (`pam_faillock`, `pam_tally2`): the PIN would bypass it;
- **network accounts** (`pam_sss`, `pam_krb5`, `pam_winbind`, `pam_ldap`): no Kerberos ticket or cached credentials
  after a PIN login;
- **storage unlocked with the password** (`pam_systemd_home`, `pam_ecryptfs`, `pam_mount`, `pam_fscrypt`): a PIN
  login could not unlock your home.

It also refuses if the auth lines of the two GDM stacks are not exactly Debian's/Ubuntu's, if the files they include
for other phases contain auth lines, or if another PIN setup is already present.

### After the install: the guard

`common-auth` can change later (installing `libpam-u2f`, `sssd`, a `pam-auth-update` profile). The install therefore
also adds a **guard**: an apt hook (`/etc/apt/apt.conf.d/99gdm-pin-unlock`, run after every dpkg operation) and a
systemd path unit (`gdm-pin-unlock-guard.path`, watching `/etc/pam.d`) that run `gdm-pin-unlock guard` as root. The
guard runs `verify --quiet`; when anything is wrong (a module in `common-auth` that a PIN would skip, stacks that are
no longer what the install wrote, a missing PAM module, a missing file) it takes the marked PIN lines out of the two
GDM stacks and says so on the terminal (apt) or in the journal (`journalctl -u gdm-pin-unlock-guard`). The password
and the fingerprint are then in charge again. It fails safe: a false alarm costs you the PIN, never the way in. To get
the PIN back, fix the cause, run `sudo gdm-pin-unlock uninstall` and the installer again. The guard and the install
never write the stacks at the same time (a lock on `/run/gdm-pin-unlock.lock`). What the guard does not see: a change
made while the machine is off and applied with no dpkg run and no running systemd (a live USB); `verify` reports it
the next time you run it.

## Remote login

GNOME Remote Desktop can serve the GDM login screen over RDP ("remote login"). That screen uses the same
`gdm-password` service, so the PIN would work over the network. The installer refuses when the system service
`gnome-remote-desktop.service` is enabled, unless you pass `--allow-remote-login`. `verify` reports it if it is
enabled later. Desktop sharing of an already open session is not affected.

If you do pass `--allow-remote-login`, two more things hold for a network attacker, who can try many times in
parallel and measure time:

- **The counter is not atomic.** `pam_faillock` reads the count (preauth) in one step and records the failure
  (authfail) in another, so many simultaneous attempts can all be judged before any is recorded, and the 5-failure
  limit can be overshot. At the screen, with one keyboard, this does not happen; over RDP it can. Rate limiting is
  not a defence on a network-exposed PIN: keep Remote Login off, or do not use a PIN on that machine.
- **A timing difference shows who has a PIN.** An account without a line in the PIN file fails quickly; one with a PIN
  costs about 0.1 s more (the yescrypt hash is computed). Someone who can measure the response time of the login
  screen can tell which accounts have a PIN. Locally this is no information; remotely it is a small one.

## Root and other users

- `root` cannot have a PIN; GDM's stacks refuse root before the PIN lines run.
- Each user has their own line in the PIN file and their own counter. A PIN only opens the account it was set for
  (tested: another user typing your PIN is refused and counted).
- Users without a PIN are unaffected; their failed attempts are counted in the PIN counter too, which changes nothing
  for them.

## The pieces and how much to trust them

- **`pam_pwdfile`** (Debian/Ubuntu package `libpam-pwdfile`): a 250-line module. Its upstream repository
  (`tiwe-de/libpam-pwdfile`) is archived and unchanged since 2017; the Debian package is maintained by the upstream
  author (2.0-1, 2024; Debian 12 ships 1.0). It was reviewed for this project:
  - it reads the typed text with `pam_get_authtok()`, so the password module after it reuses the same text: one
    field, one prompt (tested with the real `pam_unix` in the end-to-end test);
  - it hashes with `crypt_r()` from libxcrypt, which handles yescrypt;
  - **an empty hash field means "no password" and lets any input in**. This tool only ever writes lines that match
    a strict yescrypt pattern, and `verify` rejects any other line;
  - a missing or unreadable file returns `PAM_AUTHINFO_UNAVAIL`: the PIN is skipped and the password works.
- **`pam_faillock`** and **`pam_exec`**: part of Linux-PAM (`libpam-modules`). `conf=` and `unlock_time = never` exist
  since Linux-PAM 1.4.0.
- **The reset hook** (`/usr/local/libexec/gdm-pin-unlock-reset`) runs as root through `pam_exec` after a successful
  authentication. It never sees the PIN (`pam_exec` is not given `expose_authtok`) and only runs
  `faillock --reset` for the user who just authenticated. It is `optional`, and the PIN path ends on its own
  `pam_permit`: if the hook fails, a right PIN still unlocks (tested).

## What the installer guarantees

- It shows the exact diff of `/etc/pam.d` before changing anything; `--dry-run` stops there.
- Before writing, it replays 11 scenarios on copies of **this machine's** stacks with the real PAM modules, as your
  user, without root, and aborts if one fails. The scenarios: right PIN, password (with a single prompt), wrong code
  counted, fingerprint clears the counter, PIN still works after 4 failures, 5 failures lock the PIN, password after
  the lockout, PIN after the unlock, PIN with a failing reset hook, another user's PIN refused, password of a user
  without a PIN. These scenarios swap `pam_unix` for `pam_pwdfile` (a throwaway account in a private directory, since
  the real `pam_unix` needs root and a real shadow file); the real `pam_unix` is exercised by the end-to-end container
  test in CI, not by the scenarios on your machine.
- The root step refuses if any of the stacks changed between the preview and the write (SHA-256 comparison), backs up
  `/etc/pam.d`, writes each file atomically (temporary file and rename), then runs `verify`; if that fails, it puts
  the two stacks back from the backup. A failure while writing the second stack also puts the first one back.
- The root step does not run code you can still edit: the installer copies the tool to a root-owned directory under
  `/run` with root's `cp`, checks that the copy is byte for byte the tree the preview and the scenarios ran from, and
  runs that copy.
- The PIN is read from the terminal without echo, hashed by `mkpasswd` reading standard input, and passed to the root
  step on standard input: it never appears on a command line, in a log or on disk in clear.
- `uninstall` removes exactly the marked lines (giving back the stock files byte for byte) and the files it created,
  by exact path.
- The one-line installer only runs a release whose SHA-256 is pinned in `install.sh`.

## Not covered

- An attacker with root, with physical access to an unencrypted disk, or with a hardware keylogger.
- Someone watching you type the PIN. A short PIN is easier to read over a shoulder than a long password.
- Screen lockers other than GNOME's (they do not use GDM's stacks; the PIN does nothing there).
- Bugs in GDM, GNOME Shell, Linux-PAM or `pam_pwdfile` themselves: report those upstream.
