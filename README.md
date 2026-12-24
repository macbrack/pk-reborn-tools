# Reborn Tools

Small quality-of-life mods for Pokémon Reborn (Episode 19.5, with or without AllGen). No new Pokémon or items.

| Mod | What it does | File |
|---|---|---|
| Pokégear Healer | A **Heal Party** button in the Pokégear while you carry the Remote PC. It refuses wherever the Remote PC would, and needs no Cell Battery. | `zzzz_pokegear_healer.rb` (icon in `Graphics/Pictures/Pokegear/`) |
| Candy Multiplier | **20x** the free Exp. Candies in the Grand Hall (the battle-for-candies trainers and the Sunkern mascot). Nothing else changes, and nothing happens in Randomized Challenge runs. | `zzzz_candy_multiplier.rb` |
| Incubator Utilities | **Incubator Tools** at the Day Care Incubator: make 10 to 300 eggs at once (optionally keeping only shinies) and hatch a box or everything without animations. No odds change. | `zzzz_incubator_utilities.rb` |

## Install
Download `reborn-tools.zip` from the [latest release](https://github.com/macbrack/pk-reborn-tools/releases/latest) and
unzip it into the game folder (next to `Game.exe`). If you had any of the mods on their own, say yes to replacing
the files: the names are the same, so nothing loads twice. Then close the game fully and start it again.

To drop a feature, delete its file from `patch/Mods/`; updates leave it deleted. Keep `zzzz_0_reborn_tools.rb`,
which the others need.

## Updates
When a newer version is out the game says so once per start, and the title screen shows **Update Reborn Tools**.
Choosing it downloads the release from this repository over HTTPS, checks that this repository's release signed it
and every file, installs it and closes the game. An update only ever replaces the pack's own files: never the draft
connector's, another mod's or the game's. **Updating is optional**: ignore it or answer No and everything keeps working.

## Developing
- Check: `python3 scripts/scoped_check.py` (`--full` for everything; `python` on Windows). Turn the pre-push hook on
  once per clone: `git config core.hooksPath .githooks`.
- Tests: `ruby tests/run.rb`. Lint: `ruby tools/lint.rb`. Build: `ruby tools/build.rb` (into `dist/`; it signs the
  update, so it needs the release key in `UPDATE_SIGNING_KEY`: the release workflow runs it).
- Release: a PR that changes what players get adds a fragment in [changes/](changes/README.md). Merging it releases.

Agents and contributors: read [AGENTS.md](AGENTS.md) first.
