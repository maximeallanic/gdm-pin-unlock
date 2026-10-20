## What and why

<!-- What does this change, and what problem does it solve? -->

Fixes #

## How I checked it

<!-- Commands you ran, distribution and version. Never paste a PIN file or a real hash. -->

## Checklist

- [ ] `tests/run.sh` passes and `shellcheck` is clean
- [ ] A change to the PAM lines comes with a scenario that fails without it (and a mutation if relevant)
- [ ] Every promise in SECURITY.md still holds; docs/security.md and docs/how-it-works.md match the change
- [ ] Code, comments and messages are in English; no language or locale is assumed
- [ ] No source file over 500 lines
- [ ] I fixed the cause, not the symptom (no swallowed errors, no special cases)
- [ ] The PR title is a Conventional Commit
