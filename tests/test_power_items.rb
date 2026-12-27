require_relative 'support/game'
require 'tmpdir'

$PokemonGlobal = nil
class PokemonGlobalMetadata; end
Mon = Struct.new(:item, :ev, :pokerusStage)
Battler = Struct.new(:evYield)

# The part of the game's Battle#pbGainEvs (Scripts/Battle.rb) that the mod depends on, with its caps.
class PokeBattle_Battle
  def initialize(yields); @battlers = [Battler.new(yields)]; end

  def pbGainEvs(thispoke, i)
    totalev = thispoke.ev.sum
    evyield = @battlers[i].evYield
    6.times do |k|
      evgain = evyield[k]
      evgain = 0 if %i[POWERWEIGHT POWERBRACER POWERBELT POWERANKLET POWERLENS POWERBAND].include?(thispoke.item)
      evgain += 32 if thispoke.item == %i[POWERWEIGHT POWERBRACER POWERBELT POWERLENS POWERBAND POWERANKLET][k]
      evgain *= 4 if thispoke.pokerusStage >= 1
      next if evgain <= 0
      evgain -= totalev + evgain - 510 if totalev + evgain > 510
      evgain -= thispoke.ev[k] + evgain - 252 if thispoke.ev[k] + evgain > 252
      evgain = 0 if evgain < 0
      thispoke.ev[k] += evgain
      totalev += evgain
    end
  end
end

class PokeBattle_Scene
end
class PokemonBag_Scene
  attr_reader :shown
  def initialize(item); @sprites = { "itemwindow" => Struct.new(:item).new(item) }; @answers = []; end
  def answers(*a); @answers = a; self; end

  def pbShowCommands(help, commands)
    (@shown ||= []) << [help, commands]
    @answers.shift
  end
end

load_core
load_mod('zzzz_power_items')

class PowerItemsTest < Minitest::Test
  def setup
    $PokemonGlobal = PokemonGlobalMetadata.new
    @home = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    RebornSettings.reload
  end

  def teardown
    Dir.chdir(@home)
    FileUtils.rm_rf(@dir)
  end

  def gain(item, yields: [0, 0, 1, 0, 0, 0], ev: [0] * 6, pokerus: 0)
    mon = Mon.new(item, ev, pokerus)
    battle = PokeBattle_Battle.new(yields)
    battle.pbGainEvs(mon, 0)
    [mon, battle]
  end

  def test_default_amount_leaves_the_game_alone
    mon, = gain(:POWERBRACER)
    assert_equal [0, 32, 0, 0, 0, 0], mon.ev
  end

  def test_each_power_item_gives_the_chosen_amount_to_its_own_stat
    PowerItems.amount = 96   # only the Bag's choices are kept
    PowerItems::STAT.each do |item, stat|
      mon, = gain(item)
      assert_equal Array.new(6) { |k| k == stat ? 96 : 0 }, mon.ev, item.to_s
    end
  end

  def test_the_game_still_applies_pokerus_and_the_caps
    PowerItems.amount = 64
    mon, = gain(:POWERLENS, pokerus: 1)
    assert_equal 252, mon.ev[3]   # 64 x 4 is cut to the stat limit
    mon, = gain(:POWERLENS, ev: [252, 252, 0, 0, 0, 0])
    assert_equal 6, mon.ev[3]     # 510 total
  end

  def test_256_fills_one_stat
    PowerItems.amount = 256
    mon, = gain(:POWERBAND)
    assert_equal 252, mon.ev[4]
  end

  def test_item_and_yield_are_put_back
    PowerItems.amount = 8
    mon, battle = gain(:POWERBELT)
    assert_equal :POWERBELT, mon.item
    assert_equal [0, 0, 1, 0, 0, 0], battle.instance_variable_get(:@battlers)[0].evYield
  end

  def test_other_items_and_canon_power_items_are_untouched
    PowerItems.amount = 256
    mon, = gain(:CANONPOWERBRACER)
    assert_equal [0, 0, 1, 0, 0, 0], mon.ev
    mon, = gain(nil)
    assert_equal [0, 0, 1, 0, 0, 0], mon.ev
  end

  def test_menu_adds_ev_boost_only_for_power_items
    scene = PokemonBag_Scene.new(:POWERBRACER).answers(0)
    scene.pbShowCommands("x", ["Use", "Give", "Cancel"])
    assert_equal ["Use", "Give", "EV Boost: 32", "Cancel"], scene.shown[0][1]
    scene = PokemonBag_Scene.new(:POTION).answers(0)
    scene.pbShowCommands("x", ["Use", "Give", "Cancel"])
    assert_equal ["Use", "Give", "Cancel"], scene.shown[0][1]
  end

  def test_choosing_ev_boost_saves_the_amount_and_answers_cancel
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(1, 8)
    answer = scene.pbShowCommands("x", ["Give", "Cancel"])
    assert_equal 2, answer
    assert_equal 256, PowerItems.amount
    assert_equal "EVs per battle from Power items (now 32).", scene.shown[1][0]
    assert_equal "32 (game's default)", scene.shown[1][1][3]
  end

  def test_backing_out_keeps_the_amount
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(1, -1)
    scene.pbShowCommands("x", ["Give", "Cancel"])
    assert_equal 32, PowerItems.amount
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(1, 9)
    scene.pbShowCommands("x", ["Give", "Cancel"])
    assert_equal 32, PowerItems.amount
  end

  def test_other_menu_answers_pass_through
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(0)
    assert_equal 0, scene.pbShowCommands("x", ["Give", "Cancel"])
  end

  def test_the_amount_is_kept_for_every_save
    PowerItems.amount = 64
    assert_equal "power_items = 64", File.readlines(RebornSettings::FILE).last.strip
    RebornSettings.reload
    $PokemonGlobal = PokemonGlobalMetadata.new   # another save
    assert_equal 64, PowerItems.amount
  end

  def test_turned_off_the_game_gives_its_32_and_the_bag_has_no_ev_boost
    RebornSettings.set(:power_items, false)
    mon, = gain(:POWERBRACER)
    assert_equal [0, 32, 0, 0, 0, 0], mon.ev
    scene = PokemonBag_Scene.new(:POWERBRACER).answers(0)
    scene.pbShowCommands("x", ["Use", "Give", "Cancel"])
    assert_equal ["Use", "Give", "Cancel"], scene.shown[0][1]
  end

  def test_an_amount_an_older_save_chose_becomes_the_setting
    $PokemonGlobal.power_item_ev = 128
    mon, = gain(:POWERBRACER)
    assert_equal 128, mon.ev[1]
    assert RebornSettings.chosen?(:power_items)
    RebornSettings.reload
    $PokemonGlobal = PokemonGlobalMetadata.new
    assert_equal 128, PowerItems.amount, "written to the settings file"
  end

  def test_a_setting_already_chosen_wins_over_an_older_save
    PowerItems.amount = 16
    $PokemonGlobal.power_item_ev = 128
    assert_equal 16, PowerItems.amount
  end

  def test_choosing_32_in_the_bag_replaces_an_older_saves_amount
    $PokemonGlobal.power_item_ev = 128
    PowerItems.amount = 32
    assert_equal 32, PowerItems.amount
  end

  def test_a_soft_reset_does_not_loop
    2.times { load_mod('zzzz_power_items') }
    PowerItems.amount = 8
    mon, = gain(:POWERBRACER)
    assert_equal 8, mon.ev[1]
  end
end
