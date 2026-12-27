# Gun: a free, never-ending Bag item that helps with catching a wandering wild Pokémon by shooting it down to 1% of the
# HP it has left.
#
# The Gun sits in the Bag's Key Items tab and is used from the battle Bag like a Poké Ball: it takes the player's
# turn. (It carries the game's battleitem flag, which the battle Bag needs to skip the "use on which Pokémon" step and
# which would file it under Medicine, so pbGetPocket is told otherwise below.) It works only on Pokémon met by walking, fishing, Rock Smash, Headbutt and the like. It refuses in Trainer
# battles, scripted (static) encounters, boss and SOS battles, online battles, and with two foes on the field (a Poké
# Ball can't aim then either). The shot never knocks a Pokémon out.
#
# A shot Pokémon is not for hurting: the player's own Pokémon take pity and refuse any move that would damage it (see
# Gun.harms?). The target can still attack, and the player can always run from it, whatever traps them. A shot Pokémon that is caught dies: the game says so and the Pokémon goes
# neither to the party nor to a box, as if it were released (the Pokédex still counts it).
#
# Outside battle the Bag's Use asks what to shoot, and nothing is hurt: the sky gets a Pidgey, a party Pokémon gets a
# wagging tail and a guilty player (and one friendship point, because it thinks you were playing). Once the player has
# shot a wild Pokémon, the Pokémon Center nurse now and then mentions the maniac out there shooting wild Pokémon.
#
# The Gun is never written into a save, so a save made with this mod still loads without it. The mod puts the Gun back
# in the Bag whenever the Bag opens, and a new game or an old save gets it the same way. Turned off in Reborn Tools
# Settings, the Bag takes it out instead and the nurse says nothing; a Pokémon shot before keeps its wound.

module Gun
  ITEM = :GUN
  SHOT_PERCENT = 99

  DATA = {
    name: "Gun",
    desc: "Go ahead. Try it.",
    price: 0, image: "gun", battleitem: true, noUse: true, repeatableUse: true
  }.freeze

  # Moves with no damage of their own that still wear the target down, or call a move nobody can vet.
  PITY_STATUS = %i[TOXIC POISONPOWDER POISONGAS TOXICTHREAD ICKYINJECTION WILLOWISP LEECHSEED NIGHTMARE PERISHSONG].freeze
  PITY_CALLERS = %i[METRONOME COPYCAT MIRRORMOVE ASSIST NATUREPOWER MEFIRST].freeze

  @random_depth = 0

  NURSE_ODDS = 3   # one heal in this many gets a nurse line, once a wild Pokémon has been shot
  NURSE_LINES = [
    "By the way, I've heard there's some maniac out there shooting wild Pokémon. Please be careful!",
    "Do take care out there. People say someone has been shooting wild Pokémon, and nobody knows who."
  ].freeze

  class << self
    # Runs a random encounter (the game's own step, fishing and similar entry points) so the Gun knows the battle is one.
    def random_encounter
      @random_depth += 1
      yield
    ensure
      @random_depth -= 1
    end

    def random?
      @random_depth > 0
    end

    # The Bag's last tab, Key Items.
    def pocket
      pbPocketNames.length - 1
    end

    def register
      $cache.items[ITEM] ||= ItemData.new(ITEM, DATA.dup) if $cache && $cache.items
    end

    def on?
      RebornSettings.on?(:gun)
    end

    # Puts the Gun in the Bag unless it is already there; turned off, takes it out.
    def give(bag)
      return unless bag
      return take(bag) unless on?
      register
      bag.pbStoreItem(ITEM) if bag.pbQuantity(ITEM) <= 0
    end

    def take(bag)
      bag.pockets.each { |pocket| pocket.delete(ITEM) }
      bag.contents.delete(ITEM)
      [bag.registeredItems, bag.favoriteItems].each { |list| list && list.delete(ITEM) }
    end

    # Runs the block without the Gun in the Bag, so what it writes holds none, then puts everything back as it was.
    def without
      bag = $PokemonBag
      return yield unless bag && bag.pbQuantity(ITEM) > 0
      kept = { pockets: bag.pockets.map { |pocket| pocket.index(ITEM) }, qty: bag.contents[ITEM],
               lists: [bag.registeredItems, bag.favoriteItems].map { |list| list && list.index(ITEM) } }
      take(bag)
      yield
    ensure
      restore(bag, kept) if kept
    end

    def restore(bag, kept)
      bag.contents[ITEM] = kept[:qty]
      bag.pockets.each_with_index { |pocket, i| pocket.insert(kept[:pockets][i], ITEM) if kept[:pockets][i] }
      [bag.registeredItems, bag.favoriteItems].each_with_index do |list, i|
        list.insert(kept[:lists][i], ITEM) if list && kept[:lists][i]
      end
    end

    # The damage of one shot at `hp`: never all of it.
    def damage(hp)
      hp * SHOT_PERCENT / 100
    end

    # Why the Gun can't be used in this battle, or nil.
    def refusal(battle)
      if battle.opponent
        _INTL("The Gun can't be used against a Trainer's Pokémon.")
      elsif battle.isOnline? || $game_switches[:No_Catching]
        _INTL("The Gun can't be used here.")
      elsif !random?
        _INTL("The Gun only works on wandering wild Pokémon.")
      end
    end

    def target_refusal(target)
      if target.isbossmon || target.issossmon
        _INTL("The Gun can't be used on this Pokémon.")
      elsif damage(target.hp) < 1
        _INTL("{1} is too weak to shoot.", target.pbThis)
      end
    end

    # Whether this move would hurt a foe: it deals damage, wears the target down, or calls a move that might.
    def harms?(user, move)
      move.basedamage > 0 || move.betterCategory(user, move.type) != :status ||
        PITY_STATUS.include?(move.move) || PITY_CALLERS.include?(move.move) ||
        (move.move == :CURSE && user.hasType?(:GHOST))
    end

    # The shot foe facing the battler at `index`, or nil.
    def shot_foe(battle, index)
      user = battle.battlers[index]
      [user.pbOpposing1, user.pbOpposing2].find { |foe| !foe.isFainted? && shot?(foe.pokemon) }
    end

    # The shot foe the player's Pokémon at `index` won't hurt, or nil.
    def pitied(battle, index)
      battle.pbOwnedByPlayer?(index) ? shot_foe(battle, index) : nil
    end

    # Marked on the Pokémon itself, so it still counts if the Pokémon escapes and is caught in a later battle.
    def shot?(pokemon)
      pokemon.instance_variable_get(:@gun_shot) == true
    end

    # The one foe the Gun can aim at (like a Poké Ball it can't pick between two), or why not.
    def target_of(battler)
      foes = [battler.pbOpposing1, battler.pbOpposing2].reject(&:isFainted?)
      return [nil, _INTL("But there was no target...")] if foes.empty?
      return [nil, _INTL("It's impossible to aim when there are two Pokémon!")] if foes.length > 1
      [foes.first, target_refusal(foes.first)]
    end

    # Before the turn is spent: true when the Gun can be fired. Remembers the target for `fire`.
    def check(battler, scene)
      battle = battler.battle
      give($PokemonBag)   # the Bag took the Gun out when it was picked; a refusal must not cost it
      reason = refusal(battle)
      target, reason = target_of(battler) unless reason
      scene.pbDisplay(reason) if reason
      battle.instance_variable_set(:@gun_target, reason ? nil : target)
      reason.nil?
    end

    def shots_fired
      $PokemonGlobal && $PokemonGlobal.gun_shots.to_i || 0
    end

    # The Bag's Use outside battle.
    def use_in_field
      case Kernel.pbMessage(_INTL("Shoot what?"), [_INTL("The sky"), _INTL("A party Pokémon"), _INTL("Nothing")], 3)
      when 0 then shoot_sky
      when 1 then aim_at_party
      end
    end

    def shoot_sky
      Kernel.pbMessage(_INTL("You aim the Gun at the sky..."))
      pbSEPlay("Explosion1", 70)
      pbWait(150)
      Kernel.pbMessage(_INTL("Something small tumbles out of the sky and lands at your feet."))
      Kernel.pbMessage(_INTL("It's a Pidgey."))
      Kernel.pbMessage(_INTL("...It had a family."))
    end

    def aim_at_party
      if $Trainer.pokemonCount == 0
        Kernel.pbMessage(_INTL("There is no Pokémon."))
        return
      end
      pokemon = choose_party_member
      return unless pokemon
      Kernel.pbMessage(_INTL("You aim the Gun at {1}...", pokemon.name))
      Kernel.pbMessage(_INTL("{1} looks up at you and wags its tail.", pokemon.name))
      Kernel.pbMessage(_INTL("You put the Gun away."))
      Kernel.pbMessage(_INTL("You feel terrible."))
      pokemon.happiness = [pokemon.happiness + 1, 255].min
    end

    # The party Pokémon the player picks (never an Egg), or nil.
    def choose_party_member
      pokemon = nil
      pbFadeOutIn(99999) {
        screen = PokemonScreen.new(PokemonScreen_Scene.new, $Trainer.party)
        screen.pbStartScene(_INTL("Aim at which Pokémon?"), false)
        loop do
          chosen = screen.pbChoosePokemon
          break if chosen < 0
          pokemon = $Trainer.party[chosen]
          break unless pokemon.isEgg?
          pbPlayBuzzerSE
          screen.pbDisplay(_INTL("You can't aim at an Egg."))
          pokemon = nil
        end
        screen.pbEndScene
      }
      pokemon
    end

    # At a Pokémon Center, right after the party is healed.
    def nurse_line
      return unless on? && shots_fired > 0 && rand(NURSE_ODDS) == 0
      Kernel.pbMessage(NURSE_LINES.sample)
    end

    def fire(battler, battle)
      give($PokemonBag)
      target = battle.instance_variable_get(:@gun_target)
      battle.instance_variable_set(:@gun_target, nil)
      return unless target && !target.isFainted?
      battle.pbDisplayBrief(_INTL("{1} fired the Gun at {2}!", battle.pbPlayer.name, target.pbThis(true)))
      battle.scene.pbDamageAnimation(target, 0)
      target.pbReduceHP(damage(target.hp), true, false)
      target.pokemon.instance_variable_set(:@gun_shot, true)
      $PokemonGlobal.gun_shots = shots_fired + 1 if $PokemonGlobal
      battle.pbDisplay(_INTL("{1} was badly wounded!", target.pbThis))
    end
  end
end

# How many wild Pokémon the player has shot (the nurse remembers).
PokemonGlobalMetadata.class_eval { attr_accessor :gun_shots }

RebornSettings.add(:gun, "Gun", "A free Gun in Key Items that weakens wandering wild Pokémon.")

Gun.register

ItemHandlers::BattleUseOnBattler.add(Gun::ITEM, lambda { |item, battler, scene| Gun.check(battler, scene) })
ItemHandlers::UseFromBag.add(Gun::ITEM, proc { |item| Gun.use_in_field; next 1 })
ItemHandlers::UseInBattle.add(Gun::ITEM, proc { |item, battler, battle| Gun.fire(battler, battle) })

# The Bag hands the Gun over when it opens, in the field and in battle.
RebornHook.around('PokemonBag_Scene', :pbStartScene, :gun) do |game, bag, *rest|
  Gun.give(bag)
  game.call(bag, *rest)
end

# A shot Pokémon that is caught dies instead of being stored.
RebornHook.around('PokeBattle_BattleCommon', :pbStorePokemon, :gun) do |game, pokemon, *rest|
  next game.call(pokemon, *rest) unless Gun.shot?(pokemon)

  pbDisplayPaused(_INTL("{1} died of its gunshot wounds.", pokemon.name))
end

# The player's Pokémon won't choose a move that would hurt a shot foe...
RebornHook.around('PokeBattle_Battle', :pbCanChooseMove?, :gun) do |game, index, move_index, show, *rest|
  next false unless game.call(index, move_index, show, *rest)

  foe = Gun.pitied(self, index)
  move = foe && battlers[index].moves[move_index]
  next true unless move && Gun.harms?(battlers[index], move)

  pbDisplayPaused(_INTL("{1} can't bring itself to hurt the wounded {2}!", battlers[index].pbThis, foe.name)) if show
  false
end

# ...and doesn't fall back on Struggle when every move is ruled out.
RebornHook.around('PokeBattle_Battle', :pbAutoChooseMove, :gun) do |game, index, *rest|
  foe = Gun.pitied(self, index)
  next game.call(index, *rest) unless foe && (0..3).none? { |i| pbCanChooseMove?(index, i, false) }

  pbDisplayPaused(_INTL("{1} can't bring itself to hurt the wounded {2}!", battlers[index].pbThis, foe.name))
  false
end

# A shot Pokémon can always be run from, however the player is trapped (Mean Look, Arena Trap, Ingrain, trapping moves)
# and whatever the Speed roll says: the player's Pokémon won't fight it, so the battle must be able to end. The game's
# own refusals for scripted battles (Can't escape!) still apply.
RebornHook.around('PokeBattle_Battle', :pbRun, :gun) do |game, index, during = false|
  next game.call(index, during) if during || @opponent || @cantescape || $game_switches[:Never_Escape] ||
                                   Gun.pitied(self, index).nil?

  pbSEPlay("escape", 100)
  pbDisplayPaused(_INTL("Got away safely!"))
  @decision = 3
  1
end

# The Gun works only on encounters the game itself rolls.
RebornHook.around('Object', :pbBattleOnStepTaken, :gun) { |game, *args| Gun.random_encounter { game.call(*args) } }
RebornHook.around('Object', :pbEncounter, :gun) { |game, *args| Gun.random_encounter { game.call(*args) } }

# Medicine is where the game files battle items; the Gun lives in Key Items instead.
RebornHook.around('Object', :pbGetPocket, :gun) { |game, item| item == Gun::ITEM ? Gun.pocket : game.call(item) }

# The Pokémon Center event asks this once the party is healed; the nurse speaks first.
RebornHook.around('Kernel', :pbPokerus?, :gun, singleton: true) { |game, *args| Gun.nurse_line; game.call(*args) }

# Saves are written without the Gun (see the top of this file).
RebornHook.around('Object', :saveNew, :gun) { |game, *args| Gun.without { game.call(*args) } }
RebornHook.around('Object', :makeSaveHash, :gun) { |game, *args| Gun.without { game.call(*args) } }
