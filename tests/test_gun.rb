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
end

class PokemonBag
  attr_accessor :registeredItems, :favoriteItems, :contents
  def initialize; @pockets = Array.new(9) { [] }; @contents = {}; @registeredItems = []; @favoriteItems = []; end
  def pockets; @pockets; end
  def pbQuantity(i); @contents[i].nil? ? 0 : @contents[i]; end
  def pbStoreItem(item, qty = 1)
    $cache.items[item] ||= ItemData.new(item, {})
    @contents[item] = 0 if @contents[item].nil?
    @pockets[$cache.items[item].checkFlag?(:battleitem) ? 2 : 1].push(item) if @contents[item] == 0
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
class Foe
  attr_reader :pokemon, :hp, :index, :battle
  attr_accessor :boss, :sos, :fainted, :opposing
  def initialize(battle, index, hp, name = "Foe")
    @battle = battle; @index = index; @hp = hp; @pokemon = Mon.new(name)
  end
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

class FakeBattle
  attr_accessor :opponent, :online, :battlers
  attr_reader :scene, :said
  def initialize; @scene = FakeScene.new; @said = []; @opponent = nil; end
  def isOnline?; online; end
  def pbPlayer; Struct.new(:name).new("Ash"); end
  def pbDisplayBrief(m); @said << m; end
  def pbDisplay(m); @said << m; end
  include PokeBattle_BattleCommon
end

# Two stand-ins for what saveNew and makeSaveHash write: the Gun must be absent while they run.
$written = []
def saveNew; $written << $PokemonBag.pbQuantity(:GUN); true; end
def makeSaveHash; $written << $PokemonBag.pockets.flatten.include?(:GUN); "hash"; end

load_core
load_mod('zzzz_gun')

class GunTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $PokemonBag = PokemonBag.new
    $written.clear
    @battle = FakeBattle.new
    @foe = Foe.new(@battle, 1, 200)
    @dead = Foe.new(@battle, 3, 0); @dead.fainted = true
    @foe.opposing = [@foe, @dead]
    @me = Foe.new(@battle, 0, 50, "Mine")
    @me.opposing = [@foe, @dead]
    @battle.battlers = [@me, @foe, nil, @dead]
  end

  def check(battler = @me); ItemHandlers::BattleUseOnBattler[:GUN].call(:GUN, battler, @battle.scene); end
  def fire(battler = @me); ItemHandlers::UseInBattle[:GUN].call(:GUN, battler, @battle); end

  def test_the_item_is_registered_as_a_free_unsellable_battle_item
    data = $cache.items[:GUN]
    assert_equal "Gun", data.flags[:name]
    assert data.checkFlag?(:battleitem) && data.checkFlag?(:repeatableUse) && data.checkFlag?(:noUse)
    assert_equal 0, data.flags[:price]
  end

  def test_the_bag_gets_the_gun_when_it_opens_and_only_one
    scene = PokemonBag_Scene.new
    scene.pbStartScene($PokemonBag)
    assert_equal 1, scene.started
    scene.pbStartScene($PokemonBag)
    assert_equal 1, $PokemonBag.pbQuantity(:GUN)
    assert_equal [:GUN], $PokemonBag.pockets[2]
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
    $PokemonBag.pockets[2].delete(:GUN)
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
    later = FakeBattle.new
    later.pbStorePokemon(@foe.pokemon)
    assert_empty later.stored
    assert_includes later.shown, "Foe died of its gunshot wounds."
  end

  def test_saves_hold_no_gun_and_the_bag_is_exactly_as_it_was_after
    $PokemonBag.pbStoreItem(:POTION)
    $PokemonBag.pockets[2].unshift(:ANTIDOTE)
    $PokemonBag.pbStoreItem(:GUN)
    $PokemonBag.pockets[2].insert(1, $PokemonBag.pockets[2].delete(:GUN))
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

  def test_a_soft_reset_does_not_loop
    2.times { load_mod('zzzz_gun') }
    saveNew
    check
    fire
    assert_equal 2, @foe.hp
    assert_equal [0], $written
  end
end
