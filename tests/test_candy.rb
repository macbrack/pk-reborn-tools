# Stand-in for the game's Kernel.pbReceiveItem.
require_relative 'support/game'

Map = Struct.new(:map_id)
$received = []
$said = []
BAGMAXPERSLOT = 999
class Bag; attr_accessor :held; def pbQuantity(_); held || 0; end; end
def getItemName(item); item.to_s; end
def _INTL(s, *a); a.each_with_index { |v, i| s = s.gsub("{#{i + 1}}", v.to_s) }; s; end
module Kernel
  def self.pbMessage(text, *); $said << text; end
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
    $PokemonBag = Bag.new
    $received.clear
    $said.clear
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

  # The bag holds 999 of an item and drops the rest without a word (Scripts/Bag.rb, pbStoreItem).
  def test_the_boost_stops_at_the_bags_room_and_says_so
    $PokemonBag.held = 900
    Kernel.pbReceiveItem(:EXPCANDYXL, 12, "Exp. Candies XL")
    assert_equal 99, $received.last[1]
    assert_equal ["Your Bag can't hold more than 999 Exp. Candies XL."], $said
  end

  def test_a_full_bag_never_gets_less_than_the_games_own_amount
    $PokemonBag.held = 999
    Kernel.pbReceiveItem(:EXPCANDYXL, 12, "Exp. Candies XL")
    assert_equal 12, $received.last[1]
    assert_equal 1, $said.length
  end

  def test_no_bag_message_when_everything_fits
    $PokemonBag.held = 759
    Kernel.pbReceiveItem(:EXPCANDYXL, 12, "Exp. Candies XL")
    assert_equal 240, $received.last[1]
    assert_empty $said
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

  # A copy of the old standalone file (1.0.0, which prepended its hook) kept under another name, such as
  # "zzzz_candy_multiplier (1).rb", loads before the pack's: no F12 needed for it to loop.
  def test_an_old_standalone_copy_loading_first_neither_loops_nor_stacks
    eval(<<~'OLD', TOPLEVEL_BINDING)
      def Kernel.pbReceiveItem(item, quantity = 1, plural = nil)
        $received << [item, quantity, plural]
        true
      end
      module CandyMultiplier
        module Hook
          def pbReceiveItem(item, quantity = 1, plural = nil)
            super(item, quantity * 10, plural)
          end
        end
      end
      Kernel.singleton_class.prepend(CandyMultiplier::Hook)
    OLD
    load MOD
    Kernel.pbReceiveItem(:EXPCANDYS, 3, "Exp. Candies S")
    Kernel.pbReceiveItem(:PLUMEFOSSIL)
    assert_equal [[:EXPCANDYS, 60, "Exp. Candies S"], [:PLUMEFOSSIL, 1, nil]], $received
  end
end
