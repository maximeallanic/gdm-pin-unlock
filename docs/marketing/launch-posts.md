# Launch posts

Fact sheets and outlines for the first announcement. Nothing has been posted. Every fact below is backed by the
README, `docs/security.md`, `docs/distributions.md`, the 0.1.0 changelog or a linked source; do not add numbers,
users or compatibility that the repository does not show.

**Read this first.** This kit was written with an AI assistant, and the project's commits carry an AI co-author.
Several venues care about both, so these are outlines to post **in your own words**, not text to paste. Hacker News
forbids generated or AI-edited text outright.

Placeholders: `[MOTIVATION]` is why you built it, in your words. `[AI USE]` is an honest sentence on how AI tools were
used (code, tests, docs, these posts). `[REPO]` is `https://github.com/maximeallanic/gdm-pin-unlock` once it is
public.

**Security is the product.** Every post must carry the limits, not only the features: the keyring stays locked after
a PIN login at boot, a PIN does not survive an offline attack on its hash (full-disk encryption is the answer), a
visitor gets 4 guesses between two of your unlocks, and the CI tests run in containers, not on a running GDM. A
security tool that hides its limits gets taken apart in the comments, and rightly.

## Before posting

- Publish v0.1.0: `scripts/release.sh 0.1.0` sets the version, builds the reproducible tarball, pins its SHA-256 in
  `install.sh` and commits; then tag `v0.1.0` and push the tag, and the release workflow rebuilds the tarball, checks
  it against the pin and publishes it. Until then the one-line install refuses, and every post must give the
  `git clone` path.
- Install from the public repository on a real Debian or Ubuntu desktop: dry run, install, lock the screen, unlock
  with the PIN, 5 wrong codes, unlock with the password, `verify`, `uninstall`. Readers will ask whether it ran
  outside a container.
- Upload `docs/marketing/social-preview.png` as the social preview and fill in the About box from
  [github-metadata.md](github-metadata.md).
- Turn on GitHub private vulnerability reporting: `SECURITY.md` sends reports there.
- One venue a day, and stay around for the comments.

## Venue rules (checked 2026-10-20)

| Venue | Rule, quoted from the source | What to do |
|---|---|---|
| Hacker News, Show HN | [Guidelines](https://news.ycombinator.com/newsguidelines.html): "Please don't put generated text in HN posts. Write your text yourself—HN is for sharing between humans." and "Don't post generated text or AI-edited text. HN is for conversation between humans." and "Don't solicit upvotes, comments, or submissions." [Show HN](https://news.ycombinator.com/showhn.html): "Show HN is for something you've made that other people can play with.", "The project should be non-trivial. Don't post quickly-generated one-offs; anybody can do that now.", "The project must be something you've worked on personally and which you're around to discuss.", "If your work isn't ready for users to try out, please don't do a Show HN." | Title as below; **write the first comment yourself** from the fact sheet. Post only once the one-line install works |
| r/gnome | Could not be read from here (Reddit refuses automated requests). GNOME Discourse says it copied r/gnome's policy (next row), so expect posts written entirely by an LLM, and posts announcing projects written entirely by an LLM, to be removed | Read the sidebar in a browser first; write the post yourself; disclose AI use |
| GNOME Discourse | [Emmanuele Bassi, 2026-07-01](https://discourse.gnome.org/t/llm-generated-projects-and-content-on-gnomes-discourse-instance/36006): the site adopts "the same policy for LLM generated projects and content as the r/gnome subreddit"; moderators remove "topics that are written entirely via LLM" and topics announcing projects "that are entirely written by an LLM". Also: "This community is primarily a space for authentic human-made content." | Same as r/gnome. If most of the code came from an AI, expect removal: decide before posting |
| r/linux, r/debian, r/Ubuntu | Not readable from here; no reliable second-hand copy of their rules was found | Read each sidebar in a browser before posting. Reddit's general norm: take part in the community, do not only post your own links |
| Ubuntu Discourse | Only the generic Discourse [FAQ](https://discourse.ubuntu.com/faq) was found: "Don't post spam or otherwise vandalize the forum." No AI posting policy found | Post in the category for community projects if there is one; say what it changes in `/etc/pam.d` up front |
| Debian forums | [Rules page](https://forums.debian.net/app.php/rules) did not load outside a browser. A search summary says the forum does not accept "non-human articulated posts" and allows AI as a tool only if stated; **unverified** | Read the rules in a browser. For context only, Debian's [2026 General Resolution on LLM usage](https://www.debian.org/vote/2026/vote_002) (option 5 won): "We enourage our contributors to disclose whether a contribution was made with AI assitance, but do not require them to do so." (typos in the original) |
| Mastodon / Fediverse | No network-wide rule; each instance has its own. Hashtags make posts findable | CamelCase hashtags for screen readers; alt text on the image |

Not recommended: r/privacy and r/netsec. A PIN is a convenience that trades some security for speed; posts there
invite a debate the README already settles, and the tool adds nothing to privacy.

## Fact sheet (for every venue)

Raw material. Each line is checked against the repository or a linked source.

- **What it is**: a Bash installer and command, MIT, version 0.1.0. Adds a numeric PIN to the GDM login screen and
  the GNOME lock screen (which goes through GDM's `gdm-password` service) on Debian and Ubuntu. Password and
  fingerprint keep working. `sudo`, polkit, `su`, text consoles and SSH are not changed.
- **How**: in `/etc/pam.d/gdm-password`, five marked lines before `@include common-auth` and one after; in
  `gdm-fingerprint`, one marked line, and `pam_fprintd` goes from `required` to `[success=ok default=die]`.
  `pam_pwdfile` checks the PIN against a yescrypt hash (`mkpasswd -R 7`, about 0.1 s and 64 MiB per try on one laptop
  core) in a root-only file. A separate `pam_faillock` counter with its own folder (`/var/lib/gdm-pin-unlock/tally`)
  counts failures; `pam_exec` runs a reset hook after a successful unlock. Stock Debian modules only.
- **Lockout**: 5 consecutive failures in the GDM field (wrong PIN or wrong password) disable the PIN; no timer
  (`unlock_time = never`), survives a reboot; lifted by a password or fingerprint unlock. Any success clears the count,
  so a visitor gets at most 4 guesses per visit: 1 in 250,000 against a random 6-digit PIN, 1 in 2,500 against a
  4-digit one. The account password is never locked by this counter.
- **Limits, say them up front**:
  - After a PIN login at boot the GNOME keyring stays locked (encrypted with the password). Intended use: password
    after boot, PIN on the lock screen.
  - Offline, anyone who can read the hash file tries every 6-digit PIN in about 28 core-hours, every 4-digit PIN in
    about 17 core-minutes. Only root can read it; full-disk encryption covers the stolen-laptop case. Windows and
    ChromeOS back their PINs with a TPM or a security chip; GDM has nothing comparable.
  - Refused: GNOME Remote Login enabled (the PIN would work over RDP) unless `--allow-remote-login`; a `common-auth`
    with a second factor, a system lockout, network accounts or password-unlocked storage (a right PIN skips
    `common-auth`); Fedora (no `pam_pwdfile` package); Arch (its GDM stack shares the system lockout).
  - Tested end to end in CI on Debian 12, 13, testing and Ubuntu 22.04, 24.04, with the stock `gdm3` stacks in a
    container, not a running GDM. **[Add here what you ran on a real desktop before posting.]**
- **Installer**: refuses what it cannot make safe and says why; prints the exact PAM diff; replays 11 scenarios
  (right PIN, password with one prompt, wrong code counted, fingerprint clears the counter, PIN works after 4
  failures, 5 failures lock it, password after lockout, PIN after unlock, failing reset hook, another user's PIN
  refused, user without a PIN) with the real PAM modules on copies of the machine's stacks, as the user, without
  root; asks for `sudo` once; backs up `/etc/pam.d`, writes atomically, runs `verify`, restores on failure.
  `uninstall` gives back the stock stacks byte for byte.
- **A detail PAM people will ask about**: `pam_pwdfile` treats an empty hash field as "no password" and lets any input
  in. The tool only writes lines matching a strict yescrypt pattern, and `verify` rejects any other line. Its upstream
  repository is archived since 2017; the Debian package is maintained by the upstream author.
- **Prior art**: requests open upstream ([gnome-shell #2505](https://gitlab.gnome.org/GNOME/gnome-shell/-/issues/2505),
  [GDM #759](https://gitlab.gnome.org/GNOME/gdm/-/issues/759)); the usual forum recipe hashes the PIN with MD5 and has
  no attempt limit ([CachyOS thread](https://discuss.cachyos.org/t/trying-to-add-a-pin-code-using-pam-pwdfile/20072)).
  Similar projects: [ZorinPin](https://github.com/Hersenpap206/ZorinPin) (own PAM module and GUI, 300-second block by
  default), [fedora-gdm-pin-login](https://github.com/Abrenner-1/fedora-gdm-pin-login) (Fedora, `pam_userdb`),
  [pam_pinlock](https://github.com/saltnpepper97/pam_pinlock) (hyprlock, KDE, SDDM, `sudo`). Name them fairly if
  asked; do not claim to be first.
- **What you want from readers**: reports from real desktops (Debian, Ubuntu, Zorin, Pop!_OS), review of the PAM
  lines, a safe design for Arch.

## Show HN

Post only once the one-line install works. Facts only; no adjectives about safety.

Title (64 characters, limit 80):

> Show HN: A PIN for the GNOME lock screen, using stock PAM modules

URL: `[REPO]`

First comment: **write it yourself**. A possible order:

1. [MOTIVATION], in two or three sentences.
2. What it changes: the five PAM lines, `pam_pwdfile` + yescrypt + a separate `pam_faillock` counter. Link
   `docs/how-it-works.md`.
3. The numbers: 4 guesses per visit, offline cost per PIN length, keyring stays locked after a boot PIN login.
4. Why it refuses things: a right PIN skips `common-auth`, so 2FA, system lockout, SSSD and `pam_systemd_home` are
   refused; Remote Login refused.
5. The dry run and the scenario harness on copies of the user's own stacks.
6. Limits plainly, including what was and was not run on a real desktop.
7. [AI USE]: HN readers will ask; say it before they do.

## r/gnome

Title (yours to reword):

> I wanted a PIN on the GNOME lock screen, so I made a small installer for one (Debian/Ubuntu, password still works)

Body outline:

- [MOTIVATION], and how the project was made: [AI USE]. r/gnome removes LLM-written posts and LLM-written projects.
- What it does in two lines; attach the social preview or a screenshot of the dry run.
- The keyring point in one line: password after boot, PIN on the lock screen.
- It is not an extension: it changes GDM's PAM service, so nothing to break at the next Shell release; it does
  nothing for other screen lockers.
- Install line (one-line once released, else clone); `--dry-run` first.
- Ask: "If you run it on Zorin or Pop!_OS, tell me whether the checks accept your stacks."

## GNOME Discourse

Same disclosure as r/gnome. Pick the category for community projects after browsing the site. A concrete question
works better than "what do you think", for example whether GDM would accept a PIN mode upstream that unlocks the
keyring (the [2012 design page](https://wiki.gnome.org/Design/OS/ScreenLock/PinAuthentication) proposed storing the
password encrypted under the PIN; the wiki is retired, so check the link first), or whether the
`pam_faillock` counter belongs in GDM's own stack.

## r/linux

Title:

> gdm-pin-unlock: a PIN for GDM and the GNOME lock screen that shows you the PAM diff before touching /etc/pam.d

- [MOTIVATION] in one or two sentences.
- The three ways the hand-made `pam_pwdfile` recipe goes wrong (MD5, no limit, broken login), one line each, and what
  this does instead.
- The limits table in short: keyring, offline cost, 4 guesses per visit.
- Install line, [AI USE].

## r/debian and r/Ubuntu

Short, practical posts: what it changes (two files in `/etc/pam.d`), what it installs (`libpam-pwdfile`, `whois`;
on Ubuntu `libpam-pwdfile` is in universe), how to undo it (`sudo gdm-pin-unlock uninstall`, or Ctrl+Alt+F3 if GDM
does not take the password), the keyring point, [AI USE]. Ask for reports from the release they run.

## Mastodon

Write it yourself; keep it under 500 characters (a link counts as 23). Ingredients:

- one sentence: a PIN for the GNOME lock screen on Debian and Ubuntu; password and fingerprint still work, `sudo`
  unchanged;
- one sentence: 5 wrong codes switch the PIN off until a password unlock; the installer shows the PAM diff and runs
  11 scenarios on your own stacks first;
- one limit: the keyring still wants the password once after boot;
- `[REPO]`; hashtags `#GNOME #Debian #Ubuntu #Linux`;
- `[AI USE]` in the post or a reply if your audience expects it.

Attach `docs/marketing/social-preview.png` with this alt text:

> Dark card with the headline "A PIN for the GNOME lock screen" and the line "5 wrong codes switch the PIN off". On
> the right, a drawn lock screen for the user alice with a six-dot PIN field and the caption "Password after boot,
> PIN after that". Below: PAM diff shown first, Debian + Ubuntu, sudo keeps the password.
