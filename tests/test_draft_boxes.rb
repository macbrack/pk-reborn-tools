require_relative 'support/game'
require 'tmpdir'

# The species data RebornDraft reads: the dex number per [species, form], as $cache.pkmn gives it.
Data = Struct.new(:dexnum)
class Pkmn
  def initialize(table); @table = table; end
  def [](species, form = 0); @table[[species, form]]; end
end
$cache = Struct.new(:pkmn).new(Pkmn.new(
  [:PIKACHU, 0] => Data.new(25), [:PICHU, 0] => Data.new(172), [:ZUBAT, 0] => Data.new(41),
  [:RATTATA, 0] => Data.new(19), [:RATTATA, 1] => Data.new(19)
))

Mon = Struct.new(:name, :species, :form, :egg) do
  def isEgg?; egg; end
end
def mon(name, species, form = 0, egg: false); Mon.new(name, species, form, egg); end

# The draft connector's roster (core/roster.rb), the two calls RebornDraft makes.
module DraftRoster
  class << self
    attr_accessor :drafted, :force
    def in_force?; force; end
    def drafted?(dexnum, form = nil); drafted.include?(dexnum) || drafted.include?([dexnum, form]); end
  end
end

# The game's storage (Scripts/Storage.rb; AllGen's pbStoreCaught places the same way), cut to what the mod touches.
class PokemonStorage
  attr_accessor :currentBox
  attr_reader :stored_calls
  def initialize(boxes, size = 3); @boxes = Array.new(boxes) { Array.new(size) }; @currentBox = 0; @stored_calls = 0; end
  def maxBoxes; @boxes.length; end
  def maxPokemon(box); box < 0 ? 6 : @boxes[box].length; end
  def [](box, i); @boxes[box][i]; end
  def []=(box, i, v); @boxes[box][i] = v; end
  def box(n); @boxes[n]; end

  def pbFirstFreePos(box)
    (0...maxPokemon(box)).each { |i| return i unless self[box, i] }
    -1
  end

  def pbStoreCaught(pkmn)
    @stored_calls += 1
    (0...maxPokemon(@currentBox)).each { |i| next if self[@currentBox, i]; self[@currentBox, i] = pkmn; return @currentBox }
    (0...maxBoxes).each do |j|
      (0...maxPokemon(j)).each { |i| next if self[j, i]; self[j, i] = pkmn; @currentBox = j; return j }
    end
    -1
  end
end

class StorageScene
  attr_accessor :multi
  attr_reader :refreshed
  def initialize; @multi = []; @refreshed = 0; end
  def aGetMultiSelArray; @multi; end
  def pbHardRefresh; @refreshed += 1; end
end

# The PC screen: its box menu as Scripts/Storage.rb builds it (mode 0), and one command that asks a question of its own.
class PokemonStorageScreen
  attr_reader :scene, :storage, :shown, :messages, :ran
  attr_accessor :held
  def initialize(storage, answers)
    @scene = StorageScene.new; @storage = storage; @answers = answers; @shown = []; @messages = []
  end
  def pbHeldPokemon; @held; end
  def pbShowCommands(msg, commands); @shown << [msg, commands]; @answers.shift; end
  def pbConfirm(str); pbShowCommands(str, [_INTL("Yes"), _INTL("No")]) == 0; end
  def pbDisplay(text); @messages << text; end

  def pbBoxCommands(mode)
    commands = %w[Jump Wallpaper Name] + (mode == 0 ? ["Select All"] : []) + ["Find", "Sort Box", "Sort PC", "Cancel"]
    command = pbShowCommands(_INTL("What do you want to do?"), commands)
    return @ran = :closed if command == -1
    @ran = commands[command]
    pbShowCommands("Which box to sort first?", %w[A B]) if @ran == "Sort PC"
  end
end

# The two callers that tell the player where a Pokémon went (Battle_Modules.rb / AllGen's Battle.rb, Utilities.rb):
# each reads the current box first and says it "was full" whenever the Pokémon landed elsewhere.
module PokeBattle_BattleCommon
  def pbStorePokemon(pokemon)
    oldcurbox = $PokemonStorage.currentBox
    storedbox = $PokemonStorage.pbStoreCaught(pokemon)
    $said << (storedbox == oldcurbox ? "stored in #{storedbox}" : "#{oldcurbox} was full")
  end
end
class Battle; include PokeBattle_BattleCommon; end

def addPkmnToPartyOrPC(pokemon)
  oldcurbox = $PokemonStorage.currentBox
  storedbox = $PokemonStorage.pbStoreCaught(pokemon)
  $said << (storedbox == oldcurbox ? "stored in #{storedbox}" : "#{oldcurbox} was full")
end

load_core
load_mod('zzzz_draft_boxes')
load_mod('zzzz_draft_boxes')   # an F12 soft reset loads every mod again: still one hook

class DraftBoxesTest < Minitest::Test
  def setup
    DraftRoster.force = true
    DraftRoster.drafted = [25, 172]   # Pikachu's family
    RebornSettings.reload
  end

  def teardown
    RebornSettings.reload
  end

  def test_a_drafted_pokemon_goes_to_the_first_box_with_room_and_the_current_box_stays
    storage = PokemonStorage.new(4)
    storage.currentBox = 2
    storage[0, 0] = storage[0, 1] = storage[0, 2] = mon('full', :ZUBAT)
    assert_equal 1, storage.pbStoreCaught(mon('Pika', :PIKACHU))
    assert_equal 'Pika', storage[1, 0].name
    assert_equal 2, storage.currentBox
    assert_equal 1, storage.stored_calls   # the game's own method stored it, once
  end

  def test_an_undrafted_pokemon_goes_to_the_last_box_with_room
    storage = PokemonStorage.new(4)
    storage[3, 0] = storage[3, 1] = storage[3, 2] = mon('full', :ZUBAT)
    storage[2, 0] = mon('there', :ZUBAT)
    assert_equal 2, storage.pbStoreCaught(mon('Zu', :ZUBAT))
    assert_equal 'Zu', storage[2, 1].name
    assert_equal 0, storage.currentBox
  end

  def test_a_catch_or_gift_never_says_a_box_was_full_when_it_wasnt
    $said = []
    $PokemonStorage = PokemonStorage.new(4)
    $PokemonStorage.currentBox = 1
    Battle.new.pbStorePokemon(mon('Zu', :ZUBAT))
    addPkmnToPartyOrPC(mon('Pika', :PIKACHU))
    assert_equal ['stored in 3', 'stored in 0'], $said
    assert_equal 'Zu', $PokemonStorage[3, 0].name
    assert_equal 'Pika', $PokemonStorage[0, 0].name
    assert_equal 1, $PokemonStorage.currentBox
  end

  def test_eggs_follow_their_species
    storage = PokemonStorage.new(3)
    storage.pbStoreCaught(mon('egg', :PICHU, egg: true))
    storage.pbStoreCaught(mon('egg2', :ZUBAT, egg: true))
    assert_equal 'egg', storage[0, 0].name
    assert_equal 'egg2', storage[2, 0].name
  end

  def test_a_regional_form_drafted_on_its_own_is_told_apart
    DraftRoster.drafted = [[19, 1]]
    storage = PokemonStorage.new(3)
    storage.pbStoreCaught(mon('Alolan', :RATTATA, 1))
    assert_equal 'Alolan', storage[0, 0].name
  end

  def test_undrafted_first_swaps_the_sides
    with_setting(:draft_boxes, 'undrafted_first') do
      storage = PokemonStorage.new(3)
      storage.pbStoreCaught(mon('Pika', :PIKACHU))
      storage.pbStoreCaught(mon('Zu', :ZUBAT))
      assert_equal 'Pika', storage[2, 0].name
      assert_equal 'Zu', storage[0, 0].name
    end
  end

  def test_off_or_no_draft_keeps_the_games_placement
    with_setting(:draft_boxes, false) do
      storage = PokemonStorage.new(3)
      storage.currentBox = 1
      storage.pbStoreCaught(mon('Zu', :ZUBAT))
      assert_equal 'Zu', storage[1, 0].name
    end
    DraftRoster.force = false
    storage = PokemonStorage.new(3)
    storage.currentBox = 1
    storage.pbStoreCaught(mon('Pika', :PIKACHU))
    assert_equal 'Pika', storage[1, 0].name
  end

  def test_a_full_pc_still_answers_as_the_game_does
    storage = PokemonStorage.new(1, 1)
    storage[0, 0] = mon('full', :ZUBAT)
    assert_equal(-1, storage.pbStoreCaught(mon('Pika', :PIKACHU)))
  end

  def test_sort_packs_each_side_and_keeps_its_order
    storage = PokemonStorage.new(4)
    storage[0, 1] = mon('z1', :ZUBAT)
    storage[1, 0] = mon('p1', :PIKACHU)
    storage[1, 2] = mon('z2', :RATTATA)
    storage[2, 2] = mon('p2', :PICHU, egg: true)
    storage[3, 0] = mon('z3', :ZUBAT)
    storage[3, 1] = mon('p3', :PIKACHU)
    assert_equal [3, 3], DraftBoxes.sort(storage)
    assert_equal %w[p1 p2 p3], storage.box(0).map(&:name)
    assert_equal [nil, nil, nil], storage.box(1)
    assert_equal [nil, nil, nil], storage.box(2)
    assert_equal %w[z1 z2 z3], storage.box(3).map(&:name)
  end

  def test_the_other_side_starts_at_a_boxs_first_slot
    storage = PokemonStorage.new(4)
    %w[z1 z2 z3 z4].each_with_index { |n, i| storage[i, 0] = mon(n, :ZUBAT) }
    DraftBoxes.sort(storage)
    assert_equal [nil, nil, nil], storage.box(0)
    assert_equal %w[z1 z2 z3], storage.box(2).map(&:name)
    assert_equal ['z4', nil, nil], storage.box(3).map { |m| m&.name }
    # a new undrafted arrival fills that last box's gap
    storage.pbStoreCaught(mon('z5', :ZUBAT))
    assert_equal 'z5', storage[3, 1].name
  end

  def test_with_no_whole_box_free_the_other_side_follows_the_first
    storage = PokemonStorage.new(2)
    storage[0, 0] = mon('z1', :ZUBAT)
    storage[0, 1] = mon('p1', :PIKACHU)
    storage[1, 0] = mon('p2', :PIKACHU)
    storage[1, 1] = mon('z2', :ZUBAT)
    storage[1, 2] = mon('z3', :ZUBAT)
    storage[0, 2] = mon('z4', :ZUBAT)
    DraftBoxes.sort(storage)
    assert_equal %w[p1 p2 z1], storage.box(0).map(&:name)
    assert_equal %w[z4 z2 z3], storage.box(1).map(&:name)
  end

  def test_sort_never_loses_or_doubles_a_pokemon
    storage = PokemonStorage.new(5, 4)
    mons = Array.new(14) { |i| mon("m#{i}", [:PIKACHU, :ZUBAT, :PICHU, :RATTATA][i % 4]) }
    slots = (0...5).flat_map { |b| (0...4).map { |i| [b, i] } }.shuffle(random: Random.new(7))
    mons.each_with_index { |m, n| storage[*slots[n]] = m }
    DraftBoxes.sort(storage)
    after = (0...5).flat_map { |b| storage.box(b) }.compact
    assert_equal mons.map(&:object_id).sort, after.map(&:object_id).sort
  end

  def test_the_side_chosen_is_kept_in_the_settings_file
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        RebornSettings.set(:draft_boxes, 'undrafted_first')
        assert RebornSettings.save
        RebornSettings.reload
        assert_equal 'undrafted_first', RebornSettings.value(:draft_boxes)
        refute DraftBoxes.drafted_first?
      end
    end
  end

  def test_the_box_menu_offers_sort_by_draft_above_cancel
    screen = PokemonStorageScreen.new(PokemonStorage.new(2), [-1])
    screen.pbBoxCommands(0)
    assert_equal ["Find", "Sort Box", "Sort PC", "Sort by Draft", "Cancel"], screen.shown[0][1].last(5)
  end

  def test_the_menus_own_commands_still_answer_and_their_questions_are_untouched
    screen = PokemonStorageScreen.new(PokemonStorage.new(2), [6, 0])
    screen.pbBoxCommands(0)
    assert_equal "Sort PC", screen.ran
    assert_equal %w[A B], screen.shown[1][1]
    screen = PokemonStorageScreen.new(PokemonStorage.new(2), [8])   # Cancel, one further down than the game's
    screen.pbBoxCommands(0)
    assert_equal "Cancel", screen.ran
  end

  def test_sort_by_draft_asks_first_then_sorts
    storage = PokemonStorage.new(3)
    storage[0, 0] = mon('z1', :ZUBAT)
    storage[2, 0] = mon('p1', :PIKACHU)
    screen = PokemonStorageScreen.new(storage, [7, 1])   # Sort by Draft, then No
    screen.pbBoxCommands(0)
    assert_equal :closed, screen.ran
    assert_equal 'z1', storage[0, 0].name
    assert_match(/Move drafted Pokémon to the first boxes and undrafted ones to the last boxes\?/, screen.shown[1][0])

    screen = PokemonStorageScreen.new(storage, [7, 0])   # Sort by Draft, then Yes
    screen.pbBoxCommands(0)
    assert_equal 'p1', storage[0, 0].name
    assert_equal 'z1', storage[2, 0].name
    assert_equal 1, screen.scene.refreshed
    assert_equal ["Sorted 1 drafted and 1 undrafted Pokémon."], screen.messages
  end

  def test_sort_by_draft_refuses_while_a_pokemon_is_held_or_selected
    storage = PokemonStorage.new(2)
    storage[1, 0] = mon('p1', :PIKACHU)
    screen = PokemonStorageScreen.new(storage, [7])
    screen.held = mon('held', :ZUBAT)
    screen.pbBoxCommands(0)
    assert_equal ["Put down the Pokémon you're holding first."], screen.messages
    screen = PokemonStorageScreen.new(storage, [7])
    screen.scene.multi = [[1, 0]]
    screen.pbBoxCommands(0)
    assert_equal ["Deselect your Pokémon first."], screen.messages
    assert_equal 'p1', storage[1, 0].name
  end

  def test_no_menu_entry_without_a_draft_or_with_the_setting_off
    DraftRoster.force = false
    screen = PokemonStorageScreen.new(PokemonStorage.new(2), [-1])
    screen.pbBoxCommands(0)
    refute_includes screen.shown[0][1], "Sort by Draft"
    DraftRoster.force = true
    with_setting(:draft_boxes, false) do
      screen = PokemonStorageScreen.new(PokemonStorage.new(2), [-1])
      screen.pbBoxCommands(0)
      refute_includes screen.shown[0][1], "Sort by Draft"
    end
  end
end
