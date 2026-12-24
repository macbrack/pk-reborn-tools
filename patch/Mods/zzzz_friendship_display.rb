# Friendship Display: shows a Pokémon's friendship (0 to 255) on the INFO page of the summary screen.
#
# The number sits in the free strip under the Pokémon, between its markings and the Item label, in the page's own
# light-on-dark label style. Eggs are skipped: the game keeps an egg's hatch counter in the same field, and the Egg
# page has its own text.

module FriendshipDisplay
  LABEL = "Friend".freeze
  LABEL_X = 96
  VALUE_X = 192   # right edge, so the value lines up with the panel's right side
  Y = 291

  def self.draw(overlay, pokemon)
    return unless pokemon.respond_to?(:happiness) && pokemon.happiness.is_a?(Numeric)
    light = PokemonSummaryScene::LightBase
    shadow = PokemonSummaryScene::LightShadow
    pbSetSystemFont(overlay)
    pbDrawTextPositions(overlay, [
      [_INTL(LABEL), LABEL_X, Y, 0, light, shadow],
      [pokemon.happiness.to_i.clamp(0, 255).to_s, VALUE_X, Y, 1, light, shadow],
    ])
  end
end

RebornHook.around('PokemonSummaryScene', :drawPageOne, :friendship) do |game, pokemon, *rest|
  result = game.call(pokemon, *rest)
  FriendshipDisplay.draw(@sprites["overlay"].bitmap, pokemon) unless pokemon.isEgg?
  result
end
