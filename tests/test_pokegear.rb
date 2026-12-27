require_relative 'support/game'

# Stand-ins for the game's Pokégear (Scripts/Pokegear.rb with AllGen's patch/Mods/RebornPokegear.rb).
module Graphics; def self.width; 512; end; def self.height; 384; end; end
Rect = Struct.new(:x, :y, :width, :height)
class Bitmap
  attr_reader :width, :height, :blts, :drawn
  attr_accessor :disposed
  def initialize(width, height); @width = width; @height = height; @blts = []; @drawn = []; end
  def clear; @blts.clear; end
  def blt(x, y, src, rect); @blts << [x, y, src, rect.to_a]; end
  def dispose; @disposed = true; end
end
class PokegearButton
  attr_accessor :bitmap, :x, :y
  attr_reader :contents
  def initialize(x, y, name = "", index = 0, viewport = nil)
    @name = name
    @contents = Bitmap.new(276, 104)
    self.bitmap = @contents
    self.x = x
    self.y = y
    refresh
  end
  def refresh; bitmap.drawn << @name; end   # the game draws its art, name and icon on whatever bitmap is shown
  def dispose; @contents.dispose; end
end
module Input; RIGHT = 6; LEFT = 4; DOWN = 2; def self.trigger?(key); $pressed == key; end; end
class Win; attr_accessor :index; end
class Scene_Pokegear
  attr_accessor :sprites
  def setup; @buttons = (1..$game_buttons).map { |i| "Game #{i}" }; end
  def update_command; $base_called = true; end
end
$cursor = 0
def pbPlayCursorSE; $cursor += 1; end

load_core
load_core   # as F12 does: nothing is wrapped twice

class PokegearLayoutTest < Minitest::Test
  def setup
    $base_called = false
    $pressed = nil
  end

  def scene_with(game, pack = 0)
    $game_buttons = game
    RebornPokegear.instance_variable_set(:@apps, {})
    pack.times { |i| RebornPokegear.add(:"pack#{i}", "Pack #{i}", shown: -> { true }, open: ->(_) {}) }
    scene = Scene_Pokegear.new
    scene.setup
    scene.sprites = { "command_window" => Win.new }
    scene
  end

  # The game's seven (Field Notes and PULSE Dex shown) and the pack's three: one column couldn't fit them.
  def test_ten_buttons_sit_in_two_columns_of_five_on_screen
    scene_with(7, 3)
    places = (0...10).map { |i| RebornPokegear.place(i) }
    assert_equal [12, 260], places.map(&:first).uniq
    assert_equal [12] * 5 + [260] * 5, places.map(&:first)
    assert_equal places.first(5).map(&:last), places.last(5).map(&:last)
    ys = places.first(5).map(&:last)
    assert_equal [60], ys.each_cons(2).map { |a, b| b - a }.uniq
    assert_operator ys.first, :>=, 0
    assert_operator ys.last + RebornPokegear::BUTTON_HEIGHT, :<=, 384
    assert_operator 260 + RebornPokegear::WIDTH, :<=, 512
  end

  def test_many_rows_close_up_to_fit
    scene_with(7, 9)   # 16 buttons, 8 rows
    ys = (0...8).map { |i| RebornPokegear.place(i).last }
    assert_equal [47], ys.each_cons(2).map { |a, b| b - a }.uniq   # under a button's 52: they overlap a little
    assert_operator ys.first, :>=, 0
    assert_operator ys.last + RebornPokegear::BUTTON_HEIGHT, :<=, 384
  end

  def test_left_and_right_cross_columns_and_stop_at_the_edges
    scene_with(7, 2)   # 9 buttons: five rows on the left, four on the right
    assert_equal 5, RebornPokegear.across(0, 1)
    assert_equal 0, RebornPokegear.across(5, -1)
    assert_equal 8, RebornPokegear.across(4, 1)   # beside the right column's empty last row
    assert_nil RebornPokegear.across(0, -1)
    assert_nil RebornPokegear.across(6, 1)
  end

  def test_the_menu_takes_left_and_right_and_leaves_the_rest_to_the_game
    scene = scene_with(7, 3)
    window = scene.sprites["command_window"]
    window.index = 1
    $pressed = Input::RIGHT
    scene.update_command
    assert_equal [6, false], [window.index, $base_called]
    $pressed = Input::LEFT
    scene.update_command
    assert_equal 1, window.index
    scene.update_command   # nothing to the left: the game's own handling
    assert $base_called
    $base_called = false
    $pressed = Input::DOWN
    scene.update_command
    assert $base_called
  end

  def test_a_button_shows_the_games_art_cut_down_to_a_column
    scene_with(7, 3)
    button = PokegearButton.new(118, 14, "Jukebox", 7)
    assert_equal RebornPokegear.place(7), [button.x, button.y]
    shown = button.bitmap
    assert_equal [240, 104], [shown.width, shown.height]
    assert_equal ["Jukebox"], button.contents.drawn   # drawn once, full width
    assert_equal [[0, 0, button.contents, [0, 0, 224, 104]], [224, 0, button.contents, [260, 0, 16, 104]]], shown.blts
    button.refresh
    assert_equal shown, button.bitmap
    assert_equal ["Jukebox", "Jukebox"], button.contents.drawn
    assert_equal 2, shown.blts.size
    button.dispose
    assert shown.disposed
    assert button.contents.disposed
  end
end
