# The healer's and Incubator's hooks over an F12 soft reset: the same Ruby runs the game's scripts again (which may
# wrap a hooked method by alias), then every mod again. Nothing may loop or run twice. A prepend would loop here.
require_relative 'support/game'

$log = []

def define_game
  eval(<<~'GAME', TOPLEVEL_BINDING)
    class Scene_Pokegear
      def setup; @buttons = ["Region Map"]; end
      def checkChoice; $log << :base_choice; end
    end
    module Kernel
      def self.pbMessage(msg, commands = nil, cancel = 0, *, tts: true)
        $log << [msg, commands]
        commands ? 1 : 0
      end
    end
    def addPkmnToPartyOrPC(mon); $log << [:added, mon]; end
    def pbHatchAnimation(mon); $log << [:animation, mon]; true; end
  GAME
end

# What another script or mod may do: take an alias of a method the pack hooks and wrap it.
def wrap_by_alias(who)
  eval(<<~GAME, TOPLEVEL_BINDING)
    class Scene_Pokegear
      alias_method :#{who}_setup, :setup
      def setup; #{who}_setup; end
    end
    Kernel.singleton_class.send(:alias_method, :#{who}_message, :pbMessage)
    def Kernel.pbMessage(*args, **kw); #{who}_message(*args, **kw); end
  GAME
end

class PokemonGlobalMetadata; end
module PokegearBag; def self.pbQuantity(_); 1; end; end

class ResetTest < Minitest::Test
  def test_reset_neither_loops_nor_stacks
    $PokemonBag = PokegearBag
    3.times do
      define_game
      wrap_by_alias('earlier')
      load_core
      load_mod('zzzz_pokegear_healer')
      load_mod('zzzz_incubator_utilities')
      wrap_by_alias('later')   # a mod that loads after the pack

      $log.clear
      scene = Scene_Pokegear.new
      scene.setup
      assert_equal ["Region Map", "Heal Party"], scene.instance_variable_get(:@buttons)

      assert_equal 1, Kernel.pbMessage("Sure?", ["Yes", "No"], 2)
      assert_equal 1, Kernel.pbMessage("Do?", ["Wait for Egg", "Hatch Eggs", "Cancel"], 3)
      assert_equal ["Wait for Egg", "Hatch Eggs", "Incubator Tools", "Cancel"], $log.last[1]
      addPkmnToPartyOrPC(:mon)
      pbHatchAnimation(:mon)
      assert_equal [[:added, :mon], [:animation, :mon]], $log.last(2)
    end
  end

  def test_a_method_another_mod_prepended_is_hooked_without_looping
    define_game
    Object.const_set(:Prepended, Module.new { def pbStartScene(*args); super; end })
    Object.const_set(:PokemonLoadScene, Class.new { def pbStartScene(commands); commands; end })
    PokemonLoadScene.prepend(Prepended)
    load_core
    RebornTools.latest = nil
    settings = RebornSettings.any? ? [RebornSettings::TITLE] : []   # registered by the other test's mods, if it ran first
    assert_equal ["New Game", *settings], PokemonLoadScene.new.pbStartScene(["New Game"])
  end
end
