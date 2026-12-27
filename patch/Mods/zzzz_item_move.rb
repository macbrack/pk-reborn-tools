# Item Move: a "Move" entry in the party screen's Item menu (Use / Give / Take / Move), and in the PC's Item command
# on a Pokémon that holds something (Take / Move / Cancel; the target is picked with the box cursor, in any box or the
# party tab). It sends the chosen Pokémon's held item straight to another Pokémon, and if that one holds an item the
# two swap. Nothing passes
# through the Bag, so no item can be lost or duplicated, and the Bag's capacity never matters.
#
# The game's own limits hold on both sides: Eggs can't hold items, Mail stays where it is (taking it loses the
# message), the Blue and Red Orbs stay with Kyogre and Groudon, and Z-Crystals are left to the Bag (the game ties
# a crystal to the holder's Z-Moves). Each Pokémon's form is re-checked afterwards, as when the game gives or takes
# an item, so a Pokémon that changes form with its item (Arceus plates, Silvally memories, Giratina's orb...) does.

module ItemMove
  Z_CRYSTAL = "Z-Crystals can't be moved. Take it back to the Bag and give it again.".freeze

  class << self
    attr_accessor :screen   # the Move context while the party screen's Item menu is open
    attr_accessor :box      # { screen:, pokemon: } while the PC's Item command is open
    attr_accessor :carried  # the item's icon sprite while the box cursor is choosing where it goes

    # Why `item` can't go to `receiver`, or nil.
    def refusal(item, receiver)
      return _INTL("Eggs can't hold items.") if receiver.isEgg?
      return _INTL("Mail must be removed before holding an item.") if receiver.mail
      name = getItemName(item)
      return _INTL("The Blue Orb can't be held!") if name == "Blue Orb" && receiver.species != :KYOGRE
      return _INTL("The Red Orb can't be held!") if name == "Red Orb" && receiver.species != :GROUDON
      nil
    end

    # Runs the Move command. `ctx` is what the screen it was started from provides: :from (the Pokémon whose item
    # moves), :display (shows a message), :intro (before choosing), :pick (the Pokémon chosen as target, :again for a
    # pick that isn't one, nil when backed out) and :refresh (redraws the screen). Returns true if items moved.
    def run(ctx)
      from = ctx[:from]
      return say(ctx, _INTL("{1} isn't holding anything.", from.name)) unless from.item
      return say(ctx, _INTL("Mail can't be moved. Take it off first.")) if from.mail
      return say(ctx, Z_CRYSTAL) if pbIsZCrystal?(from.item)

      ctx[:intro].call
      loop do
        to = ctx[:pick].call
        return false if to.nil?
        next if to == :again
        next say(ctx, _INTL("Choose a different Pokémon.")) if to.equal?(from)

        reason = problem(from, to)
        next say(ctx, reason) if reason

        exchange(ctx, from, to)
        ctx[:refresh].call
        return true
      end
    end

    # Move from the PC: the target is picked with the box cursor (any box, or the party tab).
    def run_in_box(ctx)
      screen = ctx[:screen]
      scene = screen.scene
      storage = screen.storage
      arrow = scene.instance_variable_get(:@sprites)["arrow"]
      item = ctx[:pokemon].item
      run(
        from: ctx[:pokemon],
        display: ->(text) { screen.pbDisplay(text) },
        intro: lambda {
          screen.pbDisplay(_INTL("Choose the Pokémon to move the item to."))
          carry(arrow, item)
        },
        pick: lambda {
          chosen = scene.pbSelectBox(storage.party)
          next nil if chosen.nil?                                  # backed out
          next :again unless chosen.is_a?(Array) && chosen.length == 2 && chosen[0] >= -1   # shortcut key, box name, ...

          storage[chosen[0], chosen[1]] || :again
        },
        refresh: -> { scene.pbHardRefresh }
      )
    ensure
      drop
    end

    # The box cursor closes its fist around the item's icon while the item is being moved (see the arrow's update
    # hook below). Dropped on every way out: placed, backed out or an error.
    def carry(arrow, item)
      drop
      icon = IconSprite.new(0, 0, arrow.viewport)
      icon.setBitmap(pbItemIconFile(item))
      icon.visible = false   # shown by the first update, once it has the cursor's position
      self.carried = icon
    end

    def drop
      icon = carried
      self.carried = nil
      icon.dispose if icon && !icon.disposed?
    end

    private

    def say(ctx, text)
      ctx[:display].call(text)
      false
    end

    def problem(from, to)
      reason = refusal(from.item, to)
      return reason if reason || !to.item
      return Z_CRYSTAL if pbIsZCrystal?(to.item)

      refusal(to.item, from)
    end

    def exchange(ctx, from, to)
      given = from.item
      taken = to.item
      from.setItem(taken)
      to.setItem(given)
      [from, to].each { |mon| refit(mon) }
      if taken
        ctx[:display].call(_INTL("{1} and {2} swapped items. {1} now holds {3} and {2} holds {4}.",
                                 from.name, to.name, getItemName(taken), getItemName(given)))
      else
        ctx[:display].call(_INTL("{1} gave its {2} to {3}.", from.name, getItemName(given), to.name))
      end
    end

    # The game's own form and ability follow-up after an item changes hands (Party.rb pbGiveItem / pbTakeItem).
    def refit(mon)
      before = mon.form
      mon.form = mon.getForm(mon)
      return if before == mon.form

      if mon.getAbilityList.length > 1
        if mon.getAbilityList.include?(mon.originalAbility)
          mon.ability = mon.originalAbility
          mon.originalAbility = nil
        else
          mon.initAbility
        end
      else
        mon.originalAbility = mon.originalAbility.nil? ? mon.ability : nil
        mon.initAbility
      end
    end
  end
end

RebornSettings.add(:item_move, "Item Move", "Move in the party's and PC's Item menus: pass a held item on.")

# Remembers which Pokémon the Item menu is for. The scene below only sees the list of commands.
RebornHook.around('PokemonScreen', :itemMenu, :item_move) do |game, id, pkmn|
  next game.call(id, pkmn) unless RebornSettings.on?(:item_move)
  scene = @scene
  party = @party
  ItemMove.screen = {
    from: pkmn,
    display: ->(text) { scene.pbDisplay(text) },
    intro: -> { scene.pbSetHelpText(_INTL("Move to which Pokémon?")) },
    pick: lambda {
      scene.pbPreSelect(id)
      to_id = scene.pbChoosePokemon(true)
      to_id.nil? || to_id < 0 ? nil : party[to_id]
    },
    refresh: -> { party.each_index { |i| scene.pbRefreshSingle(i) } }
  }
  begin
    game.call(id, pkmn)
  ensure
    ItemMove.screen = nil
  end
end

# Adds "Move" above Cancel in that menu. Picking it runs the move and then answers Cancel's index, which the game's
# menu ignores.
RebornHook.around('PokemonScreen_Scene', :pbShowCommands, :item_move) do |game, helptext, commands, *rest|
  ctx = ItemMove.screen
  next game.call(helptext, commands, *rest) unless ctx && commands.last == _INTL("Cancel") && commands.length == 4 &&
                                                   commands.first(3) == [_INTL("Use"), _INTL("Give"), _INTL("Take")]

  shown = commands[0...-1] + [_INTL("Move"), commands.last]
  choice = game.call(helptext, shown, *rest)
  next choice unless choice == shown.length - 2

  ItemMove.run(ctx)
  shown.length - 1
end

# The PC's Item command on a Pokémon that holds something asks "Take this X?" (Yes/No). While that one question is
# open it becomes Take / Move / Cancel; the game's own Take code still runs on Take.
RebornHook.around('PokemonStorageScreen', :pbItem, :item_move) do |game, selected, heldpoke|
  next game.call(selected, heldpoke) unless RebornSettings.on?(:item_move)
  pokemon = heldpoke || @storage[selected[0], selected[1]]
  ItemMove.box = { screen: self, pokemon: pokemon }
  begin
    game.call(selected, heldpoke)
  ensure
    ItemMove.box = nil
  end
end

RebornHook.around('PokemonStorageScreen', :pbConfirm, :item_move) do |game, text|
  ctx = ItemMove.box
  pokemon = ctx && ctx[:pokemon]
  next game.call(text) unless pokemon && pokemon.item && text == _INTL("Take this {1}?", getItemName(pokemon.item))

  choice = pbShowCommands(_INTL("Do what with the {1}?", getItemName(pokemon.item)),
                          [_INTL("Take"), _INTL("Move"), _INTL("Cancel")])
  next true if choice == 0

  ItemMove.run_in_box(ctx) if choice == 1
  false
end

# Keeps the carried icon under the cursor's closed hand, where the box draws a Pokémon it is holding.
RebornHook.around('PokemonBoxArrow', :update, :item_move) do |game|
  game.call
  icon = ItemMove.carried
  next unless icon && !icon.disposed?

  @handsprite.changeBitmap(@quickswap ? "fistq" : "fist")
  icon.x = x
  icon.y = y + 16
  icon.z = z - 1
  icon.visible = visible
end
