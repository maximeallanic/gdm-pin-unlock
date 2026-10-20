# Distributions

The install decides from what it reads on your machine, not from a version list: the GDM stacks must be exactly the
stock Debian/Ubuntu shape, `common-auth` must hold nothing a PIN must not skip, and the 11 scenarios must pass on
copies of your stacks. The table says where that has been checked.

| Distribution | Status | Checked |
|---|---|---|
| Debian 13 (trixie), Debian testing | Supported | end-to-end test in CI (install, real `pam_unix` password, lockout, uninstall) |
| Debian 12 (bookworm) | Supported | end-to-end test in CI (`libpam-pwdfile` 1.0, Linux-PAM 1.5.2) |
| Ubuntu 24.04 LTS | Supported | end-to-end test in CI (`libpam-pwdfile` is in **universe**) |
| Ubuntu 22.04 LTS | Supported | end-to-end test in CI (Linux-PAM 1.4.0) |
| Debian/Ubuntu derivatives with GDM (Zorin, Pop!_OS with GNOME, ...) | Accepted when the checks pass | not tested |
| Derivatives without GDM (Linux Mint uses LightDM) | Refused: no `gdm-password` | |
| Fedora, RHEL, CentOS Stream, Rocky, Alma | **Refused** | see below |
| Arch Linux and derivatives | **Refused** | see below |
| Anything else | Refused | |

The end-to-end test puts the stock `gdm3` stacks in a container (GDM itself is not installed there); on a real
desktop, the stacks are yours and the harness replays the scenarios on them before anything is written.

Requirements on supported systems: Linux-PAM 1.4 or later (`pam_faillock` with `conf=`, `pam_start_confdir()`),
libxcrypt with yescrypt (Debian 11 and later, Ubuntu 22.04 and later), GDM's stock stacks.

## Why Fedora is refused

- `pam_pwdfile` is not packaged in Fedora or EPEL (packages.fedoraproject.org has no match for "pwdfile" in any
  release, checked 2026-10). This tool does not build PAM modules from source: a self-built module in the login
  path is a module nobody updates.
- The stacks are different anyway: Fedora's `gdm-password` runs `pam_selinux_permit` and a `password-auth` substack
  managed by `authselect`, and files read by PAM modules need the right SELinux labels.

Supporting Fedora would mean either another PIN module that Fedora ships (none does the job today) or packaging
`pam_pwdfile` for Fedora first.

## Why Arch Linux is refused

`pam_pwdfile` is packaged (`libpam_pwdfile` 2.0 in `extra`), so the module is not the problem. The stacks are:

```
gdm-password:       auth include system-local-login
system-local-login: auth include system-login
system-login:       auth required pam_shells.so
                    auth requisite pam_nologin.so
                    auth include system-auth
system-auth:        auth required pam_faillock.so preauth          <- system lockout (deny = 3 by default)
                    -auth [success=2 default=ignore] pam_systemd_home.so
                    auth [success=1 default=bad] pam_unix.so try_first_pass nullok
                    auth [default=die] pam_faillock.so authfail
                    ...
```

A PIN placed in `gdm-password` before the `include` would skip `pam_shells`, `pam_nologin` and the system lockout
(after 3 wrong passwords, the PIN would still open the account). Placing it after those means editing
`system-login` or `system-auth`, which every login service on the system shares. Neither is acceptable for this
tool. A safe design for Arch would copy the system checks into `gdm-password` before the PIN; it needs its own
scenarios (including the system lockout) before it can be offered. Contributions welcome.

## openSUSE and others

Not examined. The install refuses any distribution it does not recognise as Debian or Ubuntu.
