# Rollback, recovery and troubleshooting

## Undo

```sh
sudo gdm-pin-unlock uninstall            # PIN lines out, files removed; --dry-run shows what it would do
```

Uninstall gives back the two GDM stacks byte for byte as they were before the install (it removes the lines marked
`# gdm-pin-unlock` and restores `auth required pam_fprintd.so`), then removes every file the install created. The
`/etc/pam.d` backups in `/var/backups/gdm-pin-unlock/` are kept; delete them by hand if you want.

The install also prints a one-command rollback with the exact backup it made, for example:

```sh
sudo cp -a /var/backups/gdm-pin-unlock/pam.d-20261020-101500/gdm-password \
           /var/backups/gdm-pin-unlock/pam.d-20261020-101500/gdm-fingerprint /etc/pam.d/
```

That puts the two stacks back without touching anything else; run `sudo gdm-pin-unlock uninstall` afterwards to
remove the remaining files.

## If you cannot log in at the GDM screen

The tool changes only GDM's two services. Text consoles, SSH and `sudo` use other stacks and keep working.

1. Press **Ctrl+Alt+F3** (F3 to F6 depending on the system), log in with your user name and **password**.
2. Run the rollback above (or `sudo gdm-pin-unlock uninstall`).
3. Go back to the graphical screen with **Ctrl+Alt+F1** or **Ctrl+Alt+F2**, or `sudo systemctl restart gdm`.

If even that fails, boot a live USB system, mount your root partition and copy the two files from
`/var/backups/gdm-pin-unlock/pam.d-<date>/` back into `etc/pam.d/` on it.

## The PIN stopped working

- **Five wrong attempts in a row** (wrong PIN or wrong password in the GDM field) disable the PIN until the next
  unlock with your password or fingerprint. That is the lockout working. `sudo gdm-pin-unlock verify` shows each
  user's counter.
- **A package update** may have changed `/etc/pam.d/gdm-password` or `common-auth`. Run `gdm-pin-unlock verify`: it
  compares the installed stacks with what the install writes, and repeats the `common-auth` checks. If `gdm3` shipped
  a new stack (`/etc/pam.d/gdm-password.dpkg-dist`), uninstall, accept the new file, and install again.
- **`libpam-pwdfile` was removed**: the PIN is ignored and the password works. Reinstall the package.

## Change or remove a PIN

```sh
sudo gdm-pin-unlock set-pin                  # your PIN (asked twice)
sudo gdm-pin-unlock set-pin --user alice     # another user's PIN
sudo gdm-pin-unlock remove-pin --user alice  # alice goes back to password and fingerprint only
```

## Check the installation

```sh
gdm-pin-unlock verify          # as yourself: stacks, files, modes
sudo gdm-pin-unlock verify     # as root: also the PIN file content and the failure counters
```

Every line is `OK`, `KO` (with what to do) or `INFO`. The exit status is non-zero if anything is `KO`.

## Report a problem

Open an issue with the output of `gdm-pin-unlock verify`, your distribution and version, and the output of the
install up to the failure. **Never paste the content of `/etc/security/gdm-pin-unlock/pin.passwd`**: the hash of a
short PIN can be cracked.
