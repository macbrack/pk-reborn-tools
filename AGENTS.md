# Reborn Tools: guide for agents and developers

The one guide for this repo; `CLAUDE.md` only imports it. README says what the mods do.

MacLeod owns the project. Their standards are those in macbrack/rejuvenation-plus's AGENTS.md ("How to work here"):
long-term solutions, reproduce bugs with a failing test, never break what works, docs in the same change, an
independent check before delivery. Merge your own PR once CI is green and it passed the check.

## Layout
- `patch/`: exactly what goes in the game folder. `Mods/zzzz_0_reborn_tools.rb` holds what the mods share
  (`RebornHook`, the one way to wrap a game method, and `RebornTools`, the optional updater); each other file is one
  feature that a player can delete.
- `tools/build.rb`: stamps the version and file list into the core; writes the zip and the update package.

## Rules
1. **F12 reruns every script in the same Ruby.** Never `prepend` or alias by hand: use `RebornHook.around`. The Candy
   Multiplier keeps its own alias hook, on purpose (it works alone). `tests/test_reset.rb` covers this.
2. **Never rename a file in `patch/`** without removing the old one in the updater: players would load both.
3. **Updating is never enforced** (MacLeod's rule): nothing may block play on an old version.
4. **Never raise in hot paths**; players may keep `$DEBUG` on. Network code runs on background threads and catches
   everything, since an exception escaping a thread stops the game.
5. The updater trusts HTTPS to this repository's releases, so the repository must stay public.
6. Check method names against the game's `Scripts/` and `patch/Mods/` (AllGen replaces whole files there).
7. A PR that changes `patch/` or `tools/build.rb` adds a `changes/` fragment; never edit versions.
