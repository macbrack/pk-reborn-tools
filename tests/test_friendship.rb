require_relative 'support/game'

$drawn = []
def pbSetSystemFont(_bitmap); end
def pbDrawTextPositions(_bitmap, textpos); $drawn.concat(textpos); end

class PokemonSummaryScene
  LightBase = :light
  LightShadow = :shadow
  def initialize; @sprites = { "overlay" => Struct.new(:bitmap).new(:bitmap) }; end
  def drawPageOne(pokemon); $base_drawn = pokemon; :base_result; end
end
class Mon
  attr_accessor :happiness
  def initialize(happiness, egg = false); @happiness = happiness; @egg = egg; end
  def isEgg?; @egg; end
end

load_core
load_mod('zzzz_friendship_display')

class FriendshipDisplayTest < Minitest::Test
  def setup
    $drawn.clear
    $base_drawn = nil
  end

  def test_draws_label_and_value_after_the_game_page
    assert_equal :base_result, PokemonSummaryScene.new.drawPageOne(Mon.new(170))
    assert_equal [["Friend", 96, 291, 0, :light, :shadow], ["170", 192, 291, 1, :light, :shadow]], $drawn
  end

  def test_shows_the_exact_extremes
    PokemonSummaryScene.new.drawPageOne(Mon.new(0))
    PokemonSummaryScene.new.drawPageOne(Mon.new(255))
    assert_equal %w[0 255], $drawn.select { |t| t[3] == 1 }.map(&:first)
  end

  def test_an_egg_shows_no_friendship
    PokemonSummaryScene.new.drawPageOne(Mon.new(120, true))
    assert_empty $drawn
    assert_kind_of Mon, $base_drawn
  end

  def test_a_pokemon_without_a_value_is_left_alone
    PokemonSummaryScene.new.drawPageOne(Mon.new(nil))
    assert_empty $drawn
  end

  def test_reloading_after_f12_draws_once
    load_core
    load_mod('zzzz_friendship_display')
    PokemonSummaryScene.new.drawPageOne(Mon.new(70))
    assert_equal 2, $drawn.length
  end
end
