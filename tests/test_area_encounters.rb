require_relative 'support/game'

# Stand-ins: a map's encounter data as $cache.mapdata holds it (species => [[chance, min level, max level], ...]).
MapData = Struct.new(:Land, :LandMorning, :LandDay, :LandNight, :Cave, :Water, :OldRod, :GoodRod, :SuperRod,
                     :Headbutt, :RockSmash, :landrate, :caverate, :waterrate, keyword_init: true)
Mon = Struct.new(:formInit) do
  def hasForm?(form); form <= 2; end   # three forms, like Lycanroc
end
class Pkmn
  def initialize(mons); @mons = mons; end
  def [](species); @mons[species] || Mon.new({}); end   # the game's MonWrapper: formInit is {} without code
end
Cache = Struct.new(:mapdata, :pkmn)
Global = Struct.new(:surfing)
class Encounters
  attr_accessor :cave, :grass, :possible
  def isCave?; cave; end
  def isGrass?; grass; end
  def isEncounterPossibleHere?; possible; end
end
Event = Struct.new(:name, :list, :x, :y, :trigger, :character_name, :transparent)
Cmd = Struct.new(:code, :parameters)   # RPG::EventCommand
class Player
  attr_accessor :facing
  def x; 5; end
  def y; 5; end
  def direction; 2; end
  def pbFacingEvent; facing; end
end
class GameMap
  attr_accessor :passable
  attr_writer :tags, :events
  def tags; @tags ||= {}; end           # [x, y] => terrain tag; 0 elsewhere
  def events; @events ||= {}; end
  def valid?(x, y); x >= 0 && y >= 0 && x < 40 && y < 40; end
  def terrain_tag(x, y); tags[[x, y]] || 0; end
  def map_id; 7; end
  def passable?(*); passable; end
end
module PBDayNight   # Reborn's hours (Scripts/Time.rb)
  def self.isDay?(t); t.hour >= 6 && t.hour < 20; end
  def self.isNight?(t); t.hour >= 20 || t.hour < 6; end
  def self.isMorning?(t); t.hour >= 6 && t.hour < 12; end
  def self.isDusk?(t); t.hour >= 19 && t.hour < 20; end
end
WATER = 7
$facing_tag = 0
module Kernel; def self.pbFacingTerrainTag(*); $facing_tag; end; end
def pbIsWaterTag?(tag); tag == WATER; end
def pbIsGrimeTag?(_); false; end
GRASS_TAG = 2
def pbIsGrassTag?(tag); tag == GRASS_TAG; end
def pbIsPassableWaterTag?(tag); tag == WATER; end
def pbGetTimeNow; $now; end

class Scene_Pokegear
  attr_accessor :sprites
  def initialize(index = 0); @index = index; end
  def setup; @buttons = ["Region Map"]; end
  def checkChoice; $base_called = true; end
end
class Win; attr_accessor :index; end
class Bag; def pbQuantity(_); 1; end; end
module Graphics; def self.height; 384; end; end
Color = Struct.new(:r, :g, :b)
class PokegearButton
  attr_reader :y
  def initialize(x, y, name = "", index = 0, viewport = nil); @y = y; end
end
def pbPlayDecisionSE; end

load_core
load_mod('zzzz_area_encounters')   # the game loads patch/Mods alphabetically
load_mod('zzzz_pokegear_healer')

class AreaEncountersTest < Minitest::Test
  GRASS = { PIDGEY: [[20, 2, 4], [10, 3, 5]], RATTATA: [[50, 2, 3]], HOOTHOOT: [[20, 4, 4]] }.freeze

  def setup
    @map = MapData.new(landrate: 25, caverate: 10, waterrate: 10)
    $cache = Cache.new({ 7 => @map }, Pkmn.new({}))
    $game_map = GameMap.new
    $game_player = Player.new
    $game_switches = Switches.new
    $PokemonGlobal = Global.new(false)
    $PokemonEncounters = Encounters.new
    $PokemonEncounters.possible = true
    $facing_tag = 0
    $now = Time.local(2026, 12, 27, 9)   # morning
  end

  def pages
    AreaEncounters.pages
  end

  def grass(**tables)
    $PokemonEncounters.grass = true
    tables.each { |type, table| @map[type] = table }
  end

  def test_grass_lists_the_table_merged_by_species_likeliest_first
    grass(Land: GRASS)
    page = pages.first
    assert_equal ["Walking", nil, true], [page.title, page.note, page.now]
    assert_equal [[:RATTATA, 2, 3, 50], [:PIDGEY, 2, 5, 30], [:HOOTHOOT, 4, 4, 20]],
                 page.entries.map { |e| [e.species, e.min, e.max, e.chance] }
    assert_equal 1, pages.size
  end

  def test_each_time_of_day_table_is_a_page_with_its_hours_and_the_current_one_marked
    grass(Land: GRASS, LandMorning: { BUNEARY: [[100, 5, 5]] }, LandNight: { HOOTHOOT: [[100, 5, 5]] })
    assert_equal [["Walking: Morning (now)", "6:00-12:00", true], ["Walking: Night", "20:00-6:00", false],
                  ["Walking: Other times", "12:00-20:00", false]],
                 pages.map { |p| [p.title, p.note, p.now] }
  end

  def test_a_time_table_that_covers_every_hour_is_one_page_without_hours
    $now = Time.local(2026, 12, 27, 22)
    grass(LandDay: GRASS, LandNight: GRASS)
    assert_equal [["Walking: Night (now)", "20:00-6:00"], ["Walking: Day", "6:00-20:00"]], pages.map { |p| [p.title, p.note] }
  end

  # Every method the map has gets a page; `now` says whether it applies from here.
  def test_pages_stay_when_they_do_not_apply_here_and_only_a_zero_rate_hides_them
    grass(Land: GRASS)
    $PokemonEncounters.grass = false   # standing off the grass
    assert_equal [["Walking", false]], pages.map { |p| [p.title, p.now] }
    $PokemonEncounters.grass = true
    $PokemonEncounters.possible = false
    assert_equal [false], pages.map(&:now)
    $PokemonEncounters.possible = true
    $game_switches[:WildBattles] = true
    assert_equal [false], pages.map(&:now)
    $game_switches[:WildBattles] = false
    assert_equal [true], pages.map(&:now)
    @map.landrate = 0
    assert_empty pages
  end

  def test_every_time_of_day_page_shows_even_while_off_the_grass
    grass(LandMorning: GRASS, LandNight: GRASS)
    $PokemonEncounters.grass = false
    assert_equal [["Walking: Morning", false], ["Walking: Night", false]],
                 pages.map { |p| [p.title, p.now] }
  end

  def test_cave_and_surfing_both_show_and_the_one_in_force_is_marked
    @map.Cave = { ZUBAT: [[100, 10, 12]] }
    @map.Water = { TENTACOOL: [[100, 20, 30]] }
    $PokemonEncounters.cave = true
    assert_equal [["Cave (now)", true], ["Surfing", false]], pages.map { |p| [p.title, p.now] }
    $PokemonGlobal.surfing = true   # surfing in a cave: every step off the water would count, so the cave is nearby
    assert_equal [["Surfing (now)", true], ["Cave (nearby)", false]], pages.map { |p| [p.title, p.now] }
  end

  def test_rods_show_always_and_are_marked_when_facing_water_a_rod_could_reach
    @map.OldRod = { MAGIKARP: [[100, 5, 10]] }
    @map.SuperRod = { GYARADOS: [[100, 30, 40]] }
    assert_equal [["Old Rod", false], ["Super Rod", false]], pages.map { |p| [p.title, p.now] }
    $facing_tag = WATER
    $game_map.passable = true
    assert_equal [true, true], pages.map(&:now)
    $game_map.passable = false   # a cliff edge: only from the water itself
    assert_equal [false, false], pages.map(&:now)
    $PokemonGlobal.surfing = true
    assert_equal [true, true], pages.map(&:now)
  end

  def test_headbutt_and_rock_smash_show_always_and_are_marked_by_the_event_ahead
    @map.Headbutt = { PINECO: [[100, 10, 10]] }
    @map.RockSmash = { GEODUDE: [[100, 10, 10]] }
    assert_equal [["Headbutt", false], ["Rock Smash", false]], pages.map { |p| [p.title, p.now] }
    $game_player.facing = Event.new("HeadbuttTree", [1, 2])
    assert_equal [["Headbutt (now)", true], ["Rock Smash", false]], pages.map { |p| [p.title, p.now] }
    $game_player.facing = Event.new("Rock", [1, 2])
    assert_equal [["Rock Smash (now)", true], ["Headbutt", false]], pages.map { |p| [p.title, p.now] }
    assert_equal "1 in 4 rocks hides one", pages.first.note
    $game_player.facing = Event.new("Rock", [1])   # an emptied event
    assert_equal [false, false], pages.map(&:now)
  end

  # What's on screen around the player and not under or in front of them: the next pages after the current ones.
  def test_nearby_pages_follow_the_current_ones_for_what_is_on_screen
    grass(LandMorning: GRASS, LandNight: GRASS)
    @map.Water = { TENTACOOL: [[100, 20, 30]] }
    @map.OldRod = { MAGIKARP: [[100, 5, 10]] }
    @map.Headbutt = { PINECO: [[100, 10, 10]] }
    @map.RockSmash = { GEODUDE: [[100, 10, 10]] }
    $PokemonEncounters.grass = false   # on a path
    names = -> { pages.map(&:title) }
    assert_equal ["Walking: Morning", "Walking: Night", "Surfing", "Old Rod", "Headbutt", "Rock Smash"], names.call
    $game_map.tags[[13, 11]] = WATER     # 8 across and 6 down: the corner of the screen
    $game_map.tags[[6, 5]] = GRASS_TAG
    $game_map.events[1] = Event.new("Rock", [1, 2], 5, 0)
    $game_map.events[2] = Event.new("HeadbuttTree", [1, 2], 14, 5)   # 9 across: off screen
    assert_equal ["Walking: Morning (nearby)", "Surfing (nearby)", "Old Rod (nearby)", "Rock Smash (nearby)",
                  "Walking: Night", "Headbutt"], names.call
    $game_map.events[1] = Event.new("Rock", [1], 5, 0)   # already smashed
    $game_map.tags.delete([13, 11])
    assert_equal ["Walking: Morning (nearby)", "Walking: Night", "Surfing", "Old Rod", "Headbutt", "Rock Smash"],
                 names.call
  end

  # Grass in view on a cave map draws cave encounters (pbEncounterType checks the cave first), and with wild
  # battles off no step starts one: neither makes walking, surfing or the cave nearby. Rods still work.
  def test_steps_are_not_nearby_where_they_would_not_draw_that_table
    grass(Land: GRASS)
    @map.Water = { TENTACOOL: [[100, 20, 30]] }
    @map.OldRod = { MAGIKARP: [[100, 5, 10]] }
    $PokemonEncounters.possible = false
    $game_map.tags[[6, 5]] = GRASS_TAG
    $game_map.tags[[7, 5]] = WATER
    $PokemonEncounters.cave = true
    assert_equal ["Surfing (nearby)", "Old Rod (nearby)", "Walking"], pages.map(&:title)
    $PokemonEncounters.cave = false
    $game_switches[:WildBattles] = true
    assert_equal ["Old Rod (nearby)", "Walking", "Surfing"], pages.map(&:title)
  end

  # A static Pokémon standing on the map: its live page's script and sprite, set off by the player (trigger 0).
  def static(script, sprite, x: 7, y: 5, trigger: 0, transparent: false)
    lines = script.split("\n")
    list = [Cmd.new(355, [lines.first])] + lines.drop(1).map { |l| Cmd.new(655, [l]) } + [Cmd.new(0, [])]
    Event.new("EV001", list, x, y, trigger, sprite, transparent)
  end

  def test_static_pokemon_on_screen_get_a_nearby_page_closest_first
    @map.Headbutt = { PINECO: [[100, 10, 10]] }
    $game_map.events[1] = static("pbWildBattle(:PYUKUMUKU,32)", "pkmn_pyukumuku", x: 12)
    $game_map.events[2] = static("pbWildBattle(:PYUKUMUKU,20)", "pkmn_pyukumuku", x: 9)
    $game_map.events[3] = static("pokemon = pbGenerateWildPokemon(:SPIRITOMB, 40)\npokemon.pbLearnMove(:FOULPLAY)\n" \
                                 "pbWildBattleObject(pokemon)", "pkmn_spiritomb", x: 5, y: 3)
    $game_map.events[4] = static("pbWildBattle(:HEATMOR,40)", "pkmn_heatmor", x: 14)   # 9 across: off screen
    page = pages.first
    assert_equal ["Static Pokémon (nearby)", "Walk up to battle", false, true],
                 [page.title, page.note, page.now, page.near]
    assert_equal [[:SPIRITOMB, 40, 40, nil, 1], [:PYUKUMUKU, 20, 32, nil, 2]],
                 page.entries.map { |e| [e.species, e.min, e.max, e.chance, e.count] }
    assert_equal ["Static Pokémon (nearby)", "Headbutt"], pages.map(&:title)
  end

  # What the game hides stays hidden: no sprite, a sprite of something else, a cutscene's battle, a page not live.
  def test_hidden_disguised_and_locked_statics_stay_off_the_page
    $game_map.events[1] = static("pbWildBattle(:KECLEON,65)", "")                      # invisible
    $game_map.events[2] = static("pbWildBattle(:MAGCARGO,35)", "rocksmash3")           # a rock
    $game_map.events[3] = static("pbWildBattle(:AMOONGUSS,75)", "pkmn_foongus")        # looks like a Foongus
    $game_map.events[4] = static("pbWildBattle(:RAYQUAZA,70)", "pkmn_rayquaza", trigger: 3)   # autorun cutscene
    $game_map.events[5] = static("pbWildBattle(:MEW,50)", "pkmn_mew", transparent: true)
    $game_map.events[6] = Event.new("EV006", nil, 6, 5, nil, "")   # beaten and erased: no live page
    $game_map.events[7] = static("Kernel.pbMessage(\"Zzz...\")", "pkmn_snorlax")    # a Pokémon that only talks
    assert_empty pages
    assert_empty AreaEncounters.surroundings.select { |kind, on| kind == :static && on }
  end

  def test_facing_a_static_marks_its_page_now_and_a_double_battle_shows_who_the_sprite_shows
    @map.OldRod = { MAGIKARP: [[100, 5, 10]] }
    $game_map.events[1] = static("pbDoubleWildBattle(:WHISMUR, 5, :LOUDRED, 20)", "pkmn_whimsur", x: 5, y: 6)
    $game_player.facing = $game_map.events[1]
    assert_equal [["Static Pokémon (now)", true], ["Old Rod", false]], pages.map { |p| [p.title, p.now] }
    assert_equal [[:WHISMUR, 5]], pages.first.entries.map { |e| [e.species, e.min] }
  end

  def test_the_screen_counts_statics_and_keeps_chances_for_tables
    scene = Scene_AreaEncounters.new
    entry = AreaEncounters::Entry
    assert_equal ["x2", nil, "30%", "<1%"],
                 [entry.new(:A, 0, 5, 5, nil, 2), entry.new(:A, 0, 5, 5, nil, 1), entry.new(:A, 0, 5, 5, 30.2),
                  entry.new(:A, 0, 5, 5, 0.4)].map { |e| scene.send(:tally, e) }
  end

  def test_nothing_on_a_map_without_data
    $cache.mapdata.clear
    assert_empty pages
  end

  # A legendary's room or a house with one Pokémon standing in it has no encounter tables, only the static one.
  def test_a_static_shows_on_a_map_without_encounter_data
    $cache.mapdata.clear
    $game_map.events[1] = static("pbWildBattle(:REGICE,45)", "pkmn_regice")
    assert_equal [["Static Pokémon", [:REGICE]]], pages.map { |p| [p.title, p.entries.map(&:species)] }
  end

  # Lycanroc's form follows the hour the page is about, not the hour the screen is opened.
  def test_forms_follow_the_pages_hour_and_random_ones_show_the_first
    $cache.pkmn = Pkmn.new(LYCANROC: Mon.new("proc { next 2 if PBDayNight.isDusk?(pbGetTimeNow)\n " \
                                             "next 0 if PBDayNight.isDay?(pbGetTimeNow)\n next 1 }"),
                           GROWLITHE: Mon.new("proc { rand(2) }"), BROKEN: Mon.new("proc { @battle.FE }"))
    grass(LandDay: { LYCANROC: [[50, 5, 5]], GROWLITHE: [[30, 5, 5]], BROKEN: [[20, 5, 5]] },
          LandNight: { LYCANROC: [[100, 5, 5]] })
    assert_equal [[0, 0, 0], [1]], pages.map { |p| p.entries.map(&:form) }
  end

  # Some of Reborn's tables add up to more or less than 100; the game draws from their own total.
  def test_chances_are_shares_of_the_tables_total
    grass(Land: { PIDGEY: [[60, 2, 4]], RATTATA: [[50, 2, 3]] })
    assert_equal [54.5, 45.5], pages.first.entries.map { |e| e.chance.round(1) }
  end

  # The draft connector's marks, by its roster and the player's choice; nothing without it or its draft.
  module FakeRoster
    def self.in_force?; $in_force; end
    def self.drafted?(dexnum, form); dexnum == 16 && form == 0; end   # Pidgey's family, base form
    def self.soon; $soon = true; end
  end
  module FakeMarks
    def self.mark(drafted); drafted ? :check : :cross; end   # "Both", the connector's default
  end
  Dex = Struct.new(:dexnum)
  class DexCache
    def [](species, form = 0); Dex.new({ PIDGEY: 16, RATTATA: 19 }[species]); end
  end

  def test_draft_marks_follow_the_roster_and_the_players_choice
    $cache.pkmn = DexCache.new
    pidgey = AreaEncounters::Entry.new(:PIDGEY, 0, 2, 4, 50.0)
    rattata = AreaEncounters::Entry.new(:RATTATA, 0, 2, 4, 50.0)
    assert_nil AreaEncounters.draft_mark(pidgey), 'no connector'
    Object.const_set(:DraftRoster, FakeRoster)
    $in_force = false
    assert_nil AreaEncounters.draft_mark(pidgey), 'no draft in force'
    $in_force = true
    assert_nil AreaEncounters.draft_mark(pidgey), 'an older connector without DraftMarks'
    Object.const_set(:DraftMarks, FakeMarks)
    assert_equal [:check, :cross], [AreaEncounters.draft_mark(pidgey), AreaEncounters.draft_mark(rattata)]
    alolan = AreaEncounters::Entry.new(:PIDGEY, 1, 2, 4, 50.0)
    assert_equal :cross, AreaEncounters.draft_mark(alolan), 'a form drafted apart from the base form'
    RebornDraft.soon
    assert $soon, 'opening the screen reads the roster now'
  ensure
    Object.send(:remove_const, :DraftRoster) if defined?(DraftRoster)
    Object.send(:remove_const, :DraftMarks) if defined?(DraftMarks)
  end

  def test_spans_join_across_midnight
    assert_equal "20:00-6:00", AreaEncounters.spans([0, 1, 2, 3, 4, 5, 20, 21, 22, 23])
    assert_equal "6:00-12:00, 17:00-19:00", AreaEncounters.spans([6, 7, 8, 9, 10, 11, 17, 18])
  end
end

class PokegearButtonsTest < Minitest::Test
  def setup
    $PokemonBag = Bag.new
    $base_called = false
  end

  def test_both_buttons_open_their_own_thing_and_the_games_still_work
    scene = Scene_Pokegear.new
    scene.setup
    assert_equal ["Region Map", "Encounters", "Heal Party"], scene.instance_variable_get(:@buttons)
    scene.sprites = { "command_window" => Win.new }
    scene.sprites["command_window"].index = 1
    $scene = nil
    scene.checkChoice
    assert_instance_of Scene_AreaEncounters, $scene
    scene.sprites["command_window"].index = 0
    scene.checkChoice
    assert $base_called
  end

  def test_up_to_eight_buttons_keep_the_games_places
    RebornPokegear.count = 8
    assert_equal 14, PokegearButton.new(118, 14, "x", 0).y
  end

  # Field Notes, PULSE Dex and five more of the game's, plus the pack's two: AllGen's spacing would start at -10.
  def test_nine_buttons_fit_on_screen
    RebornPokegear.count = 9
    ys = (0...9).map { |i| PokegearButton.new(118, 206 - 9 * 24 + i * 44, "x", i).y }
    assert_equal 2, ys.first
    assert_operator ys.last + RebornPokegear::BUTTON_HEIGHT, :<=, 384
    assert_equal [41], ys.each_cons(2).map { |a, b| b - a }.uniq
  end
end
