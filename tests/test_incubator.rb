# Stand-ins for the game's event choices, storage and Day Care.
require_relative 'support/game'

Reborn = true

class Mon
  attr_accessor :species, :form, :item, :mail, :markings, :iv, :eggsteps, :shiny, :name
  def initialize(species = :GIBLE, eggsteps: 0, shiny: false, iv: [0] * 6, item: nil, mail: nil, markings: 0)
    @species = species; @form = 0; @eggsteps = eggsteps; @shiny = shiny; @iv = iv
    @item = item; @mail = mail; @markings = markings; @name = species.to_s
  end
  def isEgg?; @eggsteps > 0; end
  def isShiny?; @shiny; end
end

class Box
  attr_accessor :name, :slots
  def initialize(name, size = 30); @name = name; @slots = Array.new(size); end
  def length; @slots.length; end
end

class Storage
  attr_reader :boxes
  attr_accessor :currentBox
  def initialize(boxes); @boxes = boxes; @currentBox = 0; end
  def maxBoxes; @boxes.length; end
  def maxPokemon(box); @boxes[box].length; end
  def [](box, i = nil); i.nil? ? @boxes[box] : @boxes[box].slots[i]; end
  def []=(box, i, value); @boxes[box].slots[i] = value; end
  def pbDelete(box, i); @boxes[box].slots[i] = nil; end
  # Same search order as the game's PokemonStorage#pbStoreCaught: the current box, then the
  # boxes after it, then the ones before it, but never the box just before the current one.
  def pbStoreCaught(pkmn)
    (0...maxPokemon(@currentBox)).each { |i| (self[@currentBox, i] = pkmn; return @currentBox) unless self[@currentBox, i] }
    (@currentBox + 1...maxBoxes).to_a.concat((0...@currentBox - 1).to_a).each do |j|
      (0...maxPokemon(j)).each { |i| (self[j, i] = pkmn; return j) unless self[j, i] }
    end
    -1
  end
end

class PokemonGlobalMetadata; end
Trainer = Struct.new(:party)
module Kernel
  def self.script; @script ||= []; end
  def self.log; @log ||= []; end
  def self.shown; @shown ||= []; end
  def self.pbMessage(msg, commands = nil, cancel = 0, skin = nil, default = 0, tts: true)
    log << msg
    shown << [commands, cancel] if commands
    commands ? script.shift : 0
  end
  def self.pbConfirmMessage(msg); log << msg; script.shift == true; end
  def self.pbConfirmMessageSerious(msg); log << msg; script.shift == true; end
end
module Graphics; def self.update; end; end
module PBStuff
  LEGENDARYLIST = [:MEW].freeze
  ULTRABEASTS = [:NIHILEGO].freeze
end
def getMonName(species, form = 0); species.to_s.capitalize; end

$deposited = 2
$compat = 2
$egg_queue = []
def pbDayCareDeposited; $deposited; end
def pbDayCareGetCompat; $compat; end
def addPkmnToPartyOrPC(pokemon); $Trainer.party << pokemon; end
def pbDayCareGenerateEgg; addPkmnToPartyOrPC($egg_queue.shift || Mon.new(eggsteps: 10)); end
$hatched = []
$hatch_animation_calls = 0
def pbHatchAnimation(pokemon); $hatch_animation_calls += 1; true; end
def pbHatch(pokemon); pbHatchAnimation(pokemon); $hatched << pokemon; end

load_core
load_mod('zzzz_incubator_utilities')

class IncubatorUtilitiesTest < Minitest::Test
  def setup
    $game_variables = Hash.new(0)
    $PokemonGlobal = PokemonGlobalMetadata.new
    $Trainer = Trainer.new([])
    $PokemonStorage = Storage.new([Box.new("Box 1"), Box.new("Box 2")])
    $deposited = 2
    $compat = 2
    $egg_queue = []
    $hatched = []
    $hatch_animation_calls = 0
    Kernel.script.clear
    Kernel.log.clear
    Kernel.shown.clear
  end

  def fill(box, count, &block)
    count.times { |i| $PokemonStorage.boxes[box].slots[i] = block.call(i) }
  end

  # --- menu hook ---
  # The game's Interpreter#command_101 sends the event's choices to Kernel.pbMessage as
  # (text, labels, cancelIndex) and stores the answer as the branch; this is the call it makes.
  def incubator_menu(*answers)
    Kernel.script.concat(answers)
    Kernel.pbMessage("What do you want to do?", ["Wait for Egg", "Hatch Eggs", "Cancel"], 3)
  end

  def test_incubator_menu_gets_tools_entry_and_cancel_still_cancels
    assert_equal 2, incubator_menu(3)
    assert_equal [["Wait for Egg", "Hatch Eggs", "Incubator Tools", "Cancel"], 4], Kernel.shown.last
  end

  def test_wait_and_hatch_keep_their_branches
    assert_equal 0, incubator_menu(0)
    assert_equal 1, incubator_menu(1)
    refute_includes Kernel.log, "Incubator tools. What do you want to do?"
  end

  def test_tools_choice_opens_menu_then_ends_the_event_as_cancel
    assert_equal 2, incubator_menu(2, 4) # Incubator Tools, then Cancel inside the tools menu
    assert_includes Kernel.log, "Incubator tools. What do you want to do?"
  end

  def test_other_menus_are_untouched
    Kernel.script << 1
    assert_equal 1, Kernel.pbMessage("Sure?", ["Yes", "No"], 2)
    assert_equal [["Yes", "No"], 2], Kernel.shown.last
    assert_equal 0, Kernel.pbMessage("Just text")
  end

  # Runs only with GAME_DIR set to the Reborn folder: the real event must still offer exactly
  # these labels, or the hook would silently stop matching.
  def test_real_incubator_event_labels
    dir = ENV["GAME_DIR"]
    skip "set GAME_DIR to the Reborn folder to check the real event" unless dir
    labels = nil
    File.binread(File.join(dir, "Data", "Map106.rxdata")).scan(/Wait for Egg.{0,40}Hatch Eggs.{0,40}Cancel/m) { |m| labels = m }
    refute_nil labels
  end

  # --- filter ---
  def test_filter_is_off_by_default_and_toggles
    refute IncubatorUtilities.shiny_filter?
    IncubatorUtilities.toggle_filter
    assert IncubatorUtilities.shiny_filter?
    IncubatorUtilities.toggle_filter
    refute IncubatorUtilities.shiny_filter?
  end

  def test_keep_rules
    plain = Mon.new(eggsteps: 5)
    shiny = Mon.new(eggsteps: 5, shiny: true)
    assert IncubatorUtilities.keep_egg?(plain, false)
    refute IncubatorUtilities.keep_egg?(plain, true)
    assert IncubatorUtilities.keep_egg?(shiny, true)
  end

  # --- breeding ---
  def test_breed_keep_all_stops_at_full_boxes_without_losing_eggs
    fill(0, 30) { Mon.new }
    fill(1, 28) { Mon.new }
    result = IncubatorUtilities.breed(10)
    assert_equal 2, result[:rolled]
    assert_equal 2, result[:kept].length
    assert result[:full]
    assert_nil IncubatorUtilities.first_free_slot
    assert_empty $Trainer.party
  end

  def test_breed_shiny_filter_discards_the_rest
    IncubatorUtilities.toggle_filter
    $egg_queue = [Mon.new(eggsteps: 5), Mon.new(eggsteps: 5, shiny: true), Mon.new(eggsteps: 5)]
    result = IncubatorUtilities.breed(3)
    assert_equal 3, result[:rolled]
    assert_equal 1, result[:kept].length
    assert $PokemonStorage[0, 0].isShiny?
    assert_nil $PokemonStorage[0, 1]
    assert_empty $Trainer.party
  end

  def test_breed_with_no_free_slot_rolls_nothing
    $PokemonStorage.boxes.each { |b| b.slots.fill(Mon.new) }
    result = IncubatorUtilities.breed(5)
    assert_equal 0, result[:rolled]
    assert result[:full]
    assert_empty $Trainer.party
  end

  def test_add_to_party_is_untouched_outside_breeding
    addPkmnToPartyOrPC(Mon.new)
    assert_equal 1, $Trainer.party.length
  end

  def test_breed_menu_refuses_without_two_compatible_pokemon
    $deposited = 1
    IncubatorUtilities.breed_menu
    assert_equal ["There aren't 2 Pokémon in the Day Care."], Kernel.log
    Kernel.log.clear
    $deposited = 2; $compat = 0
    IncubatorUtilities.breed_menu
    assert_equal ["The Pokémon in the Day Care can't breed."], Kernel.log
  end

  # --- hatching ---
  def test_hatch_only_the_chosen_group_and_skip_animation_state_resets
    box_eggs = Array.new(3) { Mon.new(eggsteps: 50) }
    box_eggs.each_with_index { |e, i| $PokemonStorage.boxes[0].slots[i] = e }
    $PokemonStorage.boxes[1].slots[0] = Mon.new(eggsteps: 50)
    $PokemonStorage.boxes[0].slots[5] = Mon.new
    groups = IncubatorUtilities.egg_groups
    assert_equal [["Box 1", 3], ["Box 2", 1]], groups.map { |n, e| [n, e.length] }
    Kernel.script.concat([0, true]) # first group, confirm
    IncubatorUtilities.hatch_menu
    assert_equal box_eggs, $hatched
    assert_equal false, IncubatorUtilities.skip_hatch_animation
    refute box_eggs.any?(&:isEgg?)
    assert $PokemonStorage[1, 0].isEgg?
  end

  def test_hatch_summary_counts_shinies
    $PokemonStorage.boxes[0].slots[0] = Mon.new(eggsteps: 50, shiny: true)
    $PokemonStorage.boxes[0].slots[1] = Mon.new(eggsteps: 50)
    Kernel.script.concat([0, true])
    IncubatorUtilities.hatch_menu
    assert_includes Kernel.log.last, "1 shiny!"
  end

  def test_hatch_confirm_no_hatches_nothing
    $PokemonStorage.boxes[0].slots[0] = Mon.new(eggsteps: 50)
    Kernel.script.concat([0, false])
    IncubatorUtilities.hatch_menu
    assert_empty $hatched
  end

  def test_hatch_with_no_eggs_says_so
    IncubatorUtilities.hatch_menu
    assert_equal ["There are no eggs to hatch."], Kernel.log
  end

  def test_hatch_animation_still_runs_for_the_normal_hatch
    pbHatchAnimation(Mon.new)
    assert_equal 1, $hatch_animation_calls
  end

  def test_turned_off_in_the_settings_the_incubator_menu_is_the_games
    with_setting(:incubator, false) { assert_equal 2, incubator_menu(2) }
    assert_equal [["Wait for Egg", "Hatch Eggs", "Cancel"], 3], Kernel.shown.last
  end
end
