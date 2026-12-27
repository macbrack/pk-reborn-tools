# Friendship Display: shows a Pokémon's friendship (0 to 255) on the TRAINER MEMO page of the summary screen.
#
# The line goes on the first free row of the memo's notebook, right under the game's own lines, in the memo's
# style. The game fills the notebook for a Pokémon hatched in a Day Care and leaves a row or more otherwise, and a
# long place name can wrap, so the free row is measured from what the game really laid out. With no row left the
# line is skipped. Eggs are skipped too: the game keeps an egg's hatch counter in the same field.

module FriendshipDisplay
  X = 232
  WIDTH = 276
  FIRST_Y = 78      # top of the notebook's first row (the game's memo starts here)
  ROW = 32
  ROWS = 9          # rows the notebook has

  # The row (0-based) after the last one the memo's chars occupy. `chars` is getFormattedText's result: each char's
  # [0] is the character and [2] the y of its line.
  def self.next_row(chars)
    ys = chars.reject { |c| c[0].to_s.strip.empty? }.map { |c| c[2] }
    ys.empty? ? 0 : (ys.max - FIRST_Y) / ROW + 1
  end

  def self.draw(overlay, pokemon, last_chars)
    return unless pokemon.respond_to?(:happiness) && pokemon.happiness.is_a?(Numeric)
    row = last_chars ? next_row(last_chars) : 0
    return if row >= ROWS
    text = _INTL("<c3=404040,B0B0B0>Friendship: <c3=F83820,E09890>{1}", pokemon.happiness.to_i.clamp(0, 255))
    drawFormattedTextEx(overlay, X, FIRST_Y + row * ROW, WIDTH, text)
  end
end

RebornSettings.add(:friendship, "Friendship Display", "A Friendship line on the summary's Trainer Memo page.")

RebornHook.around('PokemonSummaryScene', :drawPageTwo, :friendship) do |game, pokemon, *rest|
  next game.call(pokemon, *rest) if pokemon.isEgg? || !RebornSettings.on?(:friendship)
  # The memo is the page's only formatted text: watch how it is laid out, so the new line goes below it.
  layout = nil
  original = Object.instance_method(:drawFormattedTextEx)
  define_singleton_method(:drawFormattedTextEx) do |bitmap, x, y, width, text, *colors|
    layout = getFormattedText(bitmap, x, y, width, -1, text, FriendshipDisplay::ROW)
    original.bind_call(self, bitmap, x, y, width, text, *colors)
  end
  begin
    result = game.call(pokemon, *rest)
  ensure
    singleton_class.send(:remove_method, :drawFormattedTextEx)
  end
  FriendshipDisplay.draw(@sprites["overlay"].bitmap, pokemon, layout)
  result
end
