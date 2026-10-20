# GitHub metadata, name check

Prepared for the owner before publication. Nothing here has been applied to GitHub; the repository name, the
command, the paths and the PAM marker are unchanged. Research date: 2026-10-20.

## Pitch line

> A PIN for the GNOME lock screen. Five wrong codes switch it off.

French: « Un code PIN pour l'écran de verrouillage GNOME. Cinq codes faux le coupent. »

Longer, where there is room for a second sentence: "Password once after boot, PIN on the lock screen. You see the
exact PAM diff and 11 login scenarios replayed on your own stacks before anything is written."

## Description (About, 350 characters max)

> PIN for the GDM login screen and the GNOME lock screen on Debian and Ubuntu. Stock modules only: pam_pwdfile with
> a yescrypt hash and its own pam_faillock counter; 5 failures switch the PIN off, the password still works. Shows
> the exact PAM diff and replays 11 login scenarios on copies of your stacks before writing. sudo and SSH unchanged.

341 characters. Website field: leave empty, or point it to the README's "What it protects, what it doesn't"
section once the repository is public.

## Topics (12)

`gnome`, `gdm`, `lock-screen`, `screen-lock`, `pin`, `pam`, `linux-pam`, `authentication`, `debian`, `ubuntu`,
`linux`, `yescrypt`

Why these: `gnome`, `gdm`, `lock-screen`, `screen-lock` and `pin` are what people type when they look for this;
`pam`, `linux-pam` and `authentication` are where PAM tools are browsed; `debian` and `ubuntu` are the only supported
systems; `yescrypt` says how the PIN is stored. Left out: `windows-hello` (another vendor's product name, and this is
not TPM-backed), `tpm` (not used), `fingerprint` (it keeps fingerprint login working but adds nothing to it),
`security` (too broad, and a topic reads as a claim), `fedora` and `arch` (refused), `gnome-shell` (on GitHub it
mostly tags Shell extensions; this is not one).

## Social preview

Upload [social-preview.png](social-preview.png) (1280×640) in **Settings > General > Social preview**. It shows the
headline, the lockout rule, three facts (the PAM diff is shown first, Debian and Ubuntu, `sudo` keeps the password)
and a drawn lock-screen card with a PIN field captioned "Password after boot, PIN after that", so the keyring
limit is visible even in a link card. The card is a drawing, not a screenshot of GDM. At 320 px wide the headline,
the lockout line and the card stay readable; the chips are small but legible.

Regenerate the PNG from its source:

```sh
rsvg-convert -w 1280 -h 640 docs/marketing/social-preview.svg -o docs/marketing/social-preview.png
```

## The README image

`docs/assets/dry-run.svg` is the last frame of the real recording `docs/assets/dry-run.cast`, rendered with
[svg-term-cli](https://github.com/marionebl/svg-term-cli) 2.1.1 from npm, in a scratch folder. The tool has not had a
release since 2018, but it is deterministic and was enough for one still frame; `agg` (the asciinema project's GIF
renderer) is maintained but is not packaged for apt, pip or npm. Rendered at 140 columns instead of the recording's
110, so the long PAM lines do not wrap, and without window decorations:

```sh
s=~/.cache/claude-scratch/gdm-pin-svg && mkdir -p "$s" && (cd "$s" && npm init -y >/dev/null && npm i svg-term-cli@2.1.1)
"$s/node_modules/.bin/svg-term" --in docs/assets/dry-run.cast --at 27500 --height 57 --width 140 --no-cursor \
    --padding 18 --out docs/assets/dry-run.svg
rm -r ~/.cache/claude-scratch/gdm-pin-svg
```

If the recording is redone, update `--at` (a little past the last event's timestamp) and `--height` (the number of
output lines).

## Name check

**Recommendation: keep `gdm-pin-unlock`.** It says what it does and where, in the words people search for. The name
is also the command, the folders (`/etc/security/gdm-pin-unlock`, `/var/lib/gdm-pin-unlock`,
`/usr/local/lib/gdm-pin-unlock`), the reset hook, and the `# gdm-pin-unlock` marker that `uninstall` and `verify`
look for in `/etc/pam.d`. Renaming after anyone has installed it would leave marked lines that the new name does not
recognise; renaming before release is possible but touches all of the above.

What a search found on 2026-10-20:

- **No exact match** on GitHub, PyPI, npm, the AUR, sources.debian.org or extensions.gnome.org.
- **Close names**:
  - [fedora-gdm-pin-login](https://github.com/Abrenner-1/fedora-gdm-pin-login) (0 stars, July 2026): the same
    feature on Fedora, with `pam_userdb`. Closest name; different distributions, so the two read as siblings rather
    than duplicates.
  - "gdm-pin" and "pam_pin": abandoned earlier work, mentioned in [GDM issue #759](https://gitlab.gnome.org/GNOME/gdm/-/issues/759).
    Not a live project.
  - [ZorinPin](https://github.com/Hersenpap206/ZorinPin) (2 stars, July 2026): the closest competitor in function
    (GDM and lock screen on Zorin, Ubuntu, Debian); no name overlap.
  - `pam-pin` is used by three small modules; [pam_pinlock](https://github.com/saltnpepper97/pam_pinlock) (21 stars)
    and [pinpam](https://github.com/RazeLighter777/pinpam) (27 stars, TPM2-backed) are PIN modules for other
    targets.
- **"pin-unlock" on GitHub** mostly names Android PIN brute-force tools. Search results for the bare phrase will mix
  them in; the "gdm-" prefix and the description keep this one apart.
- **The "GDM" prefix.** The [GNOME trademark guidelines](https://foundation.gnome.org/trademark-guidelines/) cover
  "GNOME" and do not list GDM. They allow factual compatibility statements ("You may make fair use of GNOME word
  marks to make true factual statements about GNOME, or to truthfully communicate that your product or service is
  compatible with, designed for use with, or was designed using, GNOME.") and forbid implying endorsement. The name
  does not contain "GNOME". The [GNOME HIG on app naming](https://developer.gnome.org/hig/guidelines/app-naming.html)
  advises against "Using trademarks or names of other projects", which applies to apps more than to a PAM add-on
  named after the service it changes, but it is a reason to say plainly that this is not part of GDM. Suggested line
  (now in both READMEs' License section):

  > Independent project, not part of GDM or the GNOME project.

  This is not a legal clearance.

### Alternatives considered, not recommended

Checked on GitHub and the AUR on 2026-10-20; not trademark clearance.

| Name | For | Against |
|---|---|---|
| `gnome-pin` | Short, says GNOME | Puts the GNOME mark in a product name, which the trademark guidelines ask permission for |
| `gdm-pin` | Shorter | Echoes the abandoned earlier work of the same name |
| `pin-for-gdm` | Reads as a compatibility statement | Longer, less searchable, and still a rename of every path and the PAM marker |
| `lockpin` | Short, friendly | Says nothing about GNOME or Linux; not checked beyond GitHub |
