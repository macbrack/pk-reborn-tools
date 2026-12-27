require_relative 'support/game'

ITEM_NAMES = { BLUEORB: "Blue Orb", REDORB: "Red Orb", ZCRYS: "Z", MAIL: "Mail", BERRY: "Berry", PLATE: "Plate" }.freeze
def getItemName(item); ITEM_NAMES.fetch(item); end
def pbIsZCrystal?(item); item == :ZCRYS; end

class Mon
  attr_accessor :name, :species, :item, :mail, :form, :ability, :originalAbility, :egg, :zmoves
  def initialize(name, species = :EEVEE, item = nil, egg: false)
    @name = name; @species = species; @item = item; @egg = egg; @form = 0; @ability = :A; @mail = nil
  end
  def isEgg?; @egg; end
  def setItem(value); @item = value; @zmoves = nil unless value == :ZCRYS; end
  # Form follows the held plate, like the game's getForm.
  def getForm(_pkmn); @item == :PLATE ? 1 : 0; end
  def getAbilityList; [:A, :B]; end
  def initAbility; @ability = :B; end
end

class PokemonScreen_Scene
  attr_reader :shown, :messages, :refreshed, :picks
  def initialize(picks, answers)
    @picks = picks; @answers = answers; @shown = []; @messages = []; @refreshed = []; @pre = []
  end
  def pbShowCommands(help, commands, index = 0); @shown << commands; @answers.shift; end
  def pbSetHelpText(t); end
  def pbPreSelect(i); @pre << i; end
  def pbChoosePokemon(switching = false); @picks.shift; end
  def pbDisplay(text); @messages << text; end
  def pbRefreshSingle(i); @refreshed << i; end
end

class PokemonScreen
  attr_reader :ran
  def initialize(scene, party); @scene = scene; @party = party; @scene_ = scene; end

  # The game's menu (Scripts/Party.rb itemMenu): its Cancel (3) and unknown answers do nothing.
  def itemMenu(pkmnid, pkmn)
    @scene = @scene_
    command = @scene.pbShowCommands("Do what with an item?", [_INTL("Use"), _INTL("Give"), _INTL("Take"), _INTL("Cancel")])
    @ran = command
  end
end

class Storage
  def initialize(boxes, party); @boxes = boxes; @party = party; end
  attr_reader :party
  def [](box, index); box == -1 ? @party[index] : @boxes[box][index]; end
end

def pbItemIconFile(item); "Icons/#{item}"; end

class IconSprite
  attr_accessor :x, :y, :z, :visible, :bitmap_name
  def initialize(x, y, viewport); @x = x; @y = y; @viewport = viewport; @disposed = false; @visible = true; end
  def setBitmap(name); @bitmap_name = name; end
  def dispose; @disposed = true; end
  def disposed?; @disposed; end
end

class Hand
  attr_reader :bitmap
  def changeBitmap(name); @bitmap = name; end
end

# The game's PokemonBoxArrow (Scripts/Storage.rb): update redraws the hand each frame.
class PokemonBoxArrow
  attr_accessor :x, :y, :z, :visible, :quickswap
  attr_reader :viewport, :handsprite
  def initialize; @viewport = :arrowviewport; @x = 100; @y = 50; @z = 2; @visible = true; @handsprite = Hand.new; @frames = 0; end
  def update; @frames += 1; @handsprite.changeBitmap("point1"); end
end

class BoxScene
  attr_reader :hard_refreshed, :seen
  def initialize(picks)
    @picks = picks; @hard_refreshed = 0; @seen = []
    @sprites = { "arrow" => PokemonBoxArrow.new }
  end

  # One frame of the box, then the pick: what the player sees while choosing.
  def pbSelectBox(_party)
    arrow = @sprites["arrow"]
    arrow.update
    icon = ItemMove.carried
    @seen << [icon && [icon.bitmap_name, icon.x, icon.y, icon.z, icon.visible], arrow.handsprite.bitmap]
    @picks.shift
  end
  def pbHardRefresh; @hard_refreshed += 1; end
end

# The game's PokemonStorageScreen#pbItem for a Pokémon that holds something (Scripts/Storage.rb).
class PokemonStorageScreen
  attr_reader :scene, :storage, :messages, :asked, :taken
  def initialize(scene, storage, answers); @scene = scene; @storage = storage; @answers = answers; @messages = []; @asked = []; end
  def pbShowCommands(text, commands); @asked << [text, commands]; @answers.shift; end
  def pbDisplay(text); @messages << text; end

  def pbConfirm(str); pbShowCommands(str, %w[Yes No]) == 0; end

  def pbItem(selected, heldpoke)
    pokemon = heldpoke || @storage[selected[0], selected[1]]
    return unless pokemon.item
    if pbConfirm(_INTL("Take this {1}?", getItemName(pokemon.item)))
      @taken = pokemon.item
      pokemon.setItem(nil)
    end
  end
end

load_core
load_mod('zzzz_item_move')

class ItemMoveTest < Minitest::Test
  def open_menu(party, from, picks, answer = 3)
    scene = PokemonScreen_Scene.new(picks, [answer])
    screen = PokemonScreen.new(scene, party)
    screen.itemMenu(from, party[from])
    [scene, screen]
  end

  def setup
    @a = Mon.new("A", :EEVEE, :BERRY)
    @b = Mon.new("B")
    @c = Mon.new("C", :EEVEE, :PLATE)
    @party = [@a, @b, @c]
  end

  def test_move_entry_sits_above_cancel_and_the_games_own_entries_are_untouched
    scene, screen = open_menu(@party, 0, [], 0)
    assert_equal [["Use", "Give", "Take", "Move", "Cancel"]], scene.shown
    assert_equal 0, screen.ran
  end

  def test_picking_move_answers_cancel_to_the_game
    _, screen = open_menu(@party, 0, [-1], 3)
    assert_equal 4, screen.ran
  end

  def test_other_command_lists_are_left_alone
    scene = PokemonScreen_Scene.new([], [1])
    assert_equal 1, scene.pbShowCommands("x", %w[Use Give Take Cancel]) # no menu open: no context
    assert_equal [%w[Use Give Take Cancel]], scene.shown
  end

  def test_context_is_cleared_after_the_menu
    open_menu(@party, 0, [], 3)
    assert_nil ItemMove.screen
  end

  def test_moves_item_to_an_empty_holder
    scene, = open_menu(@party, 0, [1], 3)
    assert_nil @a.item
    assert_equal :BERRY, @b.item
    assert_equal [0, 1, 2], scene.refreshed
  end

  def test_swaps_when_the_other_holds_an_item
    scene, = open_menu(@party, 0, [2], 3)
    assert_equal :PLATE, @a.item
    assert_equal :BERRY, @c.item
    assert_match(/swapped items/, scene.messages.last)
  end

  def test_form_follows_the_item_on_both_sides
    open_menu(@party, 2, [0], 3)   # C's plate goes to A, A's berry to C
    assert_equal 1, @a.form
    assert_equal 0, @c.form
    assert_equal :B, @a.ability
  end

  def test_nothing_is_lost_or_duplicated
    before = @party.map(&:item).sort_by(&:to_s)
    open_menu(@party, 0, [2], 3)
    assert_equal before, @party.map(&:item).sort_by(&:to_s)
  end

  def test_holder_with_nothing_to_move
    scene, = open_menu(@party, 1, [0], 3)
    assert_match(/isn't holding anything/, scene.messages.last)
    assert_equal :BERRY, @a.item
  end

  def test_refused_targets_ask_again_and_cancel_leaves_everything
    egg = Mon.new("E", :EEVEE, nil, egg: true)
    @party << egg
    scene, = open_menu(@party, 0, [3, 0, -1], 3)   # egg, itself, then back out
    assert_equal ["Eggs can't hold items.", "Choose a different Pokémon."], scene.messages
    assert_equal :BERRY, @a.item
    assert_nil egg.item
  end

  def test_mail_on_either_side_is_refused
    @b.mail = :letter
    scene, = open_menu(@party, 0, [1, -1], 3)
    assert_equal ["Mail must be removed before holding an item."], scene.messages
    @a.mail = :letter
    scene, = open_menu(@party, 0, [], 3)
    assert_match(/Mail can't be moved/, scene.messages.last)
    assert_equal :BERRY, @a.item
  end

  def test_orbs_stay_with_their_legendary_on_both_sides
    @a.item = :BLUEORB
    scene, = open_menu(@party, 0, [1, -1], 3)
    assert_equal ["The Blue Orb can't be held!"], scene.messages
    kyogre = Mon.new("K", :KYOGRE, :BLUEORB)
    @party << kyogre
    scene, = open_menu(@party, 3, [1, -1], 3)   # Kyogre to Eevee: refused
    assert_equal :BLUEORB, kyogre.item
    @b.item = :REDORB
    scene, = open_menu(@party, 0, [1, -1], 3)   # swap would put the Red Orb on a non-Groudon
    assert_equal :REDORB, @b.item
  end

  def test_z_crystals_are_left_to_the_bag
    @a.item = :ZCRYS
    scene, = open_menu(@party, 0, [], 3)
    assert_match(/Z-Crystals can't be moved/, scene.messages.last)
    @a.item = :BERRY
    @b.item = :ZCRYS
    scene, = open_menu(@party, 0, [1, -1], 3)
    assert_match(/Z-Crystals can't be moved/, scene.messages.last)
    assert_equal [:BERRY, :ZCRYS], [@a.item, @b.item]
  end

  def test_survives_a_reset
    load_mod('zzzz_item_move')
    scene, = open_menu(@party, 0, [1], 3)
    assert_equal [["Use", "Give", "Take", "Move", "Cancel"]], scene.shown
    assert_equal :BERRY, @b.item
  end

  def box(picks, answers, held: nil)
    @storage = Storage.new([[@a, @b, nil, @c]], @party)
    screen = PokemonStorageScreen.new(BoxScene.new(picks), @storage, answers)
    screen.pbItem([0, 0], held)
    screen
  end

  def test_box_take_still_takes
    screen = box([], [0])
    assert_equal :BERRY, screen.taken
    assert_nil @a.item
    assert_equal [["Do what with the Berry?", %w[Take Move Cancel]]], screen.asked
  end

  def test_box_cancel_changes_nothing
    screen = box([], [2])
    assert_nil screen.taken
    assert_equal :BERRY, @a.item
  end

  def test_box_move_swaps_with_a_box_or_party_pokemon
    screen = box([[0, 3]], [1])    # C in the box holds a plate
    assert_equal [:PLATE, :BERRY], [@a.item, @c.item]
    assert_equal 1, screen.scene.hard_refreshed
    assert_nil screen.taken
    screen = box([[-1, 1]], [1])   # B in the party holds nothing
    assert_equal :PLATE, @b.item
  end

  def test_box_picks_that_are_not_a_target_ask_again
    screen = box([[0, 2], [0, 0], [-2, -1], [-4, -1], [0, 1, 2], nil], [1])
    assert_equal ["Choose the Pokémon to move the item to.", "Choose a different Pokémon."], screen.messages.first(2)
    assert_equal :BERRY, @a.item
    assert_nil screen.taken
  end

  def test_box_refusals_come_from_the_same_rules
    egg = Mon.new("E", :EEVEE, nil, egg: true)
    @storage = Storage.new([[@a, egg]], [])
    screen = PokemonStorageScreen.new(BoxScene.new([[0, 1], nil]), @storage, [1])
    screen.pbItem([0, 0], nil)
    assert_includes screen.messages, "Eggs can't hold items."
    assert_equal :BERRY, @a.item
  end

  def test_box_move_from_the_held_pokemon
    screen = box([[0, 1]], [1], held: @c)   # C is in hand, holds a plate; B is empty
    assert_equal :PLATE, @b.item
    assert_nil @c.item
  end

  def test_box_other_questions_pass_through
    screen = PokemonStorageScreen.new(nil, nil, [0])
    assert screen.pbConfirm("Exit from the Box?")
    assert_equal [["Exit from the Box?", %w[Yes No]]], screen.asked
  end

  def test_turned_off_in_the_settings_the_menu_is_the_games
    with_setting(:item_move, false) do
      scene, = open_menu(@party, 0, [], 0)
      assert_equal [["Use", "Give", "Take", "Cancel"]], scene.shown
    end
  end

  def test_turned_off_in_the_settings_the_pc_asks_the_games_own_question
    screen = with_setting(:item_move, false) { box([], [0]) }
    assert_equal [["Take this Berry?", %w[Yes No]]], screen.asked
    assert_equal :BERRY, screen.taken
  end

  def test_the_cursor_carries_the_items_icon_while_choosing
    screen = box([[0, 1], nil], [1])
    assert_equal [[["Icons/BERRY", 100, 66, 1, true], "fist"]], screen.scene.seen.first(1)
    assert_nil ItemMove.carried
  end

  def test_the_normal_cursor_returns_after_a_pick_a_cancel_and_a_refusal
    [[[0, 1]], [nil], [[0, 0], nil]].each do |picks|
      screen = box(picks, [1])
      assert_nil ItemMove.carried
      arrow = screen.scene.instance_variable_get(:@sprites)["arrow"]
      arrow.update
      assert_equal "point1", arrow.handsprite.bitmap
    end
  end

  def test_nothing_is_carried_when_the_move_is_refused_up_front
    @a.mail = :letter
    screen = box([[0, 1]], [1])
    assert_empty screen.scene.seen
    assert_nil ItemMove.carried
  end

  def test_the_icon_is_dropped_when_something_raises
    @storage = Storage.new([[@a, @b]], @party)
    scene = BoxScene.new([])
    scene.define_singleton_method(:pbSelectBox) { |_| raise "boom" }
    screen = PokemonStorageScreen.new(scene, @storage, [1])
    assert_raises(RuntimeError) { screen.pbItem([0, 0], nil) }
    assert_nil ItemMove.carried
  end
end
