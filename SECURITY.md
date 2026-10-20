# Security policy

## Reporting a vulnerability

Please report security issues **privately** through GitHub: *Security* tab, *Report a vulnerability* (private
vulnerability reporting). Do not open a public issue. Include the version (`gdm-pin-unlock --version`), your
distribution, the content of `/etc/pam.d/gdm-password` if it matters, and what an attacker can do. Never send the
content of your PIN file. You will get an answer within a week; fixes are released as soon as they are verified.

## What is in scope

This tool edits PAM, the code that decides who may log in. The promises below are the ones to break; the reasoning
behind them is in [docs/security.md](docs/security.md).

- **The PIN only opens GDM.** It never works for `sudo`, polkit, `su`, the text consoles, SSH or any other PAM
  service, and never for an account it was not set for.
- **The lockout holds.** After 5 consecutive failed attempts in the GDM field, the PIN is refused until an unlock
  with the password or the fingerprint, whatever the time elapsed and across reboots.
- **The PIN never skips something it should not.** The install refuses systems where a right PIN would bypass a
  second factor, a system lockout, network accounts or encrypted storage, and `verify` repeats that check.
- **Nothing is written that was not shown and tested.** The root step refuses if a stack changed since the preview,
  writes atomically, and restores the stacks if verification fails.
- **The PIN never appears in clear** on a command line, in a log or on disk.
- **The one-line installer only runs a pinned release** (SHA-256 written in `install.sh`).
- **Uninstall restores the distribution's stacks byte for byte** and removes only the paths the install created.

Reports of a way to unlock with a wrong PIN, to keep guessing after the lockout, to use the PIN outside GDM, or to
make the installer write something it did not show are especially welcome.

## Out of scope

- What [docs/security.md](docs/security.md#not-covered) lists as not covered (root, an unencrypted stolen disk,
  someone watching you type).
- That a short PIN can be cracked offline from its hash: it is documented and the file is root-only.
- Vulnerabilities in GDM, GNOME Shell, Linux-PAM or `pam_pwdfile`: report them upstream, and tell us if this tool
  should refuse an affected version.

## Supported versions

Only the latest release.
