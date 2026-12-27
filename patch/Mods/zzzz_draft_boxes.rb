# Draft Boxes: with a draft linked through the draft connector, the PC keeps drafted and undrafted Pokémon apart.
#
# The setting picks which side comes first: Drafted first (the default) or Undrafted first. A Pokémon the game sends to
# the PC by itself (caught or given with a full party, or a party member sent over to make room) goes to the first box
# with room when it is on the side that comes first, and to the last box with room when it isn't. "Sort by Draft" in
# the box menu does the same for everyone already stored: the first side packed from Box 1 on, the other into the
# last boxes, starting at a box's first slot so new arrivals fill the gap between. Each side keeps its order. Eggs
# follow their species, as the Pokémon they hatch into will. The party is never touched.
#
# Without the connector, or while its draft isn't in force, or with the setting off, the game's own placement holds
# and the box menu shows nothing new.

module DraftBoxes
  SETTING = :draft_boxes
  BOX_MENU = "What do you want to do?".freeze   # the box menu's question (Scripts/Storage.rb pbBoxCommands)

  class << self
    attr_accessor :menu   # the PC screen while its box menu is about to open

    def active?
      RebornSettings.on?(SETTING) && RebornDraft.in_force?
    end

    def drafted_first?
      RebornSettings.value(SETTING) != 'undrafted_first'
    end

    # Whether this Pokémon goes on the side that fills from Box 1.
    def first?(pkmn)
      RebornDraft.drafted?(pkmn.species, pkmn.form) == drafted_first?
    end

    # The box the game should store this Pokémon in: the first with room from its side, or nil (all full).
    def box_for(storage, pkmn)
      order = (0...storage.maxBoxes).to_a
      order.reverse! unless first?(pkmn)
      order.find { |box| storage.pbFirstFreePos(box) >= 0 }
    end

    # Runs the block with the storage's current box pointed at the box this Pokémon belongs in, then puts the current
    # box back, so the PC still opens where the player left it. The game stores in the current box when it has room.
    def pointed(storage, pkmn)
      box = storage && pkmn && active? && box_for(storage, pkmn)
      return yield unless box

      current = storage.currentBox
      storage.currentBox = box
      begin
        yield
      ensure
        storage.currentBox = current
      end
    end

    # Moves every stored Pokémon to its side. The whole layout is planned first and written only if it holds exactly
    # the Pokémon found, each once, so none can be lost or doubled. Returns [first side's count, other side's count],
    # or nil if the plan didn't check out (nothing moved).
    def sort(storage)
      slots = (0...storage.maxBoxes).flat_map { |box| (0...storage.maxPokemon(box)).map { |i| [box, i] } }
      stored = slots.map { |box, i| storage[box, i] }.compact
      front, back = stored.partition { |pkmn| first?(pkmn) }
      plan = Array.new(slots.length)
      front.each_with_index { |pkmn, n| plan[n] = pkmn }
      start = back_start(storage, slots, front.length, back.length)
      back.each_with_index { |pkmn, n| plan[start + n] = pkmn }
      return nil unless same?(plan.compact, stored)

      slots.each_with_index { |(box, i), n| storage[box, i] = plan[n] }
      [front.length, back.length]
    end

    # The box menu's command, run from the PC screen.
    def sort_from_menu(screen)
      scene = screen.scene
      return screen.pbDisplay(_INTL("Put down the Pokémon you're holding first.")) if screen.pbHeldPokemon
      unless scene.aGetMultiSelArray.empty?
        return screen.pbDisplay(_INTL("Deselect your Pokémon first."))
      end

      first, last = drafted_first? ? [_INTL("drafted"), _INTL("undrafted")] : [_INTL("undrafted"), _INTL("drafted")]
      return unless screen.pbConfirm(_INTL("Move {1} Pokémon to the first boxes and {2} ones to the last boxes?",
                                           first, last))

      counts = sort(screen.storage)
      return screen.pbDisplay(_INTL("Nothing was moved: the boxes didn't add up.")) if counts.nil?

      scene.pbHardRefresh
      screen.pbDisplay(_INTL("Sorted {1} {2} and {3} {4} Pokémon.", counts[0], first, counts[1], last))
    end

    private

    # Where the other side starts: at the first slot of the latest box that leaves it room to the end without
    # overlapping the first side; with no such box, right after the first side.
    def back_start(storage, slots, front_count, back_count)
      return slots.length if back_count.zero?
      starts = slots.each_index.select { |n| slots[n][1].zero? }
      fits = starts.select { |n| n >= front_count && slots.length - n >= back_count }
      fits.max || front_count
    end

    def same?(placed, stored)
      placed.length == stored.length && placed.map(&:object_id).sort == stored.map(&:object_id).sort
    end
  end
end

RebornSettings.add(DraftBoxes::SETTING, "Draft Boxes",
                   "With a draft linked: which Pokémon the PC fills from Box 1. The others fill from the last box.",
                   values: [false, 'drafted_first', 'undrafted_first'],
                   labels: ["Off", "Drafted first", "Undrafted first"], default: 'drafted_first')

# Every Pokémon the game stores by itself passes through here (Battle_Peer.rb, Utilities.rb, AllGen's copy of this
# method).
RebornHook.around('PokemonStorage', :pbStoreCaught, :draft_boxes) do |game, pkmn|
  DraftBoxes.pointed(self, pkmn) { game.call(pkmn) }
end

# A catch (Battle_Modules.rb, AllGen's Battle.rb) and a gift (Utilities.rb) read the current box before storing and
# say it "was full" when the Pokémon lands elsewhere, so they are pointed already: the message stays true. A party
# member sent over instead is pointed again on its own way into the PC.
RebornHook.around('PokeBattle_BattleCommon', :pbStorePokemon, :draft_boxes) do |game, pokemon, *rest|
  DraftBoxes.pointed($PokemonStorage, pokemon) { game.call(pokemon, *rest) }
end

RebornHook.around('Object', :addPkmnToPartyOrPC, :draft_boxes) do |game, pokemon, *rest|
  DraftBoxes.pointed($PokemonStorage, pokemon) { game.call(pokemon, *rest) }
end

# The box menu (Jump, Wallpaper, ..., Sort Box, Sort PC, Cancel) gets "Sort by Draft" above Cancel.
RebornHook.around('PokemonStorageScreen', :pbBoxCommands, :draft_boxes) do |game, *args|
  DraftBoxes.menu = DraftBoxes.active? ? self : nil
  begin
    game.call(*args)
  ensure
    DraftBoxes.menu = nil
  end
end

RebornHook.around('PokemonStorageScreen', :pbShowCommands, :draft_boxes) do |game, msg, commands|
  screen = DraftBoxes.menu
  next game.call(msg, commands) unless screen.equal?(self) && msg == _INTL(DraftBoxes::BOX_MENU) &&
                                       commands.last == _INTL("Cancel")

  DraftBoxes.menu = nil   # only the menu itself; the questions its commands ask go through untouched
  at = commands.length - 1
  choice = game.call(msg, commands[0...at] + [_INTL("Sort by Draft"), commands.last])
  next choice if choice < at
  next choice - 1 if choice > at

  DraftBoxes.sort_from_menu(self)
  -1   # the menu's "closed" answer: it does nothing more
end
