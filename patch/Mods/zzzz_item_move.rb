# Item Move: a "Move" entry in the party screen's Item menu (Use / Give / Take / Move). It sends the chosen
# Pokémon's held item straight to another party Pokémon, and if that one holds an item the two swap. Nothing passes
# through the Bag, so no item can be lost or duplicated, and the Bag's capacity never matters.
#
# The game's own limits hold on both sides: Eggs can't hold items, Mail stays where it is (taking it loses the
# message), the Blue and Red Orbs stay with Kyogre and Groudon, and Z-Crystals are left to the Bag (the game ties
# a crystal to the holder's Z-Moves). Each Pokémon's form is re-checked afterwards, as when the game gives or takes
# an item, so a Pokémon that changes form with its item (Arceus plates, Silvally memories, Giratina's orb...) does.

module ItemMove
  Z_CRYSTAL = "Z-Crystals can't be moved. Take it back to the Bag and give it again.".freeze

  class << self
    attr_accessor :screen   # { screen:, scene:, party:, id: } while the party screen's Item menu is open

    # Why `item` can't go to `receiver`, or nil.
    def refusal(item, receiver)
      return _INTL("Eggs can't hold items.") if receiver.isEgg?
      return _INTL("Mail must be removed before holding an item.") if receiver.mail
      name = getItemName(item)
      return _INTL("The Blue Orb can't be held!") if name == "Blue Orb" && receiver.species != :KYOGRE
      return _INTL("The Red Orb can't be held!") if name == "Red Orb" && receiver.species != :GROUDON
      nil
    end

    # Runs the Move command for the Pokémon at `id`. Returns true if items moved.
    def run(ctx)
      scene = ctx[:scene]
      party = ctx[:party]
      from = party[ctx[:id]]
      return say(scene, _INTL("{1} isn't holding anything.", from.name)) unless from.item
      return say(scene, _INTL("Mail can't be moved. Take it off first.")) if from.mail
      return say(scene, Z_CRYSTAL) if pbIsZCrystal?(from.item)

      scene.pbSetHelpText(_INTL("Move to which Pokémon?"))
      loop do
        scene.pbPreSelect(ctx[:id])
        to_id = scene.pbChoosePokemon(true)
        return false if to_id.nil? || to_id < 0
        next say(scene, _INTL("Choose a different Pokémon.")) if to_id == ctx[:id]

        to = party[to_id]
        reason = problem(from, to)
        next say(scene, reason) if reason

        exchange(scene, from, to)
        scene.pbRefreshSingle(ctx[:id])
        scene.pbRefreshSingle(to_id)
        return true
      end
    end

    private

    def say(scene, text)
      scene.pbDisplay(text)
      false
    end

    def problem(from, to)
      reason = refusal(from.item, to)
      return reason if reason || !to.item
      return Z_CRYSTAL if pbIsZCrystal?(to.item)

      refusal(to.item, from)
    end

    def exchange(scene, from, to)
      given = from.item
      taken = to.item
      from.setItem(taken)
      to.setItem(given)
      [from, to].each { |mon| refit(mon) }
      if taken
        scene.pbDisplay(_INTL("{1} and {2} swapped items. {1} now holds {3} and {2} holds {4}.",
                              from.name, to.name, getItemName(taken), getItemName(given)))
      else
        scene.pbDisplay(_INTL("{1} gave its {2} to {3}.", from.name, getItemName(given), to.name))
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

# Remembers which Pokémon the Item menu is for. The scene below only sees the list of commands.
RebornSettings.add(:item_move, "Item Move", "Move in the party's Item menu: pass a held item to another Pokémon.")

RebornHook.around('PokemonScreen', :itemMenu, :item_move) do |game, id, pkmn|
  next game.call(id, pkmn) unless RebornSettings.on?(:item_move)
  ItemMove.screen = { scene: @scene, party: @party, id: id }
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
