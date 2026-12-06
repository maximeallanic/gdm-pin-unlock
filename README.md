# gdm-pin-unlock

[![CI](https://github.com/maximeallanic/gdm-pin-unlock/actions/workflows/ci.yml/badge.svg)](https://github.com/maximeallanic/gdm-pin-unlock/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

English | [Français](README.fr.md)

> **Beta: tested on one machine only.** This tool edits the PAM stacks of your login screen. It has been run on a
> single Debian testing laptop; other systems are covered by tests in containers, not by real desktops. Run
> `--dry-run` first, and keep a text console (**Ctrl+Alt+F3**) logged in as root or with `sudo` while you try it, so
> that you can roll back. A PIN is weaker than a password and is not hardware-bound: read the
> [security model](docs/security.md) before you install.

**A PIN for the GNOME lock screen and the GDM login screen, on Debian and Ubuntu.** Type a short numeric code
instead of your password to get back to your desktop. Five wrong codes in a row switch the PIN off until you unlock
once with your password or fingerprint. The password and the fingerprint keep working the whole time, and nothing
outside GDM changes: `sudo`, the text consoles and SSH still want your password.

```sh
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash -s -- --dry-run
```

**This line refuses to run until v0.1.0 is published.** The one-line installer only runs a release whose SHA-256 is
written in `install.sh`, and none is pinned yet. Until then, use a checkout:

```sh
git clone https://github.com/maximeallanic/gdm-pin-unlock.git && cd gdm-pin-unlock && ./install.sh --dry-run
```

`--dry-run` changes nothing. It checks the system, prints the exact change to `/etc/pam.d`, and replays 11 login
scenarios on copies of your own PAM stacks. Here is what it printed in a Debian testing container with the stock GDM
stacks:

<p align="center">
  <img src="docs/assets/dry-run.svg" width="900"
       alt="Output of ./install.sh --dry-run. Checking this system: distribution debian, PIN for alice, GDM stacks are
            Debian's/Ubuntu's and common-auth holds nothing a PIN must not skip. Then the exact diff of
            /etc/pam.d/gdm-password and /etc/pam.d/gdm-fingerprint, the list of new root-owned files, and the
            scenario harness: 11 scenarios from 'right PIN unlocks' to 'a user without a PIN still unlocks with the
            password', all ok. Last line: Dry run: nothing was changed.">
</p>

*Last frame of the recording [docs/assets/dry-run.cast](docs/assets/dry-run.cast) (play it with `asciinema play`),
rendered with svg-term-cli.*

If the diff and the scenarios look right, run the same command without `--dry-run`. It asks for the PIN twice, then
for `sudo` once.

## What it protects, what it doesn't

A PIN is shorter than a password. Read this table before you install; the full threat model is in
[docs/security.md](docs/security.md).

| | |
|---|---|
| **A PIN only opens the two GDM screens** | The GNOME lock screen and the GDM login screen. `sudo`, polkit prompts, `su`, text consoles, SSH and password changes still want the password. |
| **4 guesses per visit, then the PIN is off** | Five failures in a row disable the PIN with no timer, and the block survives a reboot. Any successful unlock clears the count, so someone who can come back between your unlocks gets 4 tries each time. Against a random 6-digit PIN, that is 1 chance in 250,000 per visit. |
| **The counter cannot lock you out** | It has its own folder and only switches the PIN off. Your password is never locked by it. |
| **The keyring is not unlocked by a PIN** | After a reboot, a PIN login leaves the GNOME keyring locked (it is encrypted with your password): GNOME asks for the password the first time an app needs a saved secret. Use the password once after boot and the PIN on the lock screen. |
| **An offline attack beats any PIN** | The yescrypt hash file is readable by root only. Anyone who can read it (root, or someone holding an unencrypted disk) can try every 6-digit PIN in about 28 CPU core-hours. Use full-disk encryption, and do not reuse your bank card PIN. Windows and ChromeOS keep their PINs behind a TPM or a security chip; GDM has nothing comparable today. |
| **Remote Login is refused** | If GNOME Remote Desktop serves the login screen over RDP, the PIN would work over the network, so the installer refuses unless you pass `--allow-remote-login`. |
| **Not hardware-bound** | There is no TPM or security chip behind this PIN: the hash is a root-only file, and the 4-guess limit is enforced by software on the machine. Anyone who can run code as root, or read the disk, is not stopped. |
| **Not covered** | Someone watching you type, a hardware keylogger, screen lockers other than GNOME's. |

## Why this one

GNOME has no PIN of its own: requests are open on [gnome-shell](https://gitlab.gnome.org/GNOME/gnome-shell/-/issues/2505)
and [GDM](https://gitlab.gnome.org/GNOME/gdm/-/issues/759). The usual forum answer is to add `pam_pwdfile` by hand.
That recipe goes wrong in known ways: a hash that is fast to crack (the one circulating
[uses MD5](https://discuss.cachyos.org/t/trying-to-add-a-pin-code-using-pam-pwdfile/20072)), no limit on attempts,
a PIN that works at login but not on the lock screen, and an `/etc/pam.d` edit that leaves you unable to log in.
This tool does the same job with a few rules:

- **You see the change before it is made.** The exact PAM diff, then 11 scenarios replayed with the real PAM modules
  on copies of *your* stacks, as your user, without root: right PIN, password with a single prompt, lockout,
  recovery, another user's PIN refused. One failure and nothing is written. The harness swaps `pam_unix` for
  `pam_pwdfile` (the real one needs root); the real `pam_unix` is exercised by the end-to-end test in containers
  (Debian 12, 13, testing, Ubuntu 22.04, 24.04) that CI runs.
- **A guard keeps the PIN honest.** If a later package changes `common-auth` (a second factor, say), an apt hook and
  a systemd path unit notice, and take the PIN out of the GDM stacks until you reinstall it.
- **Only stock Debian modules.** `pam_pwdfile` (a 250-line module, reviewed for this project), `pam_faillock` and
  `pam_exec` from Linux-PAM. No PAM module built from source.
- **It refuses what it cannot make safe.** A right PIN skips the rest of the GDM stack. So if `common-auth` holds a
  second factor, a system lockout, network accounts or storage unlocked by the password, the installer stops and
  says why ([details](docs/security.md#what-a-right-pin-skips-and-why-the-installer-refuses-some-systems)).
- **Every change can be undone.** A backup of `/etc/pam.d`, atomic writes, an automatic restore if the check after
  the write fails, and an `uninstall` that gives back the stock stacks byte for byte.

## How the install keeps you able to log in

1. Checks the distribution, your account, the two GDM stacks, `common-auth` and GNOME Remote Login.
2. Offers to install `libpam-pwdfile` and `whois` (for `mkpasswd`) with `apt-get`.
3. Prints the exact diff of `/etc/pam.d/gdm-password` and `/etc/pam.d/gdm-fingerprint`.
4. Replays the 11 scenarios on copies of your stacks. Any failure stops the install.
5. Asks for the PIN twice: 6 digits or more by default, `--min-length 4` allows 4. ASCII digits `0`-`9` only, which
   every keyboard layout can type; PINs in other numeral systems are refused.
6. With `sudo`: refuses if a stack changed since the preview, backs up `/etc/pam.d`, writes the files, runs
   `verify`, puts the stacks back if that fails, and prints a one-command rollback.

Options: `--dry-run`, `--user NAME`, `--min-length N`, `--allow-remote-login`, `--yes`. See `./install.sh --help`.

## Use

```sh
gdm-pin-unlock verify                 # is everything as the install left it?
sudo gdm-pin-unlock set-pin           # change your PIN (--user NAME for someone else)
sudo gdm-pin-unlock remove-pin        # remove your PIN, keep the setup for other users
sudo gdm-pin-unlock uninstall         # back to the distribution's stacks, byte for byte (--dry-run to preview)
gdm-pin-unlock test                   # replay the scenarios on copies of /etc/pam.d, without root
```

## Supported distributions

The installer decides from what it reads on your machine; this table says where that has been checked.

| Distribution | Status |
|---|---|
| Debian 12, 13 and testing | Supported, end-to-end test in CI |
| Ubuntu 22.04 and 24.04 LTS | Supported, end-to-end test in CI (`libpam-pwdfile` is in universe) |
| Derivatives with GDM and the stock stacks (Zorin OS, Pop!_OS with GNOME...) | Accepted when the checks pass; not tested |
| Linux Mint and other derivatives without GDM | Refused: no `gdm-password` stack |
| Fedora, RHEL and rebuilds | Refused: `pam_pwdfile` is not packaged |
| Arch Linux | Refused: its GDM stack shares the system lockout, which a PIN would bypass |

The CI test puts the stock `gdm3` stacks in a container, without GDM itself; on a desktop, the scenarios run on your
own stacks before anything is written. Reasons and details: [docs/distributions.md](docs/distributions.md).

## If something goes wrong

The tool only changes GDM's two services, so a text console still takes your password: press **Ctrl+Alt+F3**, log in,
run `sudo gdm-pin-unlock uninstall` (or the rollback command the install printed), then go back with **Ctrl+Alt+F1**.
A PIN that stopped working, a package update, a live USB rescue: [docs/recovery.md](docs/recovery.md).

## FAQ

**Why does GNOME ask for my password after I logged in with the PIN?** The keyring is encrypted with your password,
and a PIN cannot open it. Log in with the password after boot; the PIN is for the lock screen. Do not set an empty
keyring password to avoid the prompt: that stores every saved secret unencrypted.

**Can I use the PIN for `sudo`?** No, on purpose. Only the two GDM services are changed.

**What happens after 5 wrong codes?** The PIN stops working, with no timer and across reboots, until you unlock
once with your password or fingerprint. Wrong passwords typed in the GDM field count too, since they pass through
the PIN check first. Your password is never locked by this counter.

**Is a 4-digit PIN allowed?** With `--min-length 4`. A random 4-digit PIN gives a visitor 1 chance in 2,500 per
visit, and offline every 4-digit PIN can be tried in about 17 CPU core-minutes. The installer refuses a repeated
digit and runs like `123456`; it cannot know which dates matter to you, so pick digits with no meaning.

**Does it work with KDE, SDDM, LightDM or another screen locker?** No. Only GDM and the GNOME lock screen, which goes
through GDM's `gdm-password` service.

**Does it work with fingerprint login?** Yes. A fingerprint unlock also clears the PIN counter.

**Will a system update break it?** An update that replaces `/etc/pam.d/gdm-password` or changes `common-auth` can
remove the PIN or make it unsafe. `gdm-pin-unlock verify` detects both; see
[docs/recovery.md](docs/recovery.md#the-pin-stopped-working).

**Are there other ways to get a PIN?** [ZorinPin](https://github.com/Hersenpap206/ZorinPin) (Zorin OS, Ubuntu,
Debian) ships its own PAM module and a settings window, and blocks the PIN for 300 seconds by default after 5
failures. [fedora-gdm-pin-login](https://github.com/Abrenner-1/fedora-gdm-pin-login) does it on Fedora with
`pam_userdb`. [pam_pinlock](https://github.com/saltnpepper97/pam_pinlock) targets hyprlock, KDE, SDDM, `sudo` and
polkit. This one uses only stock Debian modules, keeps the PIN blocked until a password or fingerprint unlock, and
shows you the PAM diff and the scenario results before writing anything.

## Documentation

- [How it works](docs/how-it-works.md): the PAM lines one by one, the files, the scenario harness.
- [Security model](docs/security.md): what a PIN costs, what the tool guarantees, what it does not cover.
- [Distributions](docs/distributions.md): what is supported, what is refused and why.
- [Rollback and recovery](docs/recovery.md): undo, a locked-out PIN, a package update, getting back in from a
  console.

## Contributing

The most useful thing right now is a report from a real desktop: run the dry run, then the install, and
[open an issue](https://github.com/maximeallanic/gdm-pin-unlock/issues) with your distribution and the output of
`gdm-pin-unlock verify`. Never paste the content of the PIN file. Bug reports, tests on other systems and fixes are
welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE) © 2026 Maxime Allanic. Third-party material (test fixtures copied from Debian and Ubuntu packages) is
listed in [NOTICE.md](NOTICE.md). Independent project, not part of GDM or the GNOME project.
