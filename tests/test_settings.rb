# The pack's settings: what is kept in the file, the title screen's entry and the screen laid out like the game's Options.
require_relative 'support/game'
require 'tmpdir'

$log = []
module Kernel
  def self.pbMessage(text, *); $log << text; end
  def self.pbConfirmMessage(text); $log << text; false; end
end
def pbFadeOutIn(_z); $log << :fade; yield; end

# The game's Options screen (Scripts/Options.rb): what the pack's screen takes from it.
class PokemonOptionScene
  def initialize; @title = "Options"; end
  def initOptions; [:game_option]; end
  def pbStartScene; @optionList = initOptions; end
  def options; @optionList; end
  def title; @title; end
end
class PokemonOption
  def initialize(scene); @scene = scene; end
  def pbStartScreen
    @scene.pbStartScene
    $log << [:screen, @scene.title, @scene.options.map(&:name)]
    $on_screen&.call(@scene.options)
  end
end

class PokemonLoadScene
  attr_reader :shown
  attr_accessor :picks
  def pbStartScene(commands, *); @shown = commands.dup; end
  def pbChoose(commands); @picks.shift.tap { |i| raise 'out of range' if i >= commands.length }; end
end

load_core
RebornSettings.add(:switch, "A Switch", "On or off.")
RebornSettings.add(:amount, "An Amount", "How many.", values: [false, 2, 20], labels: ["Off", "2x", "20x"], default: 20)

class SettingsTest < Minitest::Test
  def setup
    @home = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    RebornSettings.reload
    RebornTools.latest = nil
    $log.clear
    $on_screen = nil
  end

  def teardown
    Dir.chdir(@home)
    FileUtils.rm_rf(@dir)
  end

  def file
    File.read(RebornSettings::FILE)
  end

  def test_without_a_file_every_setting_is_at_its_default
    assert RebornSettings.on?(:switch)
    assert_equal 20, RebornSettings.value(:amount)
    refute RebornSettings.chosen?(:amount)
    refute File.exist?(RebornSettings::FILE), "reading writes nothing"
  end

  def test_a_setting_nobody_registered_has_no_value
    assert_nil RebornSettings.value(:nobody)
  end

  def test_choices_are_saved_and_read_back
    RebornSettings.set(:switch, false)
    RebornSettings.set(:amount, 2)
    assert RebornSettings.save
    assert_equal ["switch = off", "amount = 2"], file.lines.drop(1).map(&:strip)
    RebornSettings.reload
    refute RebornSettings.on?(:switch)
    assert_equal 2, RebornSettings.value(:amount)
  end

  def test_only_what_the_player_chose_is_written
    RebornSettings.set(:amount, 20)   # already in force
    RebornSettings.set(:switch, false)
    RebornSettings.save
    refute_match(/amount/, file)
  end

  def test_a_choice_back_to_the_default_is_kept
    RebornSettings.set(:amount, 2)
    RebornSettings.set(:amount, 20)
    assert RebornSettings.chosen?(:amount)
  end

  def test_a_value_the_mod_does_not_offer_is_refused
    RebornSettings.set(:amount, 7)
    refute RebornSettings.chosen?(:amount)
  end

  def test_odd_lines_and_unknown_values_count_as_not_chosen
    File.write(RebornSettings::FILE, "# note\nswitch = maybe\namount = 7\nnonsense\n")
    assert RebornSettings.on?(:switch)
    assert_equal 20, RebornSettings.value(:amount)
  end

  def test_a_deleted_mods_choice_is_kept_in_the_file
    File.write(RebornSettings::FILE, "gone_mod = off\n")
    RebornSettings.set(:switch, false)
    RebornSettings.save
    assert_match(/^gone_mod = off$/, file)
  end

  def test_a_folder_that_cannot_be_written_keeps_the_choice_for_the_session
    Dir.mkdir(RebornSettings::FILE)   # File.write fails on it
    RebornSettings.set(:switch, false)
    refute RebornSettings.save
    refute RebornSettings.on?(:switch)
  end

  def test_the_title_entry_sits_below_options_and_answers_in_the_games_numbering
    scene = PokemonLoadScene.new
    commands = ["Continue", "New Game", "Options", "Controls"]
    scene.pbStartScene(commands, true)
    assert_equal ["Continue", "New Game", "Options", "Reborn Tools Settings", "Controls"], scene.shown
    assert_equal ["Continue", "New Game", "Options", "Controls"], commands, "the game's list is left alone"
    { 0 => 0, 2 => 2, 4 => 3 }.each do |shown, game|
      scene.picks = [shown]
      assert_equal game, scene.pbChoose(commands)
    end
  end

  def test_the_title_entry_goes_last_without_options
    scene = PokemonLoadScene.new
    scene.pbStartScene(["New Game"], false)
    assert_equal ["New Game", "Reborn Tools Settings"], scene.shown
  end

  def test_both_entries_together
    RebornTools.stub(:available, '9.9.9') do
      scene = PokemonLoadScene.new
      commands = ["Continue", "New Game", "Options"]
      scene.pbStartScene(commands, true)
      assert_equal ["Continue", "Update Reborn Tools: 9.9.9", "New Game", "Options", "Reborn Tools Settings"], scene.shown
      scene.picks = [1, 4, 3]   # the update (declined), the settings, then Options
      assert_equal 2, scene.pbChoose(commands)
      assert_includes $log, :fade
    end
  end

  def test_the_entry_opens_a_screen_like_the_games_options_and_saves_on_the_way_out
    $on_screen = lambda do |options|
      amount = options[1]
      assert_equal 1, options[0].get                 # On
      assert_equal 2, amount.get                     # 20x
      assert_equal ["Off", "2x", "20x"], amount.values
      assert_equal "How many.", amount.description
      amount.set(amount.prev(amount.get))            # Left: 2x
    end
    scene = PokemonLoadScene.new
    commands = ["New Game"]
    scene.pbStartScene(commands, false)
    scene.picks = [1, 0]
    assert_equal 0, scene.pbChoose(commands)
    assert_equal [:screen, "Reborn Tools Settings", ["A Switch", "An Amount"]], $log.find { |e| e.is_a?(Array) }
    assert_match(/^amount = 2$/, file)
  end

  def test_left_and_right_stop_at_the_ends
    option = RebornSettings::Option.new(RebornSettings.list.last)
    assert_equal 0, option.prev(0)
    assert_equal 2, option.next(2)
    assert_equal 1, option.next(0)
  end

  def test_the_games_options_screen_is_left_alone
    assert_equal [:game_option], PokemonOptionScene.new.initOptions
  end

  def test_loading_again_keeps_one_entry_per_setting
    load_core
    RebornSettings.add(:switch, "A Switch", "On or off.")
    assert_equal %i[switch amount], RebornSettings.list.map(&:tag)
  end
end
