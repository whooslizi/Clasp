# Clasp: developer and agent notes

Clasp is a KOReader plugin that puts a PIN lock screen over KOReader. User-facing behavior is described in `docs.md`; this file covers how the code is built and the rules for working on it.

## Architecture

```
clasp.koplugin/
  _meta.lua        plugin metadata (name "clasp", fullname "Clasp")
  main.lua         plugin entry: menu, lock triggers, settings I/O, fail-open wrapper
  lockscreen.lua   full-screen lock widget: dots, keypad, consumes all input
  pinstore.lua     salt + SHA-256 hashing and PIN verification
  matcher.lua      pure Lua: exact and substring (Lockgate) matching on hashes
  confirm.lua      pure Lua: input buffer and confirm-mode decisions
spec/              unit tests for the pure modules
```

`matcher.lua` and `confirm.lua` must not require any KOReader module, so they can be tested with plain Lua.

## Releases

`.github/workflows/release.yml` runs on every push to `eoleun`. It reads `version` from `clasp.koplugin/_meta.lua`, zips `clasp.koplugin/` and publishes a GitHub release tagged `v<version>`. If that tag already has a release, it does nothing. To ship, bump `version` in `_meta.lua`.

## Agent rules

These are standing instructions for anyone (human or agent) working in this repo.

1. No emoji anywhere: code, comments, UI strings, commit messages, docs.
2. Never run `git push`. Never add or change remotes. Never force anything. Do not rename the repo.
3. Small, focused commits: one logical change each, Conventional Commits prefix plus imperative mood (`feat: add PIN matcher module`, `fix: ...`, `docs: ...`, `test: ...`). No "WIP", no "misc fixes", no giant commits.
4. Plan before coding: read the repo, propose the file changes and commit list, and wait for approval.
5. Stop after each agreed milestone, show `git log --oneline` and a short summary, and wait.
6. Do not guess KOReader APIs. Check the KOReader source (github.com/koreader/koreader, `frontend/` and `plugins/`) and cite the file you based a call on.
7. Do not assume the Kindle model. Use KOReader's device abstraction (`Device:...`), never model-specific paths or behavior.
8. No filler: no placeholder features, no dead code, no "TODO: implement later" in committed code.
9. User-facing strings say "Clasp", never "screenlock".
10. `AGENTS.md` contains only the text `CLAUDE.md`, pointing agents here. Do not copy this file into it.
