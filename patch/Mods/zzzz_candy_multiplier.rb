# Candy Multiplier: the free Exp. Candies in Reborn's Grand Hall (Opal Ward, map 38,
# where the game starts) come out 20x. That covers the 11 trainers who offer a battle
# and pay out candies by badge count (the game's "Grind Trainer" common event) and the
# Sunkern mascot's gift. The XP a candy gives, shops, item balls and other gifts are
# left alone.
#
# Hooks Kernel.pbReceiveItem, the call those events make, instead of shipping an edited
# Data/Map038.rxdata, so it does not clash with other mods or map updates. To cover
# another giveaway, add its map id and items to GIVEAWAYS.

module CandyMultiplier
  MULTIPLIER = 20
  EXP_CANDIES = %i[EXPCANDYXS EXPCANDYS EXPCANDYM EXPCANDYL EXPCANDYXL].freeze
  GIVEAWAYS = { 38 => EXP_CANDIES }.freeze # map id => items multiplied there

  def self.applies?(item)
    return false if $game_switches && $game_switches[:Randomized_Challenge] # item is remapped there
    return false if !$game_map
    items = GIVEAWAYS[$game_map.map_id]
    !items.nil? && items.include?(item)
  end

  # Wraps Kernel.pbReceiveItem by alias, never by prepend. An F12 soft reset runs every script
  # again in the same Ruby, and the game's randomizer takes a new alias of pbReceiveItem: it
  # would copy a prepended hook, whose super then finds the randomizer's new method, and the
  # first item received would loop until "stack level too deep".
  def self.install
    game = Kernel.singleton_class.instance_method(:pbReceiveItem)
    return if game.original_name == :candy_multiplier_pbReceiveItem # already on

    Kernel.singleton_class.send(:define_method, :candy_multiplier_pbReceiveItem) do |item, quantity = 1, plural = nil|
      quantity *= MULTIPLIER if CandyMultiplier.applies?(item) && quantity >= 1
      game.bind_call(self, item, quantity, plural)
    end
    Kernel.singleton_class.send(:alias_method, :pbReceiveItem, :candy_multiplier_pbReceiveItem)
  end
end

CandyMultiplier.install
