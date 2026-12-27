require_relative 'support/game'

$drawn = []

# A stand-in for the game's formatted-text layout: one char per letter, 32 px lines, lines broken at "\n" and at
# 20 characters (so a long line wraps like a long place name).
def getFormattedText(_bitmap, x, y, _width, _height, text, lineheight = 32)
  chars = []
  line = 0
  col = 0
  text.gsub(/<[^>]*>/, '').each_char do |ch|
    if ch == "\n" || col == 20
      line += 1
      col = 0
    end
    chars << [ch, x + col * 10, y + line * lineheight]
    col += 1 unless ch == "\n"
  end
  chars
end

def drawFormattedTextEx(_bitmap, x, y, width, text, *_colors)
  $drawn << [x, y, width, text]
end

class PokemonSummaryScene
  def initialize; @sprites = { "overlay" => Struct.new(:bitmap).new(:bitmap) }; end

  def drawPageTwo(pokemon)
    $memo_lines = pokemon.memo
    drawFormattedTextEx(:bitmap, 232, 78, 276, pokemon.memo.join("\n") + "\n")
    :base_result
  end
end

class Mon
  attr_accessor :happiness, :memo
  def initialize(happiness, memo, egg = false); @happiness = happiness; @memo = memo; @egg = egg; end
  def isEgg?; @egg; end
end

load_core
load_mod('zzzz_friendship_display')

class FriendshipDisplayTest < Minitest::Test
  SHORT = ['Impish nature.', 'Dec. 23, 2026', 'Day-Care Couple', 'Caught at Lv. 5.', '', 'Somewhat vain.'].freeze
  HATCHED = ['Impish nature.', 'Dec. 23, 2026', 'Day-Care Couple', 'Egg received.', 'Dec. 23, 2026',
             'Obsidia Daycare', 'Egg hatched.', 'Somewhat vain.'].freeze

  def setup
    $drawn.clear
  end

  def scene_page(mon)
    PokemonSummaryScene.new.drawPageTwo(mon)
  end

  def friendship_lines
    $drawn.select { |l| l.last.include?('Friendship') }
  end

  def test_the_line_goes_on_the_first_row_after_the_memo
    assert_equal :base_result, scene_page(Mon.new(170, SHORT))
    assert_equal [[232, 78 + 6 * 32, 276]], friendship_lines.map { |l| l.first(3) }
    assert_includes friendship_lines.first.last, 'Friendship: <c3=F83820,E09890>170'
  end

  def test_a_hatched_pokemons_full_memo_still_leaves_the_ninth_row
    scene_page(Mon.new(255, HATCHED))
    assert_equal 78 + 8 * 32, friendship_lines.first[1]
  end

  def test_a_wrapped_line_pushes_the_friendship_row_down
    scene_page(Mon.new(10, SHORT + ['A very long place name that wraps']))
    assert_equal 78 + 8 * 32, friendship_lines.first[1]
  end

  def test_no_free_row_draws_nothing
    scene_page(Mon.new(10, HATCHED + ['wraps onto a second line, long']))
    assert_empty friendship_lines
  end

  def test_shows_the_exact_extremes
    scene_page(Mon.new(0, SHORT))
    scene_page(Mon.new(255, SHORT))
    assert_equal %w[0 255], friendship_lines.map { |l| l.last[/(\d+)\z/, 1] }
  end

  def test_an_egg_shows_no_friendship
    scene_page(Mon.new(120, ['Egg'], true))
    assert_empty friendship_lines
  end

  def test_a_pokemon_without_a_value_is_left_alone
    scene_page(Mon.new(nil, SHORT))
    assert_empty friendship_lines
  end

  def test_the_games_text_call_is_restored_afterwards
    scene_page(Mon.new(70, SHORT))
    refute PokemonSummaryScene.new.singleton_methods.include?(:drawFormattedTextEx)
    scene = PokemonSummaryScene.new
    scene.drawPageTwo(Mon.new(70, SHORT))
    refute_includes scene.singleton_methods, :drawFormattedTextEx
  end

  def test_reloading_after_f12_draws_once
    load_core
    load_mod('zzzz_friendship_display')
    scene_page(Mon.new(70, SHORT))
    assert_equal 1, friendship_lines.length
  end

  def test_turned_off_in_the_settings_it_draws_nothing
    with_setting(:friendship, false) { assert_equal :base_result, scene_page(Mon.new(170, SHORT)) }
    assert_empty friendship_lines
  end
end
