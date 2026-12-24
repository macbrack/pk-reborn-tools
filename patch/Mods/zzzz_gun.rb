# Gun: a free, never-ending Bag item that shoots a wild Pokémon down to 1% of the HP it has left.
#
# The Gun sits in the Bag's battle-item pocket and is used from the battle Bag like a Poké Ball: it takes the
# player's turn. It refuses in Trainer battles, boss and SOS battles, encounters the game won't let you catch
# and online battles, and with two foes on the field (a Poké Ball can't aim then either). The shot never knocks a Pokémon out. A Pokémon that was shot dies if you catch it: the game
# says so and the Pokémon goes neither to the party nor to a box, as if it were released (the Pokédex still counts it).
#
# The Gun is never written into a save, so a save made with this mod still loads without it. The mod puts the Gun
# back in the Bag whenever the Bag opens, and a new game or an old save gets it the same way.

module Gun
  ITEM = :GUN
  SHOT_PERCENT = 99

  DATA = {
    name: "Gun",
    desc: "Shoots a wild Pokémon for 99% of the HP it has left. A Pokémon that was shot dies if you catch it.",
    price: 0, image: "gun", battleitem: true, noUse: true, repeatableUse: true
  }.freeze

  class << self
    def register
      $cache.items[ITEM] ||= ItemData.new(ITEM, DATA.dup) if $cache && $cache.items
    end

    # Puts the Gun in the Bag unless it is already there.
    def give(bag)
      return unless bag
      register
      bag.pbStoreItem(ITEM) if bag.pbQuantity(ITEM) <= 0
    end

    # Runs the block without the Gun in the Bag, so what it writes holds none, then puts everything back as it was.
    def without
      bag = $PokemonBag
      return yield unless bag && bag.pbQuantity(ITEM) > 0
      kept = { pockets: bag.pockets.map { |pocket| pocket.index(ITEM) }, qty: bag.contents[ITEM],
               lists: [bag.registeredItems, bag.favoriteItems].map { |list| list && list.index(ITEM) } }
      bag.pockets.each { |pocket| pocket.delete(ITEM) }
      bag.contents.delete(ITEM)
      [bag.registeredItems, bag.favoriteItems].each { |list| list && list.delete(ITEM) }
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
      end
    end

    def target_refusal(target)
      if target.isbossmon || target.issossmon
        _INTL("The Gun can't be used on this Pokémon.")
      elsif damage(target.hp) < 1
        _INTL("{1} is too weak to shoot.", target.pbThis)
      end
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
      target, reason = battle.opponent || battle.isOnline? || $game_switches[:No_Catching] ? [nil, refusal(battle)] : target_of(battler)
      scene.pbDisplay(reason) if reason
      battle.instance_variable_set(:@gun_target, reason ? nil : target)
      reason.nil?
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
      battle.pbDisplay(_INTL("{1} was badly wounded!", target.pbThis))
    end
  end
end

Gun.register

ItemHandlers::BattleUseOnBattler.add(Gun::ITEM, lambda { |item, battler, scene| Gun.check(battler, scene) })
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

# Saves are written without the Gun (see the top of this file).
RebornHook.around('Object', :saveNew, :gun) { |game, *args| Gun.without { game.call(*args) } }
RebornHook.around('Object', :makeSaveHash, :gun) { |game, *args| Gun.without { game.call(*args) } }
