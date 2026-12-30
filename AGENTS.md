# Reborn Tools: guide for agents and developers

The one guide for this repo; `CLAUDE.md` only imports it. README says what the mods do. `docs/roadmap.md` holds what's approved and next, and ideas awaiting MacLeod (craft:roadmap).

MacLeod owns the project. Their standards are those in macbrack/rejuvenation-plus's AGENTS.md ("How to work here"):
long-term solutions, reproduce bugs with a failing test, never break what works, docs in the same change, an
independent check before delivery. Merge your own PR once CI is green and it passed the check.

## Layout
- `patch/`: exactly what goes in the game folder. `Mods/zzzz_0_reborn_tools.rb` holds what the mods share
  (`RebornHook`, the one way to wrap a game method; `RebornPokegear`, the one way to add a Pokégear button, which
  also lays the whole Pokégear out in two columns; `RebornSettings`, the one way a mod offers a setting, shown on the
  title screen's Reborn Tools Settings, and kept within a draft's limits (`RebornDraft.limits`, from the connector's
  `DraftLimits`) while its save is played: mods read `value`/`on?`, never the file; and `RebornTools`, the optional
  updater); each other file is one feature that a player can delete. A setting's name (its tag) is also how the
  draft bot's `/fairplay tools:` names it (poke-drafter's `datasets/reborn/dataset.yaml`, `signed_patches:
  reborn-tools: settings:`): never rename one, never change a setting's `worths` (the dataset's `levels` give the
  same numbers), and list a new one there.
- `tools/build.rb`: stamps the version and file list into the core; writes the zip and the update packages: the
  signed one the updater installs, and the unsigned one 1.0.x's updater reads (`tests/support/updater_1_0.rb`), which
  every release keeps publishing so those installs reach a signed version.
- `tools/unlocks.rb`: builds the Guide screen's lists (the mod's first name, Unlocks, stays in its file names and setting) (`patch/Data/badge_unlocks.rb`, never edited by hand) from the
  guide sheets in `data/unlocks/` (not shipped; its README names them), BIGJRA's walkthrough and the game folder with
  AllGen. It fails on any contradiction between a sheet and the game; fix the export or `data/unlocks/names.csv`, `story.csv`, `quests.csv`, `services.csv`,
  `place_names.csv`, `places.csv`, `item_places.csv`, never the output.

## Rules
1. **F12 reruns every script in the same Ruby.** Never `prepend` or alias by hand: use `RebornHook.around`. The Candy
   Multiplier keeps its own alias hook, on purpose (it works alone). `tests/test_reset.rb` covers this.
2. **Never rename a file in `patch/`** without removing the old one in the updater: players would load both.
3. **Updating is never enforced** (MacLeod's rule): nothing may block play on an old version.
4. **Never raise in hot paths**; players may keep `$DEBUG` on. Network code runs on background threads and catches
   everything, since an exception escaping a thread stops the game.
5. The updater installs only a package signed by the release workflow (`UPDATE_SIGNING_KEY`, a repository secret;
   its public half is `KEY_N` in the core), and writes only the pack's own files: one this install shipped or one new
   to the game folder, never the draft connector's. The repository stays public: the games and the draft bot read its
   releases without a token, and the bot approves each signed release for fair play by itself.
6. Check method names against the game's `Scripts/` and `patch/Mods/` (AllGen replaces whole files there).
7. A PR that changes `patch/` or `tools/build.rb` adds a `changes/` fragment; never edit versions.
