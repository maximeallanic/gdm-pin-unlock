# gdm-pin-unlock

A PIN for the GNOME lock screen and the GDM login screen, on Debian and Ubuntu.

Type a short numeric PIN instead of your password to unlock your session. After 5 wrong attempts in a row the PIN
stops working until you unlock once with your password or fingerprint. Your password and fingerprint keep working
the whole time, and nothing outside GDM changes: `sudo`, the text consoles and SSH still want your password.

[Français](README.fr.md)

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash -s -- --dry-run
curl -fsSL https://raw.githubusercontent.com/maximeallanic/gdm-pin-unlock/main/install.sh | bash
```

The first line changes nothing: it shows the checks, the exact change to `/etc/pam.d` and the result of the test
scenarios on your machine ([recording of a dry run](docs/assets/dry-run.cast), made in a Debian testing container with
the stock GDM stacks; play it with `asciinema play`). The second one installs. Run it as your normal user; it asks for `sudo` once, at the end.

The one-line installer downloads a release whose SHA-256 is written in `install.sh` and refuses anything else. From a
checkout, `./install.sh` does the same with the files in front of you.

What the install does, in order:

1. Checks the distribution, your account, the two GDM stacks, `common-auth` and GNOME Remote Login, and refuses
   anything it cannot make safe ([why](docs/security.md#what-a-right-pin-skips-and-why-the-installer-refuses-some-systems)).
2. Offers to install `libpam-pwdfile` and `whois` (for `mkpasswd`) with `apt-get`.
3. Prints the exact diff of `/etc/pam.d/gdm-password` and `/etc/pam.d/gdm-fingerprint`.
4. Replays 11 scenarios (right PIN, password, wrong codes, lockout, recovery, other users...) on **copies of your
   own stacks** with the real PAM modules, as your user, without root. Any failure stops the install.
5. Asks for the PIN twice (6 digits or more by default; `--min-length 4` allows 4).
6. With `sudo`: backs up `/etc/pam.d`, writes the files, checks the result, and prints a one-command rollback.

Options: `--dry-run`, `--user NAME`, `--min-length N`, `--allow-remote-login`, `--yes`. See `./install.sh --help`.

## Use

```sh
gdm-pin-unlock verify                 # is everything as the install left it?
sudo gdm-pin-unlock set-pin           # change your PIN (--user NAME for someone else)
sudo gdm-pin-unlock remove-pin        # remove your PIN, keep the setup for other users
sudo gdm-pin-unlock uninstall         # back to the distribution's stacks, byte for byte (--dry-run to preview)
gdm-pin-unlock test                   # replay the scenarios on copies of /etc/pam.d, without root
```

## Know before you install

- **The keyring.** A PIN login after a reboot does not unlock the GNOME keyring (it is encrypted with your
  password), so GNOME asks for the password the first time an app needs a saved secret. Use the password once after
  boot and the PIN on the lock screen. [Details](docs/security.md#the-pin-and-the-gnome-keyring).
- **A PIN is short.** At the screen, the lockout leaves an attacker 4 guesses between two of your unlocks. Offline,
  anyone who can read the root-only hash file can find a 6-digit PIN in about a day of CPU time: use full-disk
  encryption and do not reuse your bank card PIN. [Threat model](docs/security.md).
- **Digits only**, ASCII `0`-`9`, which every keyboard layout can type; PINs in other numeral systems are refused.

## Supported systems

Debian 12, 13 and testing, Ubuntu 22.04 and 24.04 (tested end to end in CI), and derivatives whose GDM stacks are
the stock ones. Fedora and Arch Linux are refused, with the reason printed: Fedora does not package `pam_pwdfile`,
and Arch's GDM stack shares the system lockout, so a PIN there would bypass it. See
[docs/distributions.md](docs/distributions.md).

## Documentation

- [How it works](docs/how-it-works.md): the PAM lines one by one, the files, the scenario harness.
- [Security model](docs/security.md): what a PIN costs, what the tool guarantees, what it does not cover.
- [Distributions](docs/distributions.md): what is supported, what is refused and why.
- [Rollback and recovery](docs/recovery.md): undo, a locked-out PIN, a package update, getting back in from a
  console.

## Contributing

Bug reports, tests on other systems and fixes are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Security issues go
through private reporting, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). Third-party material (test fixtures copied from Debian and Ubuntu packages) is listed in
[NOTICE.md](NOTICE.md).
