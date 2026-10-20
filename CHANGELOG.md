# Changelog

All notable changes are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses [Semantic Versioning](https://semver.org/).

## 0.1.0

First public version.

- PIN for the GDM login screen and the GNOME lock screen on Debian and Ubuntu, checked by `pam_pwdfile` against a
  yescrypt hash, with its own `pam_faillock` counter: 5 consecutive failures disable the PIN until an unlock with the
  password or the fingerprint. The password and the fingerprint keep working.
- Installer: distribution and stack checks with refusals and reasons, exact PAM diff, 11 scenarios replayed on
  copies of the machine's stacks without root before anything is written, PIN typed twice, one `sudo` step with a
  backup of `/etc/pam.d`, atomic writes, verification and automatic restore of the stacks on failure.
- Commands `verify`, `set-pin`, `remove-pin`, `uninstall` (byte-for-byte return to the distribution's stacks) and
  `test`.
- One-line install of a release pinned by its SHA-256.
- Tested end to end on Debian 12, 13 and testing, Ubuntu 22.04 and 24.04. Fedora and Arch Linux are refused.
