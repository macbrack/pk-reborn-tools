# Stand-in for the game's Kernel.pbReceiveItem.
require_relative 'support/game'

Map = Struct.new(:map_id)
$received = []
module Kernel
  def self.pbReceiveItem(item, quantity = 1, plural = nil)
    $received << [item, quantity, plural]
    true
  end
end

MOD = File.join(ROOT, 'patch/Mods/zzzz_candy_multiplier.rb')
load MOD

class CandyMultiplierTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $game_map = Map.new(38)
    $received.clear
  end

  def test_grand_hall_trainer_bonus_is_multiplied_for_every_size
    { EXPCANDYXS: 1, EXPCANDYS: 2, EXPCANDYM: 5, EXPCANDYL: 6, EXPCANDYXL: 12 }.each do |item, n|
      $received.clear
      Kernel.pbReceiveItem(item, n, "Exp. Candies")
      assert_equal [[item, n * 20, "Exp. Candies"]], $received
    end
  end

  def test_sunkern_gift_is_multiplied
    Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
    assert_equal [[:EXPCANDYS, 60, "Exp. Candies S"]], $received
  end

  def test_single_candy_is_multiplied
    Kernel.pbReceiveItem(:EXPCANDYXS)
    assert_equal 20, $received.last[1]
  end

  def test_other_items_in_grand_hall_unchanged
    Kernel.pbReceiveItem(:POTION)
    assert_equal [[:POTION, 1, nil]], $received
  end

  def test_candies_on_other_maps_unchanged
    [29, 37, 179].each do |id|
      $game_map = Map.new(id)
      Kernel.pbReceiveItem(:EXPCANDYS, 5, "Exp. Candies S")
    end
    assert_equal [5, 5, 5], $received.map { |r| r[1] }
  end

  def test_randomized_challenge_unchanged
    $game_switches[:Randomized_Challenge] = true
    Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
    assert_equal 3, $received.last[1]
  end

  def test_no_map_loaded_unchanged
    $game_map = nil
    Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
    assert_equal 3, $received.last[1]
  end

  def test_loading_twice_does_not_stack
    load MOD
    Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
    assert_equal 60, $received.last[1]
  end

  # An F12 soft reset runs every script again in the same Ruby: the game defines pbReceiveItem
  # again, its randomizer takes an unguarded alias of it and wraps it (Scripts/Field.rb and
  # Scripts/Randomizer/RandomizerUtils.rb), then the mod loads again.
  def test_soft_reset_does_not_loop_or_stack
    3.times do
      eval(<<~GAME, TOPLEVEL_BINDING)
        def Kernel.pbReceiveItem(item, quantity = 1, plural = nil)
          $received << [item, quantity, plural]
          true
        end
        Kernel.singleton_class.send(:alias_method, :__hr_receiveItem, :pbReceiveItem)
        def Kernel.pbReceiveItem(item, quantity = 1, plural = nil)
          __hr_receiveItem(item, quantity, plural)
        end
      GAME
      load MOD
      $received.clear
      Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
      Kernel.pbReceiveItem(:TM34)
      assert_equal [[:EXPCANDYS, 60, "Exp. Candies S"], [:TM34, 1, nil]], $received
    end
  end
end
