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
- `story.csv`: the main story's trackers in play order, each with the name the game gives it (the build fails if the
  game names that switch or variable otherwise). Episode 1 moves on by switches (only ones that stay on: the build
  fails on a switch something turns off again), each later episode by its own story variable, with the badge switch
  an episode's start waits on listed before it (the build fails when one is missing). Each step is read from the maps:
  the pages that set the next value, or while the game counts up (Adds), every page that adds; shown as who to talk
  to (the page's first speaker), where to search (no graphic: the arrow leads to the area only) or where to head
  (scenes that start by themselves). Where an episode has no single counter, hand-picked switches that stay on fill
  the stretch (early Episode 17: reaching Once Upon a Somewhere), and `Note` adds a line the maps can't give (how to
  get there). `At` (map:event ...) puts a switch's step where the player goes when what sets it is a scene they can't
  walk to, with the note as what to do (Episode 15 ends in a scene played on leaving the Big Top). `Done` is set only where a tracker ends on a value below the highest the game
  sets (the Elite Four's 25; 999 marks a rematch); `Beyond` = yes keeps steps above it, for an errand the game runs
  there first (Episode 16's volunteers run at 50 and up before the battle sets 48).
- `quests.csv`: the side quests the game tracks by a variable of its own, each with the name the Guide shows and the
  name the game gives the variable (checked like `story.csv`). Steps are read the same way; the Guide shows a side
  quest only once its variable is above 0 and until it reaches its done value (`Done` overrides the highest the game
  sets), so nothing is given away. `Count` = yes makes it a tally instead (the Department Store stickers): one step
  with every event that adds one, the arrow skipping givers past the page that gave theirs, and the line showing how
  many of the highest count the game tests for. A quest can need more than one row (the police quest's officers,
  then its Growlithe). Wherever several events each add their part, the step carries a needle so the arrow skips
  those already done (including a gift given once inside a branch, which leaves its page as it was); an invisible
  event used with the action button is marked so the arrow leads to its area only. `Note` adds a line. Left out on purpose: KanayaQuest (the Grand Hall's tiers), DexQuest (a Pokédex count),
  AggronQuest (nothing sets it), REMOVED Stickers, Legendary Tier Tracker, and small story side bits.
- `services.csv`: a service (a Move Relearner, a groomer, a form changer...) the game opens later than its map: a
  locked house, a donation, a house the story reaches after the map opens, a door that opens only post-game. The tool finds every service itself, by the
  script its events run, with what it costs (the money and items its events take), and shows it when its map opens (a
  Department Store floor: when its sticker does); a row here moves it to the badge given, and fails the build once the
  game has no such service there.
- `item_places.csv`: AllGen items whose guide location the tool can't place (quest rewards that only open post-game).
