# Unlocks sources

`tools/unlocks.rb` builds `patch/Data/badge_unlocks.rb` (the Pokégear's Unlocks lists) from these files, BIGJRA's
walkthrough and the game folder with AllGen installed. None of this folder ships.

Sheet exports (CSV, as the sheets have them; re-export a tab and run the tool again):
- `e19_tms.csv`, `e19_tutors.csv`, `e19_stickers.csv`, `e19_key_items.csv`: the community Episode 19 guide sheet
  (Google Sheet `1yQz24EZYP5WcMa50HIL5qNkdfXF78aktJNndeBGVMMo`), tabs TMs, Tutors, Stickers and "Early Itemfinder,
  Datachip, Ability Capsules".
- `allgen_tms.csv`, `allgen_tutors.csv`, `allgen_items.csv`: the AllGen league sheet
  (`1VVaSACcZyIBqtsrKwZ6DwJJuarq0RVvrPTxGXE5IumY`), tabs "TMs and Tutors" and Items.
- `locations.csv`: every location with the section it opens in, from the Pokemon Drafter's Reborn data
  (`data/raw/reborn_league_locations.csv` and `reborn_e19_locations.json` in macbrack/poke-drafter).

A sheet's "Before Gym" section counts the badges before that gym. Corey and Kiki give no badge, so their sections
share a count with Shelly's and Aya's.

Walkthrough: BIGJRA's Reborn walkthrough, `src/_raw/reborn` in github.com/BIGJRA/bigjra.github.io (pass a checkout
with `--walkthrough`). It places items (every place each is found, given or sold) and shops, and names, prices and times the move tutors, in play order (each
map event that teaches is one tutor, never listed before its map opens; the tutor sheets only check and price). It is
Copyright (c) 2026 BIGJRA under the MIT Non-AI Amendment License, so the built file carries that notice; it is read,
never copied into this repo.

Each entry the Guide's arrow can lead to carries `spots`, the map events that stand for it, read from the maps: the
events that hand an item or TM over (a ball, a gift, a mart that stocks it), a tutor's or trade's own events, the marts
whose stock best matches a walkthrough shop (at least half its goods; the ones at the shop's own place when several
match; for a shop no mart matches, the counters that hand its goods over by script), a Department Store floor's marts
and a place's mining spots. An entry nothing in the maps stands for (the Game Corner's coin counter) has none and
offers no arrow.

Hand-kept fixes, each a row the tool can't work out:
- `names.csv`: a sheet's spelling and the game's key for it (Stomping Tantrum is STOMPINGTANTRUM, "Stomp Tantrum" in
  the game).
- `place_names.csv`: a guide's place name and the game's map name(s) it means: typos ("Obisida Ward"), cells that
  name two places ("Beryl Ward/Cemetery"), map numbers ("New World 837"), and `-` for a sheet row that is no place.
  The tool already reads "X Renovated" and "Neo X" as the rebuilt city's maps and "New World - X" as the New World's,
  and refuses to build while an area isn't a map or a place is spelt two ways.
- `places.csv`: maps no location sheet names, with the section they open in; `Under=yes` makes it the earliest for
  every map under it (the renovated city reuses the old maps' names).
- `item_places.csv`: AllGen items whose guide location the tool can't place (quest rewards that only open post-game).
