# Power Items: choose how many EVs the six Power items give per battle (the game fixes it at 32).
#
# Select a Power Weight, Bracer, Belt, Lens, Band or Anklet in the Bag and pick "EV Boost" to set the amount for all
# six. The Pokémon's own limits still apply (252 per stat, 510 in total), so the top choice, 256, simply fills a stat
# in one battle. The Canon Power items, Macho Brace and Pokérus are left as the game has them.
#
# The amount is one of the pack's settings (RebornSettings), so it is the same for every save and the title screen's
# Reborn Tools Settings can change it or turn the mod off. Saves from before kept it in the save
# ($PokemonGlobal.power_item_ev): the first time such a save plays, its amount becomes the setting.
#
# The game adds its 32 inside Battle#pbGainEvs. Rather than copy that method, the hook hands it a single yield on the
# item's stat, with the item hidden, so the game applies its own Pokérus bonus, caps and Nuzlocke-style switches.

module PowerItems
  DEFAULT = 32
  CHOICES = [4, 8, 16, 32, 64, 96, 128, 192, 256].freeze
  STAT = { POWERWEIGHT: 0, POWERBRACER: 1, POWERBELT: 2, POWERLENS: 3, POWERBAND: 4, POWERANKLET: 5 }.freeze

  def self.on?
    RebornSettings.on?(:power_items)
  end

  # EVs per battle while on.
  def self.amount
    adopt_from_save
    on? ? RebornSettings.value(:power_items) : DEFAULT
  end

  def self.amount=(value)
    adopt_from_save
    RebornSettings.set(:power_items, value)
    RebornSettings.save
  end

  # An amount a save chose before it became a setting, taken over once while the setting is still at its default.
  def self.adopt_from_save
    old = $PokemonGlobal && $PokemonGlobal.power_item_ev
    return if old.nil? || old == DEFAULT || RebornSettings.chosen?(:power_items)
    RebornSettings.set(:power_items, old)
    RebornSettings.save
  end

  def self.power_item?(item)
    STAT.key?(item)
  end

  def self.menu_label
    _INTL("EV Boost: {1}", amount)
  end

  def self.choice_label(value)
    value == DEFAULT ? _INTL("{1} (game's default)", value) : value.to_s
  end

  # Asks through the Bag scene's own command list (`ask` is the game's pbShowCommands, so this list gets no EV Boost
  # entry of its own); the amount is left alone on Cancel.
  # Only the amounts a draft's limit allows in this save are offered (RebornSettings.allowed).
  def self.choose(ask)
    offered = CHOICES & RebornSettings.allowed(:power_items)
    labels = offered.map { |v| choice_label(v) } << _INTL("Cancel")
    help = _INTL("EVs per battle from Power items (now {1}).", amount)
    index = ask.call(help, labels)
    self.amount = offered[index] if index >= 0 && index < offered.length
  end
end

PokemonGlobalMetadata.class_eval { attr_accessor :power_item_ev }   # read only: where saves kept the amount before it was a setting

RebornSettings.add(:power_items, "Power Items", "EVs per battle from the six Power items. Off: the game's 32.",
                   values: [false, *PowerItems::CHOICES], default: PowerItems::DEFAULT, off: PowerItems::DEFAULT,
                   labels: [_INTL("Off"), *PowerItems::CHOICES.map { |v| PowerItems.choice_label(v) }])

# Adds "EV Boost" above Cancel in a Power item's Bag menu. Picking it opens the choice and then answers Cancel's
# index, which the Bag ignores.
RebornHook.around('PokemonBag_Scene', :pbShowCommands, :power_items) do |game, helptext, commands, *rest|
  item = @sprites && @sprites["itemwindow"] && @sprites["itemwindow"].item
  next game.call(helptext, commands, *rest) unless PowerItems.power_item?(item) && commands.last == _INTL("Cancel") &&
                                                   PowerItems.on?

  shown = commands[0...-1] + [PowerItems.menu_label, commands.last]
  choice = game.call(helptext, shown, *rest)
  next choice unless choice == shown.length - 2

  PowerItems.choose(game)
  shown.length - 1
end

# Swaps the game's fixed 32 for the chosen amount.
RebornHook.around('PokeBattle_Battle', :pbGainEvs, :power_items) do |game, pokemon, index|
  stat = PowerItems::STAT[pokemon.item]
  next game.call(pokemon, index) if stat.nil? || PowerItems.amount == PowerItems::DEFAULT

  battler = @battlers[index]
  held = pokemon.item
  yields = battler.evYield
  battler.evYield = Array.new(6) { |k| k == stat ? PowerItems.amount : 0 }
  pokemon.item = nil
  begin
    game.call(pokemon, index)
  ensure
    pokemon.item = held
    battler.evYield = yields
  end
end
