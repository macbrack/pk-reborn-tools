# A draft's limits on the pack's settings (the bot's /fairplay tools, read by the draft connector beside the roster):
# what the mods act on while the linked save is played, the player's own choices kept, the Power items' Bag menu, the
# settings screen and the notice on the overworld.
require_relative 'support/game'
require 'tmpdir'

$log = []
module Kernel
  def self.pbMessage(text, *); $log << text; end
  def self.pbReceiveItem(_item, _quantity = 1, _plural = nil); true; end
end

# The connector's side (its core/limits.rb): the limits of the draft whose save is being played, by pack.
module DraftLimits
  @limits = {}
  class << self
    attr_accessor :limits
    def for(pack); @limits[pack] || {}; end
  end
end

$PokemonGlobal = nil
class PokemonGlobalMetadata; end
class PokemonBag_Scene
  attr_reader :shown
  def initialize(item); @sprites = { "itemwindow" => Struct.new(:item).new(item) }; @answers = []; end
  def answers(*a); @answers = a; self; end
  def pbShowCommands(help, commands)
    (@shown ||= []) << [help, commands]
    @answers.shift
  end
end
class PokeBattle_Battle; def pbGainEvs(*); end; end
class Scene_Map; def update; end; end

load_core
load_mod('zzzz_candy_multiplier')
load_mod('zzzz_power_items')
RebornSettings.add(:switch, "A Switch", "On or off.")

class LimitsTest < Minitest::Test
  def setup
    $PokemonGlobal = PokemonGlobalMetadata.new
    @home = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    RebornSettings.reload
    RebornSettings.instance_variable_set(:@told, nil)
    RebornSettings.instance_variable_set(:@frames, 0)
    DraftLimits.limits = {}
    $log.clear
  end

  def teardown
    Dir.chdir(@home)
    FileUtils.rm_rf(@dir)
  end

  def limit(values)
    DraftLimits.limits = { 'reborn-tools' => values }
  end

  def test_without_limits_every_choice_holds
    RebornSettings.set(:candy, 100)
    assert_equal 100, CandyMultiplier.multiplier
    assert RebornSettings.on?(:switch)
  end

  def test_an_amount_over_the_limit_comes_down_to_the_largest_within_it
    RebornSettings.set(:candy, 100)
    limit('candy' => 20)
    assert_equal 20, CandyMultiplier.multiplier
    limit('candy' => 7)
    assert_equal 5, CandyMultiplier.multiplier, "the largest the setting offers within 7x"
    limit('candy' => 1)
    assert_equal false, RebornSettings.value(:candy), "only off (the game's 1x) fits"
  end

  def test_an_amount_within_the_limit_and_off_are_left_alone
    RebornSettings.set(:candy, 5)
    limit('candy' => 20)
    assert_equal 5, CandyMultiplier.multiplier
    RebornSettings.set(:candy, false)
    assert_equal false, RebornSettings.value(:candy)
  end

  def test_a_setting_kept_off
    limit('switch' => false, 'candy' => false)
    refute RebornSettings.on?(:switch)
    assert_equal false, CandyMultiplier.multiplier
  end

  def test_the_players_own_choice_is_kept_and_comes_back_without_the_limit
    RebornSettings.set(:candy, 100)
    RebornSettings.save
    limit('candy' => 20)
    assert_equal 20, RebornSettings.value(:candy)
    assert_equal 100, RebornSettings.own(:candy)
    assert_match(/^candy = 100$/, File.read(RebornSettings::FILE), "the file keeps the player's choice")
    DraftLimits.limits = {}   # another save, or no link
    assert_equal 100, RebornSettings.value(:candy)
  end

  def test_an_edited_file_cannot_go_past_the_limit
    File.write(RebornSettings::FILE, "candy = 100\npower_items = 256\n")
    limit('candy' => 10, 'power_items' => 64)
    assert_equal 10, CandyMultiplier.multiplier
    assert_equal 64, PowerItems.amount
  end

  def test_power_items_off_is_the_games_32_to_a_limit
    RebornSettings.set(:power_items, false)
    limit('power_items' => 64)
    assert_equal 32, PowerItems.amount, "off (the game's 32) is within 64"
    limit('power_items' => 16)
    assert_equal 16, PowerItems.amount, "the game's 32 is over 16"
    limit('power_items' => false)
    assert_equal 32, PowerItems.amount, "kept off: the game's own 32"
  end

  def test_the_bag_offers_only_the_amounts_within_the_limit
    limit('power_items' => 16)
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(1, 2)
    scene.pbShowCommands("x", ["Give", "Cancel"])
    assert_equal ["4", "8", "16", "Cancel"], scene.shown[1][1]
    assert_equal 16, PowerItems.amount
  end

  def test_kept_off_the_bag_has_no_ev_boost
    limit('power_items' => false)
    scene = PokemonBag_Scene.new(:POWERANKLET).answers(0)
    scene.pbShowCommands("x", ["Give", "Cancel"])
    assert_equal ["Give", "Cancel"], scene.shown[0][1]
  end

  def test_a_limit_on_candy_sell_value_requires_that_value_or_less
    limit('candy_sell' => 1)
    assert_equal 'scaled', RebornSettings.value(:candy_sell), "Off (worth 2) comes down to Scaled"
    RebornSettings.set(:candy_sell, 'zero')
    assert_equal 'zero', RebornSettings.value(:candy_sell), "Zero is within Scaled's limit"
    RebornSettings.set(:candy_sell, false)
    limit('candy_sell' => 0)
    assert_equal 'zero', RebornSettings.value(:candy_sell)
    limit('candy_sell' => 2)
    assert_equal false, RebornSettings.value(:candy_sell), "worth 2 allows every value"
  end

  def test_candy_sell_value_is_reported_by_its_worth_and_off_as_off
    assert_equal false, RebornSettings.reported(:candy_sell)
    limit('candy_sell' => 1)
    assert_equal 1, RebornSettings.reported(:candy_sell)
    RebornSettings.set(:candy_sell, 'zero')
    assert_equal 0, RebornSettings.reported(:candy_sell)
    RebornSettings.set(:candy, 50)
    assert_equal 50, RebornSettings.reported(:candy), "an amount is reported as it is"
    assert_nil RebornSettings.reported(:nobody)
  end

  def test_candy_sell_value_kept_off_pays_the_games_price
    RebornSettings.set(:candy_sell, 'zero')
    limit('candy_sell' => false)
    assert_equal false, RebornSettings.value(:candy_sell)
  end

  def test_the_settings_screen_says_which_candy_sell_value_the_draft_keeps
    limit('candy_sell' => 1)
    option = RebornSettings::Option.new(RebornSettings.list.find { |s| s.tag == :candy_sell })
    assert_equal "Off", option.values[option.get]
    assert_match(/Your draft keeps it at Scaled in its save\.\z/, option.description)
  end

  def test_a_limit_the_setting_cannot_take_is_ignored
    limit('switch' => 3, 'candy' => 'lots', 'nobody' => false)
    assert RebornSettings.on?(:switch)
    assert_equal 20, CandyMultiplier.multiplier
  end

  def test_a_connector_that_fails_limits_nothing
    DraftLimits.stub(:for, ->(_) { raise 'broken' }) do
      assert_equal 20, CandyMultiplier.multiplier
    end
  end

  def test_the_settings_screen_shows_the_players_choice_and_says_what_the_draft_keeps
    RebornSettings.set(:candy, 100)
    limit('candy' => 20)
    option = RebornSettings::Option.new(RebornSettings.list.find { |s| s.tag == :candy })
    assert_equal "100x", option.values[option.get]
    assert_match(/Your draft keeps it at 20x in its save\.\z/, option.description)
    DraftLimits.limits = {}
    refute_match(/draft/, option.description)
  end

  def test_choosing_on_the_screen_while_limited_keeps_the_players_choice
    RebornSettings.set(:candy, 100)
    limit('candy' => 20)
    RebornSettings.set(:candy, 20)
    assert_equal 20, RebornSettings.own(:candy)
  end

  def map_frames(n = RebornTools::CHECK_EVERY)
    RebornTools.stub(:quiet?, true) do
      RebornTools.stub(:tick, nil) { n.times { Scene_Map.new.update } }
    end
  end

  def test_the_overworld_says_once_which_choices_the_draft_holds
    RebornSettings.set(:candy, 100)
    limit('candy' => 20, 'switch' => false)
    map_frames
    assert_equal ["Your draft limits Reborn Tools in this save: Candy Multiplier: 20x, A Switch: Off. Your own " \
                  "choices stay as they are in your other saves."], $log
    map_frames(RebornTools::CHECK_EVERY * 3)
    assert_equal 1, $log.length, "said once"
    limit('candy' => 10, 'switch' => false)
    map_frames
    assert_equal 2, $log.length, "said again once the limits change"
    assert_match(/Candy Multiplier: 10x/, $log.last)
  end

  def test_nothing_is_said_when_every_choice_is_within_the_limits
    RebornSettings.set(:candy, 5)
    limit('candy' => 20)
    map_frames
    assert_empty $log
  end

  def test_the_notice_waits_for_a_quiet_overworld
    limit('switch' => false)
    RebornTools.stub(:quiet?, false) do
      RebornTools.stub(:tick, nil) { RebornTools::CHECK_EVERY.times { Scene_Map.new.update } }
    end
    assert_empty $log
    map_frames
    assert_equal 1, $log.length
  end
end
