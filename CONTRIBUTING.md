# Contributing

Thanks for helping. This is a small tool that edits PAM, so changes are judged first on whether they keep every
promise of [SECURITY.md](SECURITY.md).

## Ways to contribute

- **Report a bug** with the issue form: version, distribution, the output of `gdm-pin-unlock verify` and of the
  failing command. Never paste your PIN file.
- **Try it on another system** and say what happened, including `./install.sh --dry-run` on a distribution that is
  refused: the reasons it prints are what support for it would have to solve
  ([docs/distributions.md](docs/distributions.md)).
- **Improve the documentation or translate it.** A translation of the README is a new `README.<lang>.md` with the
  same structure, linked from the English one.
- **Fix something or add support for a system**, as described below.

## How to contribute code

1. **Discuss first** for anything beyond a small fix: open an issue describing the problem and the approach.
2. **Fork**, branch from `main` as `type/short-description` (`feat`, `fix`, `docs`, `refactor`, `test`, `ci`, `chore`).
3. **Keep the change focused** and add or update tests for the behaviour you changed. A change to the PAM lines needs
   a scenario that fails without it, and a mutation in `tests/test_scenarios.sh` if it adds a new way to get them
   wrong.
4. **Run the checks** below.
5. **Commit with [Conventional Commits](https://www.conventionalcommits.org/)** messages in English. The pull request
   title follows the same format (it becomes the squash-commit message).
6. **Open the pull request** against `main` and fill in the template.

By contributing you agree that your work is released under the repository licence (MIT). You are responsible for what
you submit, including anything produced with the help of a tool: read it, run it, and be able to explain it.

## Checks

```sh
shellcheck install.sh uninstall.sh verify.sh bin/gdm-pin-unlock lib/*.sh share/reset-counter scripts/*.sh tests/*.sh tests/e2e/*.sh
tests/run.sh                         # unit tests and the scenario harness; no root, writes only under ~/.cache
```

`tests/run.sh` needs `libpam-pwdfile`, `libpam-modules-bin`, `whois` and `python3` on a Debian or Ubuntu system. The
end-to-end test installs for real, as root, so it only runs in a throwaway container:

```sh
docker run --rm -v "$PWD:/src:ro" debian:testing bash /src/tests/e2e/container.sh
```

CI runs all three, the end-to-end test on Debian 12, 13 and testing and Ubuntu 22.04 and 24.04.

## Ground rules

- **English in the code**: identifiers, comments, messages. Tool output that is parsed is read with `LC_ALL=C`;
  nothing may assume the desktop language.
- **No source file over 500 lines.** Split along a real seam.
- **Fix causes, not symptoms.** No `|| true` that swallows an error, no retry that hides a failure, no special case to
  make one test pass.
- **Search before you build**: prefer a maintained PAM module or tool to a home-made one, and say why in the PR.
- **Never test on a live `/etc/pam.d`.** The harness works on copies (`gdm-pin-unlock test DIR`); the end-to-end test
  refuses to run outside a container.

## Layout

| Path | What |
|---|---|
| `install.sh`, `uninstall.sh`, `verify.sh` | Entry points; `install.sh` is also the one-line bootstrap. |
| `bin/gdm-pin-unlock` | The command, installed in `/usr/local/sbin`. |
| `lib/` | One concern per file: `common`, `pam-lines` (the lines, their insertion and removal), `preflight` (refusals), `pin`, `scenarios` + `pam_auth.py` (harness), `install`, `apply` (root step), `verify`, `uninstall`. |
| `share/` | Installed as is: the faillock configuration and the counter reset hook. |
| `tests/` | `run.sh` and its test files, `fixtures/` (stock stacks), `e2e/container.sh`. |
| `scripts/release.sh` | Builds the release tarball and pins its SHA-256 in `install.sh`. |

## Releases

`scripts/release.sh X.Y.Z` (with a `## X.Y.Z` section in `CHANGELOG.md`) sets the version, builds a reproducible
tarball, writes its SHA-256 into `install.sh` and commits. Tag `vX.Y.Z` and push: the release workflow rebuilds the
tarball from the tag, refuses to publish if it does not match the pin, and attaches it to the GitHub release.
