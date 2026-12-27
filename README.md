# Reborn Tools

Small quality-of-life mods for Pokémon Reborn (Episode 19.5, with or without AllGen). No new Pokémon; the Gun is the only new item.

| Mod | What it does | File |
|---|---|---|
| Area Encounters | An **Encounters** button in the Pokégear that lists every wild Pokémon of the map you're on, with its icon, level range and chance, one page per way to meet them: walking (each time-of-day table its own page with its hours), surfing, cave, the Old, Good and Super Rod, Headbutt and Rock Smash. The pages that apply from where you stand right now come first, marked **now** in gold (the hour's walking table on grass, surfing, the rods when you face water, the Headbutt tree or Rock Smash rock you face); next come the **nearby** ones, for grass, water, a Headbutt tree or a Rock Smash rock on screen around you; then the rest of the map. Static Pokémon standing on screen (the one-off ones you walk up to and battle) get their own **Static Pokémon** page with their levels, marked **now** when you face one (a few want an item or a story step before they battle); hidden ones stay a surprise (an invisible Kecleon, a Pokémon disguised as a rock or an item), as do ones you can't battle yet. Left/Right turns the page, Up/Down scrolls a long list. Chances are the table's own odds: a lure or a lead's ability (Static, Flash Fire and the like) can shift them. Weather never changes Reborn's wild Pokémon, so there are no weather pages. With a draft linked through the draft connector, each Pokémon carries the connector's mark: a gold check if it's drafted, a red X if not (the Draft Checks choice in Options picks checks, red X's, both or neither). It only reads the game's tables: nothing about encounters changes. | `zzzz_area_encounters.rb` (icon in `Graphics/Pictures/Pokegear/`) |
| Guide | A **Guide** button in the Pokégear: what each badge opens up. Pick a badge to see, each on its own page, the **new areas**, the **field moves** you can now use, the new **level cap**, the **TMs**, the **move tutors** (one line per tutor, where they stand and the moves they teach), the **in-game trades** (who, what they want, what they give and where), the **items** worth knowing (evolution items, Mega Stones, Z-Crystals, held items, plates, mints, fossils, key tools, Ability Capsules), the **shops** (open one to see its stock and prices), the **Department Store** floors each sticker opens, and **mining** spots. At the very top, **Main story** shows the step your save is on now: what to do and where (who to talk to, where to head, or where to search when it's hidden), with its episode and the walkthrough section that covers it; nothing further ahead is shown. **All current** puts together everything the badges you have open up. Any move (a TM, a tutor's, a field move) opens its **type, category, power, accuracy, PP and description**, as your game has them (AllGen's changes included), and any item (in a list, a shop's stock or a Department Store floor) its **description**, price and how many you have. Where to find each is given, from the community guides, checked against the game's own files. TMs and items you already have are greyed out, and tutor moves you've already unlocked say so. **Search** finds any of it by name, place or shop stock. To keep it spoiler-free it shows only the badges you have and your next one (the post-game once you have all 18). Built for AllGen; without it, anything only AllGen adds is left out. With this pack the Pokégear shows its buttons in **two columns** (Left/Right switch columns), so every button fits. | `zzzz_badge_unlocks.rb`, its lists in `Data/badge_unlocks.rb` (icon in `Graphics/Pictures/Pokegear/`) |
| Pokégear Healer | A **Heal Party** button in the Pokégear while you carry the Remote PC. It refuses wherever the Remote PC would, and needs no Cell Battery. | `zzzz_pokegear_healer.rb` (icon in `Graphics/Pictures/Pokegear/`) |
| Candy Multiplier | **20x** the free Exp. Candies in the Grand Hall (the battle-for-candies trainers and the Sunkern mascot). Nothing else changes, and nothing happens in Randomized Challenge runs. | `zzzz_candy_multiplier.rb` |
| Incubator Utilities | **Incubator Tools** at the Day Care Incubator: make 10 to 300 eggs at once (optionally keeping only shinies) and hatch a box or everything without animations. No odds change. | `zzzz_incubator_utilities.rb` |
| Power Items | Pick **EV Boost** in a Power item's Bag menu to set how many EVs the six Power items (Weight, Bracer, Belt, Lens, Band, Anklet) give per battle, from 4 to 256 (4, 8, 16, 32, 64, 96, 128, 192, 256) (the game's 32 stays the default). The 252 and 510 EV limits still apply. | `zzzz_power_items.rb` |
| Friendship Display | The **TRAINER MEMO** page of the summary ends with a "Friendship: 0 to 255" line, on the first free row under the memo. Eggs show nothing. | `zzzz_friendship_display.rb` |
| Item Move | **Move** in the party screen's Item menu (Use / Give / Take / Move): send the Pokémon's held item to another Pokémon, and if that one holds an item the two swap. Also in the PC: the Item command on a Pokémon holding something now offers Take / Move / Cancel, and you pick the target with the box cursor, which holds the item's icon while you choose. Nothing goes through the Bag. Eggs, Mail, the Blue and Red Orbs (Kyogre and Groudon only) and Z-Crystals keep the game's limits, and forms that follow an item (plates, memories) update on both Pokémon. | `zzzz_item_move.rb` |
| Magnetic Lure | With a draft linked through the draft connector, a **Magnetic Lure** on your lead picks in this order: a drafted Pokémon you haven't caught, then an undrafted one you haven't caught, then a drafted one you've already caught, then the normal odds. A drafted Pokémon's whole family counts. Without the connector or a draft, the lure works as it always has. | `zzzz_magnetic_lure.rb` |
| The Breeder | An old man by the Pokémon Center counter in the **Grand Hall** takes any Egg from your party and gives you a **level 100 shiny Ditto with 31 in every IV**, nicknamed The Breeder, as often as you bring Eggs. It is for breeding only and **never battles**: it is never sent out, switching to it says it won't battle, it doesn't count as able to fight (a battle where nothing else of yours can fight is lost at once), and online battles wait until it's out of the party. It works at the Day Care and Incubator like any Ditto. Delete the file and he's gone (saves still load; a Ditto he gave can then battle). Not offered in one-species challenges (Just Budew, Just Vulpix). | `zzzz_breeder.rb` |
| Gun | A free, never-ending **Gun** in the Bag's Key Items tab, for catching wandering wild Pokémon. Use it (it takes your turn) to take 99% of the target's remaining HP; it never knocks out. Your own Pokémon then take pity and won't choose a move that would hurt it (damaging moves, poison, burn, Leech Seed, Nightmare, Perish Song, a Ghost's Curse, and moves that call another move); it can still attack, and you can always run from it, however you are trapped (Mean Look, Arena Trap, Shadow Tag, Ingrain, trapping moves) and whatever the Speed roll says. Not usable in Trainer battles, scripted (static) encounters, boss or SOS battles, or against two foes at once. If you catch a Pokémon you shot, it dies and is not stored (treated as released). Outside battle, Use asks what to shoot: the sky gets you a Pidgey ("...It had a family."), a party Pokémon only wags its tail (+1 friendship, and you feel terrible), and once you've shot a wild Pokémon the Pokémon Center nurse now and then warns about the maniac out there. The Gun is never saved, so a save still loads if you delete the mod. | `zzzz_gun.rb` (icon in `Graphics/Icons/`) |

## Install
Download `reborn-tools.zip` from the [latest release](https://github.com/macbrack/pk-reborn-tools/releases/latest) and
unzip it into the game folder (next to `Game.exe`). If you had any of the mods on their own, say yes to replacing
the files: the names are the same, so nothing loads twice. Then close the game fully and start it again.

To drop a feature, delete its file from `patch/Mods/`; updates leave it deleted. Keep `zzzz_0_reborn_tools.rb`,
which the others need.

## Settings
**Reborn Tools Settings** on the title screen, just below Options, opens a screen like the game's Options with one
line per mod: Left and Right turn it on or off, and for the Candy Multiplier (2x to 100x) and the Power items (4 to
256 EVs) pick the amount. Everything starts as described above, and the choices count for every save. They are kept
in `reborn_tools_settings.txt` next to `Game.exe`, which updates never touch. A league's draft can limit them (its admins set it
with the bot's `/fairplay tools:`): a mod kept off, or the candy and EV amounts kept at most so much. With the draft
connector linked, the limits hold only while you play the draft's save, and the game says once which of your choices
it holds lower; your own choices stay in the file and come back in your other saves. The settings screen shows your
choice and says what the draft keeps it at, and the Power items' Bag menu offers only the amounts it allows (an
amount you pick there becomes your own setting, as it always does). The EV amount used to be kept in each
save; the first time an older save plays, its amount becomes the setting. Turning the Gun off takes it out of the
Bag; turning the Breeder off takes him away, but a Ditto he gave still never battles.

## Updates
When a newer version is out the game says so once per start, and the title screen shows **Update Reborn Tools**.
Choosing it downloads the release from this repository over HTTPS, checks that this repository's release signed it
and every file, installs it and restarts the game by itself (if it can't, it closes and says so). With the draft connector's update waiting too, the title entry offers both and restarts once. An update only ever replaces the pack's own files: never the draft
connector's, another mod's or the game's. **Updating is optional**: ignore it or answer No and everything keeps working.

## Developing
- Check: `python3 scripts/scoped_check.py` (`--full` for everything; `python` on Windows). Turn the pre-push hook on
  once per clone: `git config core.hooksPath .githooks`.
- Tests: `ruby tests/run.rb`. Lint: `ruby tools/lint.rb`. Build: `ruby tools/build.rb` (into `dist/`; it signs the
  update, so it needs the release key in `UPDATE_SIGNING_KEY`: the release workflow runs it).
- Guide lists: `ruby tools/unlocks.rb "<Reborn folder>" --walkthrough "<bigjra.github.io checkout>/src/_raw/reborn"`
  rebuilds `patch/Data/badge_unlocks.rb` from the guide sheets in [data/unlocks/](data/unlocks/README.md), BIGJRA's
  walkthrough and the game's own files (with AllGen installed).
- Release: a PR that changes what players get adds a fragment in [changes/](changes/README.md). Merging it releases.

Agents and contributors: read [AGENTS.md](AGENTS.md) first.
