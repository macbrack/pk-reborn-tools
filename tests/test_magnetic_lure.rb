require_relative 'support/game'

# The species data the lure reads: the dex number per [species, form], as $cache.pkmn gives it.
Data = Struct.new(:dexnum)
class Pkmn
  def initialize(table); @table = table; end
  def [](species, form = 0); @table[[species, form]]; end
end
$cache = Struct.new(:pkmn).new(Pkmn.new(
  [:PICHU, 0] => Data.new(172), [:PIKACHU, 0] => Data.new(25), [:RATTATA, 0] => Data.new(19),
  [:RATTATA, 1] => Data.new(19), [:ZUBAT, 0] => Data.new(41), [:GEODUDE, 0] => Data.new(74)
))
Lead = Struct.new(:item)
Trainer = Struct.new(:party, :caught)

# The game's encounter class, cut to what the lure touches (AllGen's patch/Mods/Encounters.rb): the lure's check on
# the leader's item, its pick among uncaught entries, and the level roll.
class PokemonEncounters
  attr_accessor :forms
  def initialize; @forms = {}; end

  def pbForceEncounterUncapturedPkmn(encounters, chances)
    return nil unless pbShouldFilterKnownPkmnFromEncounter?
    enc = pbFilterKnownPkmnFromEncounter(chances, encounters)
    enc && [enc[0], pbGetEncounterLevel(enc)]
  end

  def pbFilterKnownPkmnFromEncounter(chances, encounters)
    uncaught = encounters.each_index.select { |i| chances[i].to_i > 0 && !$Trainer.caught.include?(encounters[i][0]) }
    uncaught.empty? ? nil : encounters[uncaught[rand(uncaught.length)]]
  end

  def pbShouldFilterKnownPkmnFromEncounter?
    $Trainer.party[0].item == :MAGNETICLURE
  end

  def pbISActuallyDifferentForm(species)
    @forms.fetch(species, 0)
  end

  def pbGetEncounterLevel(encounter)
    encounter[1]
  end
end

# The draft connector's roster (core/roster.rb), its two calls the lure uses.
module FakeRoster
  class << self
    attr_accessor :drafted, :force, :asked
    def in_force?; force; end
    def drafted?(dexnum, form = nil)
      (@asked ||= []) << [dexnum, form]
      drafted.include?(dexnum) || drafted.include?([dexnum, form])
    end
  end
end

load_core
load_mod('zzzz_magnetic_lure')
load_mod('zzzz_magnetic_lure')   # an F12 soft reset loads every mod again: still one hook

class MagneticLureTest < Minitest::Test
  ENTRIES = [[:RATTATA, 3, 5], [:PICHU, 4, 6], [:ZUBAT, 7, 9]].freeze
  CHANCES = [40, 20, 40].freeze

  def setup
    $Trainer = Trainer.new([Lead.new(:MAGNETICLURE)], [])
    FakeRoster.drafted = [172]   # the Pichu family: Pichu, Pikachu, Raichu
    FakeRoster.force = true
    FakeRoster.asked = []
    Object.const_set(:DraftRoster, FakeRoster) unless defined?(DraftRoster)
    @enc = PokemonEncounters.new
  end

  def teardown
    Object.send(:remove_const, :DraftRoster) if defined?(DraftRoster)
  end

  def encounter(entries: ENTRIES, chances: CHANCES)
    @enc.pbForceEncounterUncapturedPkmn(entries.map(&:dup), chances)
  end

  def picks(times = 40, **kw)
    Array.new(times) { encounter(**kw)&.first }.uniq.sort
  end

  def test_drafted_species_not_caught_comes_first
    assert_equal [:PICHU], picks
    assert_equal [:PICHU, 4], encounter
  end

  def test_undrafted_species_not_caught_come_before_drafted_ones_already_caught
    $Trainer.caught = [:PICHU]
    assert_equal [:RATTATA, :ZUBAT], picks(80)
    $Trainer.caught = [:PICHU, :ZUBAT]
    assert_equal [:RATTATA], picks
  end

  def test_drafted_species_already_caught_come_once_everything_there_is_caught
    $Trainer.caught = [:PICHU, :RATTATA, :ZUBAT]
    assert_equal [:PICHU], picks
    assert_equal [:PICHU, 4], encounter
  end

  def test_with_everything_caught_and_nothing_drafted_there_the_normal_odds_apply
    FakeRoster.drafted = [74]
    $Trainer.caught = [:PICHU, :RATTATA, :ZUBAT]
    assert_nil encounter
  end

  def test_uncaught_drafted_species_win_over_caught_drafted_ones
    FakeRoster.drafted = [172, 41]
    $Trainer.caught = [:PICHU]
    assert_equal [:ZUBAT], picks
  end

  def test_every_drafted_species_there_gets_its_turn
    FakeRoster.drafted = [172, 41]
    assert_equal [:PICHU, :ZUBAT], picks(80)
  end

  def test_with_no_drafted_species_on_the_map_the_game_picks_an_uncaught_one
    FakeRoster.drafted = [74]
    $Trainer.caught = [:RATTATA]
    assert_equal [:PICHU, :ZUBAT], picks(80)
  end

  def test_a_drafted_entry_that_cannot_appear_is_skipped
    assert_equal [:RATTATA, :ZUBAT], picks(80, chances: [40, 0, 40])
  end

  def test_the_form_the_entry_appears_in_decides
    @enc.forms = { RATTATA: 1 }
    FakeRoster.drafted = [[19, 1]]   # Alolan Rattata drafted on its own
    assert_equal [:RATTATA], picks
    assert_includes FakeRoster.asked, [19, 1]
    @enc.forms = {}
    refute_equal [:RATTATA], picks(80)
  end

  def test_nothing_changes_while_the_draft_is_not_in_force
    FakeRoster.force = false
    assert_equal [:PICHU, :RATTATA, :ZUBAT], picks(120)
    assert_empty FakeRoster.asked
  end

  def test_nothing_changes_without_the_draft_connector
    Object.send(:remove_const, :DraftRoster)
    assert_equal [:PICHU, :RATTATA, :ZUBAT], picks(120)
  end

  def test_nothing_changes_without_the_lure
    $Trainer.party[0].item = :MIRRORLURE
    assert_nil encounter
    assert_empty FakeRoster.asked
  end

  def test_an_older_connector_without_the_roster_calls_changes_nothing
    Object.send(:remove_const, :DraftRoster)
    Object.const_set(:DraftRoster, Module.new)
    assert_equal [:PICHU, :RATTATA, :ZUBAT], picks(120)
  end

  def test_turned_off_in_the_settings_the_lure_is_the_games
    $Trainer.caught = [:PICHU]
    with_setting(:magnetic_lure, false) { assert_equal [:RATTATA, :ZUBAT], picks(80) }
    $Trainer.caught = []
    with_setting(:magnetic_lure, false) { assert_equal [:PICHU, :RATTATA, :ZUBAT], picks(120) }
  end
end
