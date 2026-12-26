# Magnetic Lure: with a draft in force, the lure pulls in the player's drafted Pokémon first.
#
# The game's lure (PokemonEncounters#pbForceEncounterUncapturedPkmn, AllGen's patch/Mods/Encounters.rb): while the
# party leader holds a Magnetic Lure, each wild encounter is picked evenly among the map's entries the player hasn't
# caught (forms that differ count apart), and the normal odds apply once all are caught. This file puts drafted
# species ahead of that, so on a map with any of them the lure finds:
#   1. a drafted species not caught yet,
#   2. else any drafted species (another chance at a better one, or the next stage's evolver),
#   3. else the game's own pick: an uncaught species, then the normal odds.
# Each tier is picked evenly among its entries, like the game's. Drafted means the draft connector's roster lets it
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

    # The drafted entry the lure pulls in (tiers 1 and 2 above), nil when the map has none.
    def pick(encounters, entries, chances)
      drafted = []
      odds = []
      entries.each_with_index do |entry, i|
        next if entry.nil? || chances[i].nil? || chances[i] <= 0 || !drafted?(encounters, entry)
        drafted << entry
        odds << chances[i]
      end
      return nil if drafted.empty?
      encounters.pbFilterKnownPkmnFromEncounter(odds, drafted) || drafted[rand(drafted.length)]
    end
  end
end

RebornHook.around('PokemonEncounters', :pbForceEncounterUncapturedPkmn, :magnetic_lure) do |game, encounters, chances|
  if pbShouldFilterKnownPkmnFromEncounter? && MagneticLure.drafting? &&
     (entry = MagneticLure.pick(self, encounters, chances))
    next [entry[0], pbGetEncounterLevel(entry)]
  end
  game.call(encounters, chances)
end
