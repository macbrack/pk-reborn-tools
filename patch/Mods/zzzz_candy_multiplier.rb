# Candy Multiplier: the free Exp. Candies in Reborn's Grand Hall (Opal Ward, map 38,
# where the game starts) come out 20x. That covers the 11 trainers who offer a battle
# and pay out candies by badge count (the game's "Grind Trainer" common event) and the
# Sunkern mascot's gift. The XP a candy gives, shops, item balls and other gifts are
# left alone.
#
# Hooks Kernel.pbReceiveItem, the call those events make, instead of shipping an edited
# Data/Map038.rxdata, so it does not clash with other mods or map updates. To cover
# another giveaway, add its map id and items to GIVEAWAYS.
#
# The multiplier, or off, is a setting on the title screen (Reborn Tools Settings); without the
# pack's core file it stays at 20x. A second setting, Candy Sell Value, keeps the free candies from
# becoming free money: what a shop pays for an Exp. Candy can be divided by the multiplier, or be 0.

module CandyMultiplier
  MULTIPLIER = 20 # the default
  CHOICES = [2, 5, 10, 20, 50, 100].freeze
  EXP_CANDIES = %i[EXPCANDYXS EXPCANDYS EXPCANDYM EXPCANDYL EXPCANDYXL].freeze
  GIVEAWAYS = { 38 => EXP_CANDIES }.freeze # map id => items multiplied there

  # The chosen multiplier, false when off.
  def self.multiplier
    chosen = defined?(RebornSettings) ? RebornSettings.value(:candy) : nil
    chosen.nil? ? MULTIPLIER : chosen
  end

  def self.applies?(item)
    return false unless multiplier
    return false if $game_switches && $game_switches[:Randomized_Challenge] # item is remapped there
    return false if !$game_map
    items = GIVEAWAYS[$game_map.map_id]
    !items.nil? && items.include?(item)
  end

  # What a shop pays per Exp. Candy (before the game halves it) under the Candy Sell Value setting: the
  # price as it is (Off), divided by the multiplier ('scaled', a candy is never worth less than 1), or 0.
  def self.sell_price(item, price)
    return price unless EXP_CANDIES.include?(item) && price.is_a?(Integer) && price > 0
    case defined?(RebornSettings) ? RebornSettings.value(:candy_sell) : false
    when 'zero' then 0
    when 'scaled' then multiplier ? [price / multiplier, 1].max : price
    else price
    end
  end

  # The multiplied amount, cut to the room left in the bag (the game drops the rest of a stack
  # without a word), but never less than the game itself would give.
  def self.amount(item, quantity)
    room = BAGMAXPERSLOT - $PokemonBag.pbQuantity(item)
    [[quantity * multiplier, room].min, quantity].max
  end

  # Wraps Kernel.pbReceiveItem by alias, never by prepend. An F12 soft reset runs every script
  # again in the same Ruby, and the game's randomizer takes a new alias of pbReceiveItem: it
  # would copy a prepended hook, whose super then finds the randomizer's new method, and the
  # first item received would loop until "stack level too deep".
  def self.install
    # The old standalone mod (1.0.0) prepended CandyMultiplier::Hook. A copy of it left in
    # patch/Mods under another name loads before this file, and an alias over a prepended method
    # loops on the first item received, so its method is taken off.
    Hook.send(:remove_method, :pbReceiveItem) if const_defined?(:Hook, false) && Hook.method_defined?(:pbReceiveItem, false)

    game = Kernel.singleton_class.instance_method(:pbReceiveItem)
    return if game.original_name == :candy_multiplier_pbReceiveItem # already on

    Kernel.singleton_class.send(:define_method, :candy_multiplier_pbReceiveItem) do |item, quantity = 1, plural = nil|
      boost = quantity >= 1 && CandyMultiplier.applies?(item)
      amount = boost ? CandyMultiplier.amount(item, quantity) : quantity
      result = game.bind_call(self, item, amount, plural)
      if boost && amount < quantity * CandyMultiplier.multiplier
        Kernel.pbMessage(_INTL("Your Bag can't hold more than {1} {2}.", BAGMAXPERSLOT, plural || getItemName(item)))
      end
      result
    end
    Kernel.singleton_class.send(:alias_method, :pbReceiveItem, :candy_multiplier_pbReceiveItem)
  end
end

if defined?(RebornSettings)
  RebornSettings.add(:candy_sell, "Candy Sell Value",
                     "What shops pay for Exp. Candies. Scaled: the price divided by the Candy Multiplier. Zero: nothing.",
                     values: [false, 'scaled', 'zero'], labels: [_INTL("Off"), _INTL("Scaled"), _INTL("Zero")], default: false,
                     worths: [2, 1, 0])   # what shops pay, most first: a draft that limits it to 1 requires Scaled or Zero
  RebornSettings.add(:candy, "Candy Multiplier", "Exp. Candies from the Grand Hall's trainers and Sunkern.",
                     values: [false, *CandyMultiplier::CHOICES], default: CandyMultiplier::MULTIPLIER, off: 1,
                     labels: [_INTL("Off"), *CandyMultiplier::CHOICES.map { |n| "#{n}x" }])
end
CandyMultiplier.install

# The shop's price list, which the sell screen, "can I sell this" and the payout all read. The selling screens only
# exist with the pack's core, which also provides the hook.
if defined?(RebornHook)
  RebornHook.around('PokemonMartAdapter', :getPrice, :candy_sell) do |game, item, selling = false|
    price = game.call(item, selling)
    selling ? CandyMultiplier.sell_price(item, price) : price
  end
end
