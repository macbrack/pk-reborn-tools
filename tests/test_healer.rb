require_relative 'support/game'

class Variables; def initialize; @h = Hash.new(0); end; def [](k); @h[k]; end; def []=(k, v); @h[k] = v; end; end
class Bag; attr_accessor :remote; def pbQuantity(i); i == :REMOTEPC && remote ? 1 : 0; end; end
$healed_all = 0
def pbHealAll; $healed_all += 1; end
def pbMEPlay(*); end
def pbPlayDecisionSE; end
$messages = []
module Kernel; def self.pbMessage(m, *); $messages << m; end; end
Rejuv = true

class Scene_Pokegear
  attr_accessor :sprites
  def setup; @buttons = ["Region Map"]; end
  def checkChoice; $base_called = true; end
end
class Win; attr_accessor :index; end

load_core
load_mod('zzzz_pokegear_healer')

class PokegearHealerTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $game_variables = Variables.new
    $PokemonBag = Bag.new
    $messages.clear
    $healed_all = 0
    $base_called = false
    @scene = Scene_Pokegear.new
    @scene.sprites = { "command_window" => Win.new }
  end

  def press(index)
    @scene.sprites["command_window"].index = index
    @scene.checkChoice
  end

  def buttons
    @scene.instance_variable_get(:@buttons)
  end

  def test_no_button_without_remote_pc
    @scene.setup
    assert_equal ["Region Map"], buttons
  end

  def test_button_added_last_and_heals
    $PokemonBag.remote = true
    @scene.setup
    assert_equal ["Region Map", "Heal Party"], buttons
    press(1)
    assert_equal 1, $healed_all
    refute $base_called
  end

  def test_other_buttons_still_reach_the_game
    $PokemonBag.remote = true
    @scene.setup
    press(0)
    assert $base_called
    assert_equal 0, $healed_all
  end

  def test_blocked_like_remote_pc
    $PokemonBag.remote = true
    @scene.setup
    refusal = ["Cannot use the party heal function here."]
    $game_variables[:E4_Tracker] = 1
    press(1)
    assert_equal refusal, $messages
    $game_variables[:E4_Tracker] = 0
    $game_switches[:NotPlayerCharacter] = true
    $messages.clear
    press(1)
    assert_equal refusal, $messages
    $game_switches[:InterceptorsWish] = true
    press(1)
    assert_equal 1, $healed_all
    $game_switches[:NotPlayerCharacter] = false
    $game_variables[650] = 1
    $messages.clear
    press(1)
    assert_equal refusal, $messages
    assert_equal 1, $healed_all
  end
end
