# Magnetic Lure: with a draft in force, the lure pulls in the player's drafted Pokémon ahead of the rest.
#
# The game's lure (PokemonEncounters#pbForceEncounterUncapturedPkmn, AllGen's patch/Mods/Encounters.rb): while the
# party leader holds a Magnetic Lure, each wild encounter is picked evenly among the map's entries the player hasn't
# caught (forms that differ count apart), and the normal odds apply once all are caught. With a draft, the order is
# MacLeod's (2026-12-27):
#   1. a drafted species not caught yet,
#   2. else an undrafted species not caught yet (the game's own pick),
#   3. else a drafted species already caught (another chance at a better one),
#   4. else the normal odds, as the game's lure does once everything there is caught.
# Tiers 1 to 3 are each picked evenly among their entries, like the game's. Drafted means the draft connector's roster lets it
# battle (DraftRoster.drafted?: a pick is a whole family, so a drafted Pokémon's pre-evolutions count, and a regional
# form drafted on its own is told apart from the base form).
#
# Without the draft connector, without a link, with an empty roster or while playing as someone else, nothing
# changes: the game's lure runs as it was. The connector is optional and loads after this file, so it is looked up
# at each encounter.

module MagneticLure
  class << self
    # Whether the drafted priority applies now: the draft connector is installed and its draft is in force.
    def drafting?
      defined?(DraftRoster) && DraftRoster.respond_to?(:in_force?) && DraftRoster.respond_to?(:drafted?) &&
        DraftRoster.in_force?
    end

    # Whether an encounter entry ([species, min level, max level]) is drafted, in the form it would appear in.
    def drafted?(encounters, entry)
      species = entry[0]
      form = encounters.pbISActuallyDifferentForm(species)
      data = $cache.pkmn[species, form] || $cache.pkmn[species]
      data && DraftRoster.drafted?(data.dexnum, form)
    end

    # The map's drafted entries that can appear, and their odds.
    def drafted(encounters, entries, chances)
      found = []
      odds = []
      entries.each_with_index do |entry, i|
        next if entry.nil? || chances[i].nil? || chances[i] <= 0 || !drafted?(encounters, entry)
        found << entry
        odds << chances[i]
      end
      [found, odds]
    end
  end
end

# Tier 2 and 4 are the game's own lure: once no drafted species there is uncaught, its uncaught pick can only find
# an undrafted one, and it returns nil (the normal odds) when everything is caught.
RebornHook.around('PokemonEncounters', :pbForceEncounterUncapturedPkmn, :magnetic_lure) do |game, encounters, chances|
  next game.call(encounters, chances) unless pbShouldFilterKnownPkmnFromEncounter? && MagneticLure.drafting?
  drafted, odds = MagneticLure.drafted(self, encounters, chances)
  entry = pbFilterKnownPkmnFromEncounter(odds, drafted) unless drafted.empty?
  next [entry[0], pbGetEncounterLevel(entry)] if entry
  found = game.call(encounters, chances)
  next found if found || drafted.empty?
  entry = drafted[rand(drafted.length)]
  [entry[0], pbGetEncounterLevel(entry)]
end
