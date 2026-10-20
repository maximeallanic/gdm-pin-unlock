# Test fixtures

Stock PAM files, unmodified, used by the tests and by the CI end-to-end install:

- `debian/gdm-password`, `debian/gdm-fingerprint`: `debian/gdm3.gdm-*.pam` from the Debian gdm3 packaging
  (salsa.debian.org/gnome-team/gdm, identical on bookworm, trixie and `debian/latest` as of 2026-10).
- `ubuntu/gdm-*`: the same files from the `ubuntu/noble` branch (identical on `ubuntu/jammy` and `ubuntu/latest`).
- `debian/common-auth`, `ubuntu/common-auth`: `/etc/pam.d/common-auth` of the `debian:testing` and `ubuntu:24.04`
  container images (written by `pam-auth-update` with the `unix` profile only).
- `debian-fprintd/common-auth`: the same after `apt install libpam-fprintd` and `pam-auth-update --enable fprintd`.

The gdm3 packaging is GPL-2+; these configuration files are reproduced unchanged for testing.
