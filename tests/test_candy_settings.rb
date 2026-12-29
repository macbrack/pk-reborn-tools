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

# The game's shop price list (Scripts/Mart.rb): a sale pays getPrice(item, true) / 2.
class PokemonMartAdapter
  PRICES = { EXPCANDYXS: 1000, EXPCANDYXL: 20_000, POTION: 300 }.freeze
  def getPrice(item, selling = false); PRICES[item] || 0; end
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

  def price(item, selling = true)
    PokemonMartAdapter.new.getPrice(item, selling)
  end

  def test_shops_pay_the_game_price_until_the_player_changes_it
    assert_equal 1000, price(:EXPCANDYXS)
  end

  def test_scaled_divides_the_sell_price_by_the_multiplier
    with_setting(:candy_sell, 'scaled') do
      assert_equal 50, price(:EXPCANDYXS)
      assert_equal 1000, price(:EXPCANDYXL)
    end
  end

  def test_scaled_follows_the_chosen_multiplier_and_never_reaches_zero
    with_setting(:candy_sell, 'scaled') do
      with_setting(:candy, 100) { assert_equal 10, price(:EXPCANDYXS) }
      with_setting(:candy, false) { assert_equal 1000, price(:EXPCANDYXS) }
    end
  end

  def test_a_cheap_candy_is_never_scaled_down_to_nothing
    with_setting(:candy_sell, 'scaled') { assert_equal 1, CandyMultiplier.sell_price(:EXPCANDYXS, 5) }
  end

  def test_zero_makes_candies_unsellable
    with_setting(:candy_sell, 'zero') { assert_equal 0, price(:EXPCANDYXS) }
  end

  def test_buying_and_other_items_keep_their_price
    with_setting(:candy_sell, 'zero') do
      assert_equal 1000, price(:EXPCANDYXS, false)
      assert_equal 300, price(:POTION)
    end
  end

  def test_the_screen_offers_off_scaled_and_zero
    setting = RebornSettings.list.find { |s| s.tag == :candy_sell }
    assert_equal %w[Off Scaled Zero], setting.labels
  end
end
