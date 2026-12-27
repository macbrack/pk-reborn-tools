# The Candy Multiplier with the pack's core beside it: its multiplier, or off, comes from Reborn Tools Settings.
# tests/test_candy.rb covers it on its own, where it stays at 20x.
require_relative 'support/game'

Map = Struct.new(:map_id)
$received = []
BAGMAXPERSLOT = 999
class Bag; def pbQuantity(_); 0; end; end
def getItemName(item); item.to_s; end
module Kernel
  def self.pbMessage(*); end
  def self.pbReceiveItem(item, quantity = 1, plural = nil); $received << quantity; true; end
end

load_core
load_mod('zzzz_candy_multiplier')

class CandySettingsTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $game_map = Map.new(38)
    $PokemonBag = Bag.new
    $received.clear
  end

  def test_20x_until_the_player_changes_it
    Kernel.pbReceiveItem(:EXPCANDYS, 3)
    assert_equal [60], $received
  end

  def test_the_chosen_multiplier_applies
    with_setting(:candy, 5) { Kernel.pbReceiveItem(:EXPCANDYS, 3) }
    assert_equal [15], $received
  end

  def test_turned_off_candies_come_as_the_game_gives_them
    with_setting(:candy, false) { Kernel.pbReceiveItem(:EXPCANDYS, 3) }
    assert_equal [3], $received
  end

  def test_the_screen_offers_off_and_each_multiplier
    setting = RebornSettings.list.find { |s| s.tag == :candy }
    assert_equal ["Off", "2x", "5x", "10x", "20x", "50x", "100x"], setting.labels
  end
end
