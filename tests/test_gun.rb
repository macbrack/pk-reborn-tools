require_relative 'support/game'

# The parts of the game's classes the Gun depends on (Scripts/Bag.rb, Items.rb, ItemEffects.rb, Battle.rb, Save.rb).
class ItemData
  attr_reader :flags
  def initialize(sym, data); @flags = data; end
  def checkFlag?(k); @flags[k]; end
end
Cache = Struct.new(:items)
$cache = Cache.new({})

module ItemHandlers
  class Table
    def add(item, handler); (@h ||= {})[item] = handler; end
    def [](item); (@h ||= {})[item]; end
  end
  BattleUseOnBattler = Table.new
  UseInBattle = Table.new
  UseFromBag = Table.new
end

def pbPocketNames; %w[x Items Medicine Balls TMs Berries Crystals Favorites Key]; end
def pbGetPocket(item); $cache.items[item].checkFlag?(:battleitem) ? 2 : 1; end

class PokemonBag
  attr_accessor :registeredItems, :favoriteItems, :contents
  def initialize; @pockets = Array.new(9) { [] }; @contents = {}; @registeredItems = []; @favoriteItems = []; end
  def pockets; @pockets; end
  def pbQuantity(i); @contents[i].nil? ? 0 : @contents[i]; end
  def pbStoreItem(item, qty = 1)
    $cache.items[item] ||= ItemData.new(item, {})
    @contents[item] = 0 if @contents[item].nil?
    @pockets[pbGetPocket(item)].push(item) if @contents[item] == 0
    @contents[item] = [999, @contents[item] + qty].min
    true
  end
end

class PokemonBag_Scene
  attr_reader :started
  def pbStartScene(bag); @started = bag.pbQuantity(:GUN); end
end

module PokeBattle_BattleCommon
  attr_reader :shown
  def pbStorePokemon(pokemon); (@stored ||= []) << pokemon; end
  def stored; @stored || []; end
  def pbDisplayPaused(m); (@shown ||= []) << m; end
end

Mon = Struct.new(:name)
Move = Struct.new(:move, :basedamage, :category, :type) do
  def betterCategory(user, type); category; end
end
class Foe
  attr_reader :pokemon, :hp, :index, :battle
  attr_accessor :boss, :sos, :fainted, :opposing, :moves, :types
  def initialize(battle, index, hp, name = "Foe")
    @battle = battle; @index = index; @hp = hp; @pokemon = Mon.new(name); @moves = []; @types = []
  end
  def name; pokemon.name; end
  def hasType?(t); types.include?(t); end
  def isbossmon; boss; end
  def issossmon; sos; end
  def isFainted?; fainted || @hp <= 0; end
  def pbThis(lower = false); lower ? "the wild #{pokemon.name}" : "The wild #{pokemon.name}"; end
  def pbReduceHP(amt, anim = false, emercheck = true); @hp -= amt; (@calls ||= []) << [amt, anim, emercheck]; amt; end
  def calls; @calls; end
  def pbOpposing1; opposing[0]; end
  def pbOpposing2; opposing[1]; end
end

class FakeScene
  attr_reader :shown, :animated
  attr_accessor :picked
  def initialize; @shown = []; @animated = []; end
  def pbDisplay(m); @shown << m; end
  def pbDamageAnimation(m, e); @animated << m; end
  def pbChooseBallTarget(i); picked; end
end

class PokeBattle_Battle
  attr_accessor :opponent, :online, :battlers
  attr_reader :scene, :said
  def initialize; @scene = FakeScene.new; @said = []; @opponent = nil; end
  def isOnline?; online; end
  def pbPlayer; Struct.new(:name).new("Ash"); end
  def pbOwnedByPlayer?(i); i.even?; end
  def pbCanChooseMove?(i, m, show, flags = {}); !@battlers[i].moves[m].nil?; end
  def pbAutoChooseMove(i, show = true); @struggled = i; true; end
  attr_accessor :decision, :cantescape
  def pbRun(i, during = false); @asked_run = true; 0; end
  attr_reader :asked_run
  def pbSEPlay(*); end
  attr_reader :struggled
  def pbDisplayBrief(m); @said << m; end
  def pbDisplay(m); @said << m; end
  include PokeBattle_BattleCommon
end

# Two stand-ins for what saveNew and makeSaveHash write: the Gun must be absent while they run.
class PokemonGlobalMetadata; end
Trainer = Struct.new(:party) do
  def pokemonCount; party.length; end
end
class Pal
  attr_accessor :name, :happiness
  def initialize(name, happiness = 70, egg = false); @name = name; @happiness = happiness; @egg = egg; end
  def isEgg?; @egg; end
end
$said = []
$waited = 0
$answers = []
$picks = []
module Kernel
  def self.pbMessage(m, commands = nil, cancel = 0); $said << m; commands ? $answers.shift : 0; end
  def self.pbPokerus?; false; end
end
def pbFadeOutIn(z); yield; end
def pbWait(n); $waited += n; end
def pbSEPlay(*); end
def pbPlayBuzzerSE; $said << :buzzer; end
class PokemonScreen_Scene; end
class PokemonScreen
  def initialize(scene, party); @party = party; end
  def pbStartScene(help, double); $said << help; end
  def pbChoosePokemon; $picks.shift; end
  def pbDisplay(t); $said << t; end
  def pbEndScene; end
end
$written = []
$encounters = []
def pbBattleOnStepTaken; $encounters << Gun.random?; end
def pbEncounter(type); $encounters << Gun.random?; true; end
def saveNew; $written << $PokemonBag.pbQuantity(:GUN); true; end
def makeSaveHash; $written << $PokemonBag.pockets.flatten.include?(:GUN); "hash"; end

load_core
load_mod('zzzz_gun')

class GunTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $PokemonBag = PokemonBag.new
    $written.clear
    $said.clear
    $waited = 0
    $answers.clear
    $picks.clear
    $PokemonGlobal = PokemonGlobalMetadata.new
    @pals = [Pal.new('Pip', 200), Pal.new('Egg', 0, true), Pal.new('Max', 255)]
    $Trainer = Trainer.new(@pals)
    @battle = PokeBattle_Battle.new
    @foe = Foe.new(@battle, 1, 200)
    @dead = Foe.new(@battle, 3, 0); @dead.fainted = true
    @foe.opposing = [@foe, @dead]
    @me = Foe.new(@battle, 0, 50, "Mine")
    @me.opposing = [@foe, @dead]
    @battle.battlers = [@me, @foe, nil, @dead]
  end

  def check(battler = @me, random: true)
    run = -> { ItemHandlers::BattleUseOnBattler[:GUN].call(:GUN, battler, @battle.scene) }
    random ? Gun.random_encounter(&run) : run.call
  end
  def fire(battler = @me); ItemHandlers::UseInBattle[:GUN].call(:GUN, battler, @battle); end

  def test_the_item_is_registered_as_a_free_unsellable_battle_item
    data = $cache.items[:GUN]
    assert_equal "Gun", data.flags[:name]
    assert_equal "Go ahead. Try it.", data.flags[:desc]
    assert data.checkFlag?(:battleitem) && data.checkFlag?(:repeatableUse) && data.checkFlag?(:noUse)
    assert_equal 0, data.flags[:price]
  end

  def test_the_bag_gets_the_gun_when_it_opens_and_only_one
    scene = PokemonBag_Scene.new
    scene.pbStartScene($PokemonBag)
    assert_equal 1, scene.started
    scene.pbStartScene($PokemonBag)
    assert_equal 1, $PokemonBag.pbQuantity(:GUN)
    assert_equal [:GUN], $PokemonBag.pockets[8]
    assert_empty $PokemonBag.pockets[2]
  end

  def test_a_shot_takes_99_percent_of_the_hp_left_and_never_faints
    assert check
    fire
    assert_equal 2, @foe.hp
    assert_equal [[198, true, false]], @foe.calls
    assert_equal [@foe], @battle.scene.animated
    assert_equal 1, $PokemonBag.pbQuantity(:GUN)   # never runs out
    [1, 2, 7, 100, 101, 250, 999].each { |hp| assert_operator hp - hp * 99 / 100, :>=, 1 }
  end

  def test_the_gun_comes_back_when_the_bag_used_it_up
    $PokemonBag.pbStoreItem(:GUN)
    $PokemonBag.contents[:GUN] = 0
    $PokemonBag.pockets[8].delete(:GUN)
    check
    assert_equal 1, $PokemonBag.pbQuantity(:GUN)
  end

  def test_refuses_in_trainer_battles
    @battle.opponent = Object.new
    refute check
    assert_equal ["The Gun can't be used against a Trainer's Pokémon."], @battle.scene.shown
    assert_equal 1, $PokemonBag.pbQuantity(:GUN)
    fire
    assert_equal 200, @foe.hp
  end

  def test_refuses_where_the_game_blocks_catching_online_and_for_bosses_and_sos
    $game_switches[:No_Catching] = true
    refute check
    $game_switches[:No_Catching] = false
    @battle.online = true
    refute check
    @battle.online = false
    @foe.boss = true
    refute check
    @foe.boss = false
    @foe.sos = true
    refute check
    assert_equal 4, @battle.scene.shown.length
    @foe.sos = false
    assert check
  end

  def test_static_encounters_are_refused
    refute check(random: false)
    assert_equal ["The Gun only works on wandering wild Pokémon."], @battle.scene.shown
    assert_equal 200, @foe.hp
  end

  def test_the_games_own_encounter_entry_points_count_as_wandering
    $encounters.clear
    pbBattleOnStepTaken
    assert_equal true, pbEncounter(1)
    assert_equal [true, true], $encounters
    refute Gun.random?
    pbEncounter(1) rescue nil
    refute Gun.random?
  end

  def test_a_nearly_dead_target_is_refused
    @foe = Foe.new(@battle, 1, 1)
    @me.opposing = [@foe, @dead]
    refute check
    assert_equal ["The wild Foe is too weak to shoot."], @battle.scene.shown
  end

  def test_two_foes_are_refused_like_a_poke_ball
    other = Foe.new(@battle, 3, 80, "Other")
    @me.opposing = [@foe, other]
    refute check
    assert_equal ["It's impossible to aim when there are two Pokémon!"], @battle.scene.shown
    assert_equal 200, @foe.hp
  end

  def test_a_fainted_second_foe_leaves_one_target
    assert check
    fire
    assert_equal 2, @foe.hp
  end

  def test_no_target_is_refused
    @foe.fainted = true
    refute check
    assert_equal ["But there was no target..."], @battle.scene.shown
  end

  def test_catching_a_shot_pokemon_stores_nothing_and_says_so
    check
    fire
    @battle.pbStorePokemon(@foe.pokemon)
    assert_empty @battle.stored
    assert_includes @battle.shown, "Foe died of its gunshot wounds."
  end

  def test_catching_an_unshot_pokemon_is_unchanged
    other = Mon.new("Other")
    @battle.pbStorePokemon(other)
    assert_equal [other], @battle.stored
    check
    fire
    @battle.pbStorePokemon(other)
    assert_equal [other, other], @battle.stored
  end

  def test_the_mark_stays_with_the_pokemon_into_a_later_battle
    check
    fire
    later = PokeBattle_Battle.new
    later.pbStorePokemon(@foe.pokemon)
    assert_empty later.stored
    assert_includes later.shown, "Foe died of its gunshot wounds."
  end

  def test_saves_hold_no_gun_and_the_bag_is_exactly_as_it_was_after
    $PokemonBag.pbStoreItem(:POTION)
    $PokemonBag.pockets[8].unshift(:CHARM)
    $PokemonBag.pockets[8].push(:LATER)
    $PokemonBag.pbStoreItem(:GUN)
    $PokemonBag.pockets[8].insert(1, $PokemonBag.pockets[8].delete(:GUN))
    $PokemonBag.registeredItems.push(:POTION, :GUN)
    $PokemonBag.favoriteItems << :GUN
    before = [$PokemonBag.pockets.map(&:dup), $PokemonBag.contents.dup, $PokemonBag.registeredItems.dup, $PokemonBag.favoriteItems.dup]
    saveNew
    assert_equal "hash", makeSaveHash
    assert_equal [0, false], $written
    assert_equal before, [$PokemonBag.pockets, $PokemonBag.contents, $PokemonBag.registeredItems, $PokemonBag.favoriteItems]
  end

  def test_saving_without_a_gun_leaves_the_bag_alone
    saveNew
    assert_equal [0], $written
    assert_equal 0, $PokemonBag.pbQuantity(:GUN)
    refute $PokemonBag.contents.key?(:GUN)
  end

  def shoot
    check
    fire
  end

  def can(index = 0, slot = 0)
    @battle.pbCanChooseMove?(index, slot, true)
  end

  def test_pity_refuses_damaging_moves_against_a_shot_foe_and_says_so
    @me.moves = [Move.new(:TACKLE, 40, :physical), Move.new(:SEISMICTOSS, 1, :physical), Move.new(:GROWL, 0, :status)]
    shoot
    refute can(0, 0)
    refute can(0, 1)
    assert can(0, 2)
    assert_equal ["The wild Mine can't bring itself to hurt the wounded Foe!"] * 2, @battle.shown.grep(/bring itself/)
  end

  def test_pity_also_covers_status_moves_that_wear_it_down_or_call_other_moves
    names = Gun::PITY_STATUS + Gun::PITY_CALLERS
    @me.moves = names.map { |m| Move.new(m, 0, :status) }.first(4)
    shoot
    4.times { |i| refute can(0, i), names[i].to_s }
    @me.moves = [Move.new(:CURSE, 0, :status), Move.new(:SWORDSDANCE, 0, :status), Move.new(:WILLOWISP, 0, :status)]
    assert can(0, 0)
    @me.types = [:GHOST]
    refute can(0, 0)
    assert can(0, 1)
  end

  def test_no_pity_without_a_shot_for_unshot_foes_or_for_other_trainers
    @me.moves = [Move.new(:TACKLE, 40, :physical)]
    assert can
    shoot
    refute can
    ally = Foe.new(@battle, 2, 50, "Partner")   # odd/even: index 2 is the player's side, 1 and 3 are not
    ally.moves = [Move.new(:TACKLE, 40, :physical)]
    ally.opposing = [@foe, @dead]
    @battle.battlers = [@me, @foe, ally, @dead]
    refute can(2)
    @foe.moves = [Move.new(:TACKLE, 40, :physical)]
    assert can(1)   # the wild foe's own moves are untouched
  end

  def test_a_failed_base_check_stays_failed
    @me.moves = []
    shoot
    refute can
  end

  def test_pity_replaces_struggle_when_no_move_is_left
    @me.moves = [Move.new(:TACKLE, 40, :physical)]
    shoot
    refute @battle.pbAutoChooseMove(0)
    assert_nil @battle.struggled
    assert_includes @battle.shown, "The wild Mine can't bring itself to hurt the wounded Foe!"
  end

  def test_struggle_is_untouched_without_a_shot_foe
    @me.moves = []
    assert @battle.pbAutoChooseMove(0)
    assert_equal 0, @battle.struggled
  end

  def test_running_from_a_shot_foe_always_works_even_when_trapped
    @me.moves = [Move.new(:TACKLE, 40, :physical)]
    shoot
    assert_equal 1, @battle.pbRun(0)
    assert_equal 3, @battle.decision
    refute @battle.asked_run   # the game's own trap and Speed checks were never consulted
    assert_includes @battle.shown, "Got away safely!"
  end

  def test_running_from_an_unshot_foe_is_left_to_the_game
    assert_equal 0, @battle.pbRun(0)
    assert @battle.asked_run
    assert_nil @battle.decision
  end

  def test_scripted_no_escape_battles_still_refuse
    shoot
    @battle.cantescape = true
    assert_equal 0, @battle.pbRun(0)
    @battle.cantescape = false
    $game_switches[:Never_Escape] = true
    assert_equal 0, @battle.pbRun(0)
  end

  def test_forced_run_checks_and_the_foes_own_flight_are_untouched
    shoot
    assert_equal 0, @battle.pbRun(0, true)
    assert_equal 0, @battle.pbRun(1)   # the wild foe's side has no shot foe facing it
  end

  def use_in_field; ItemHandlers::UseFromBag[:GUN].call(:GUN); end

  def test_using_the_gun_in_the_field_keeps_the_bag_open_and_the_gun
    $answers << 2
    assert_equal 1, use_in_field
    assert_equal ["Shoot what?"], $said
  end

  def test_the_sky_gives_a_pidgey_after_a_long_pause
    $answers << 0
    use_in_field
    assert_operator $waited, :>=, 120
    assert_equal ["Shoot what?", "You aim the Gun at the sky...", "Something small tumbles out of the sky and lands at your feet.",
                  "It's a Pidgey.", "...It had a family."], $said
  end

  def test_a_party_pokemon_wags_its_tail_and_gains_one_friendship
    $answers << 1
    $picks << 0
    use_in_field
    assert_equal ["You aim the Gun at Pip...", "Pip looks up at you and wags its tail.", "You put the Gun away.", "You feel terrible."], $said.last(4)
    assert_equal 201, @pals[0].happiness
  end

  def test_friendship_stops_at_its_cap_and_nothing_else_changes
    $answers << 1
    $picks << 2
    use_in_field
    assert_equal 255, @pals[2].happiness
    assert_equal 3, $Trainer.party.length
  end

  def test_eggs_cannot_be_aimed_at_and_backing_out_does_nothing
    $answers << 1
    $picks.push(1, -1)
    use_in_field
    assert_equal [:buzzer, "You can't aim at an Egg."], $said.last(2)
    assert_equal 0, @pals[1].happiness
    refute_includes $said, "You feel terrible."
  end

  def test_an_empty_party_is_told_so
    $Trainer.party.clear
    $answers << 1
    use_in_field
    assert_equal "There is no Pokémon.", $said.last
  end

  def test_only_wild_shots_count_for_the_nurse
    $answers << 0
    use_in_field
    assert_equal 0, Gun.shots_fired
    check
    fire
    check
    fire
    assert_equal 2, Gun.shots_fired
  end

  def test_the_nurse_stays_quiet_until_a_wild_pokemon_has_been_shot
    30.times { Kernel.pbPokerus? }
    assert_empty $said
  end

  def test_the_nurse_now_and_then_warns_about_the_maniac
    check
    fire
    srand(1)
    heals = 90
    heals.times { Kernel.pbPokerus? }
    lines = $said.select { |m| Gun::NURSE_LINES.include?(m) }
    assert_operator lines.length, :>, 10
    assert_operator lines.length, :<, 50
    assert_equal false, Kernel.pbPokerus?
  end

  def test_the_shot_count_survives_a_save_without_the_mod
    check
    fire
    copy = Marshal.load(Marshal.dump($PokemonGlobal))
    assert_equal 1, copy.gun_shots
    assert_equal 1, copy.instance_variable_get(:@gun_shots)
  end

  def test_a_soft_reset_does_not_loop
    2.times { load_mod('zzzz_gun') }
    saveNew
    check
    fire
    assert_equal 2, @foe.hp
    assert_equal [0], $written
  end

  def test_turned_off_in_the_settings_the_bag_takes_the_gun_out_and_the_nurse_is_quiet
    scene = PokemonBag_Scene.new
    scene.pbStartScene($PokemonBag)
    check
    fire
    with_setting(:gun, false) do
      scene.pbStartScene($PokemonBag)
      assert_equal 0, $PokemonBag.pbQuantity(:GUN)
      assert_empty $PokemonBag.pockets[8]
      $said.clear
      30.times { Kernel.pbPokerus? }
      assert_empty $said
    end
    scene.pbStartScene($PokemonBag)
    assert_equal 1, $PokemonBag.pbQuantity(:GUN), "back when turned on again"
  end
end
