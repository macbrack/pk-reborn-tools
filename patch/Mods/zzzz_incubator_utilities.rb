# Incubator Utilities: batch tools for the Day Care Incubator in Pokémon Reborn.
#
# The Incubator (Obsidia Day Care, map 106) is an event whose menu offers "Wait for Egg",
# "Hatch Eggs" and "Cancel". This mod adds one entry, "Incubator Tools", to that menu. It
# opens a submenu that cuts walking and clicking, and changes no odds:
#   Breed Eggs         make many Day Care eggs at once, optionally discarding non-shiny ones
#   Hatch Box          hatch every egg in a box (or the party) with no animation
#   Egg Filter         when on, Breed Eggs keeps only shiny eggs and discards the rest
#
# Because the entry sits in the Incubator's own menu, it exists only once the player has
# bought the machine and only at the Day Care. The menu is recognised by its three labels
# (INCUBATOR_CHOICES), so a game update that renames them needs the constant updated.

module IncubatorUtilities
  INCUBATOR_CHOICES = ["Wait for Egg", "Hatch Eggs", "Cancel"].freeze
  TOOLS_LABEL = "Incubator Tools".freeze
  BATCH_SIZES = [10, 30, 100, 300].freeze

  class << self
    attr_accessor :capture, :skip_hatch_animation

    def incubator_menu?(choices)
      choices == INCUBATOR_CHOICES
    end

    # --- settings -----------------------------------------------------------------
    def shiny_filter?
      $PokemonGlobal.incubator_shiny_filter == true
    end

    def filter_label
      shiny_filter? ? _INTL("On") : _INTL("Off")
    end

    def toggle_filter
      $PokemonGlobal.incubator_shiny_filter = !shiny_filter?
    end

    def keep_egg?(egg, filter_on = shiny_filter?)
      !filter_on || egg.isShiny?
    end

    # --- storage helpers ----------------------------------------------------------
    def box_name(box)
      $PokemonStorage[box].name
    end

    # The first empty [box, index] in the PC, searching every box starting at the current
    # one. The game's own pbStoreCaught skips the box just before the current box, so eggs
    # are placed in a slot found here instead of trusting it.
    def first_free_slot
      boxes = $PokemonStorage.maxBoxes
      start = $PokemonStorage.currentBox
      boxes.times do |offset|
        box = (start + offset) % boxes
        (0...$PokemonStorage.maxPokemon(box)).each do |i|
          return [box, i] unless $PokemonStorage[box, i]
        end
      end
      nil
    end

    # --- menu ---------------------------------------------------------------------
    def open_menu
      loop do
        commands = [_INTL("Breed Eggs"), _INTL("Hatch Box"),
                    _INTL("Discard Non-Shiny Eggs: {1}", filter_label), _INTL("Cancel")]
        case Kernel.pbMessage(_INTL("Incubator tools. What do you want to do?"), commands, commands.length)
        when 0 then breed_menu
        when 1 then hatch_menu
        when 2 then toggle_filter
        else break
        end
      end
    end

    # --- breeding -----------------------------------------------------------------
    def breed_blocker
      if pbDayCareDeposited != 2
        _INTL("There aren't 2 Pokémon in the Day Care.")
      elsif pbDayCareGetCompat == 0
        _INTL("The Pokémon in the Day Care can't breed.")
      end
    end

    def breed_menu
      blocker = breed_blocker
      return Kernel.pbMessage(blocker) if blocker

      commands = BATCH_SIZES.map { |n| _INTL("{1} eggs", n) } + [_INTL("Cancel")]
      choice = Kernel.pbMessage(_INTL("How many eggs should the Incubator make? Discarding non-shiny eggs: {1}.", filter_label),
                                commands, commands.length)
      return if choice < 0 || choice >= BATCH_SIZES.length

      result = breed(BATCH_SIZES[choice])
      Kernel.pbMessage(breed_summary(result))
    end

    # Makes up to `count` Day Care eggs through the game's own generator and stores each one
    # the filter keeps in the PC. A free slot is found before every roll and the egg is
    # written straight into it, so a kept egg is never lost; with no free slot it stops.
    def breed(count)
      result = { rolled: 0, kept: [], full: false }
      filter_on = shiny_filter?
      count.times do
        slot = first_free_slot
        unless slot
          result[:full] = true
          break
        end
        egg = generate_egg
        break unless egg

        result[:rolled] += 1
        if keep_egg?(egg, filter_on)
          $PokemonStorage[slot[0], slot[1]] = egg
          result[:kept] << egg
        end
        Graphics.update if (result[:rolled] % 10).zero?
      end
      result
    end

    def generate_egg
      self.capture = []
      pbDayCareGenerateEgg
      capture.first
    ensure
      self.capture = nil
    end

    def breed_summary(result)
      kept = result[:kept]
      lines = [_INTL("The Incubator made {1} eggs. {2} sent to the PC, {3} discarded.",
                     result[:rolled], kept.length, result[:rolled] - kept.length)]
      shinies = kept.count(&:isShiny?)
      lines << _INTL("{1} of them are shiny!", shinies) if shinies > 0
      lines << _INTL("Your boxes are full.") if result[:full]
      lines.join("\n")
    end

    # --- hatching -----------------------------------------------------------------
    # [label, [pokemon...]] for the party and each box that holds eggs.
    def egg_groups
      groups = []
      party_eggs = $Trainer.party.select(&:isEgg?)
      groups << [_INTL("Party"), party_eggs] unless party_eggs.empty?
      (0...$PokemonStorage.maxBoxes).each do |box|
        eggs = (0...$PokemonStorage.maxPokemon(box)).map { |i| $PokemonStorage[box, i] }.compact.select(&:isEgg?)
        groups << [box_name(box), eggs] unless eggs.empty?
      end
      groups
    end

    def hatch_menu
      groups = egg_groups
      return Kernel.pbMessage(_INTL("There are no eggs to hatch.")) if groups.empty?

      commands = groups.map { |name, eggs| _INTL("{1} ({2})", name, eggs.length) }
      total = groups.sum { |_, eggs| eggs.length }
      commands << _INTL("Everything ({1})", total) if groups.length > 1
      commands << _INTL("Cancel")
      choice = Kernel.pbMessage(_INTL("Hatch which eggs?"), commands, commands.length)
      return if choice < 0 || choice >= commands.length - 1

      eggs = choice < groups.length ? groups[choice][1] : groups.flat_map { |_, e| e }
      return unless Kernel.pbConfirmMessage(_INTL("Hatch {1} eggs now?", eggs.length))

      hatched = hatch(eggs)
      lines = [_INTL("{1} eggs hatched!", hatched.length)]
      shinies = hatched.select(&:isShiny?)
      lines << _INTL("{1} shiny! {2}", shinies.length, shinies.first(5).map(&:name).join(", ")) unless shinies.empty?
      Kernel.pbMessage(lines.join("\n"))
    end

    # Hatches through the game's own pbHatch (OT, Pokédex, first moves, hatch map) with the
    # animation and nickname prompt skipped.
    def hatch(eggs)
      self.skip_hatch_animation = true
      eggs.each do |egg|
        egg.eggsteps = 0
        pbHatch(egg)
      end
      eggs
    ensure
      self.skip_hatch_animation = false
    end
  end
end

PokemonGlobalMetadata.class_eval { attr_accessor :incubator_shiny_filter }

RebornSettings.add(:incubator, "Incubator Tools", "Breed and hatch eggs in batches at the Day Care Incubator.")

# Adds "Incubator Tools" to the Incubator's choice menu. The game shows event choices through
# Kernel.pbMessage (Interpreter#command_101 in Scripts/Messages.rb), so the menu is changed
# there. The event's branches are Wait (0), Hatch (1), Cancel (2); the new entry is shown
# third and answers with Cancel's index after the tools close, so the event just ends.
RebornHook.around('Kernel', :pbMessage, :incubator, singleton: true) do |game, message, *rest, **options, &block|
  commands = rest[0]
  next game.call(message, *rest, **options, &block) unless commands && IncubatorUtilities.incubator_menu?(commands) &&
                                                          RebornSettings.on?(:incubator)

  shown = [commands[0], commands[1], IncubatorUtilities::TOOLS_LABEL, commands[2]]
  choice = game.call(message, shown, shown.length, *rest.drop(2), **options, &block)
  IncubatorUtilities.open_menu if choice == 2
  choice >= 2 ? 2 : choice
end

# Breed Eggs collects the generator's egg instead of sending it to the party or PC.
RebornHook.around('Object', :addPkmnToPartyOrPC, :incubator) do |game, pokemon|
  next game.call(pokemon) unless IncubatorUtilities.capture

  IncubatorUtilities.capture << pokemon
end

RebornHook.around('Object', :pbHatchAnimation, :incubator) do |game, pokemon|
  next true if IncubatorUtilities.skip_hatch_animation

  game.call(pokemon)
end
