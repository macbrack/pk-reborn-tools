# The Breeder: an old man in the Grand Hall (Opal Ward, map 38, where the game starts) takes any Egg from the party
# and gives back a level 100 shiny Ditto with 31 in every IV, nicknamed "The Breeder". He trades as often as the
# player brings Eggs.
#
# The Ditto is for breeding only: it never battles. Wherever the game would send it out, it doesn't:
#  - a battle never sends it out first, and it doesn't count as able to fight, so if nothing else in the player's
#    party can fight, the battle is lost at once, as with a fainted party (the engine can't start a battle with
#    nobody to send out);
#  - switching to it (the party screen, a replacement after a faint, U-turn, Baton Pass, Eject Button, Roar and the
#    like) says "...won't battle!";
#  - an online battle can't start while it is in the party: the other player's game knows nothing of the mark
#    (Reborn sends a party as plain stats), so the two battles would split apart.
# It still goes to the Day Care, the Incubator, trades and boxes like any Ditto. The mark is on the Pokémon itself
# (@the_breeder), so a nickname change or a trip through the PC keeps it, and its Eggs don't inherit it.
#
# The man is added to the map as it loads, instead of shipping an edited Data/Map038.rxdata, so map updates and
# other mods keep working. Deleting this file takes him away, and a save still loads: a Ditto it gave keeps its
# mark but can battle again, and if the save was made in the Grand Hall he stays until the player leaves, and
# talking to him does nothing. Turning him off in Reborn Tools Settings takes him away the same way, except that a
# Ditto he gave still never battles: the setting removes the trade, not the rule.

module Breeder
  MAP = 38
  X = 3                 # the empty corner by the Pokémon Center counter, out of every cutscene's way
  Y = 23
  SPRITE = 'trchar037'  # the Day Care Man's look
  FACING = 6            # right, into the hall
  NAME = 'The Breeder'
  TALK = 'Breeder.talk if defined?(Breeder)'

  class << self
    def breeder?(pokemon)
      !pokemon.nil? && pokemon.instance_variable_get(:@the_breeder) == true
    end

    def any?(party)
      party.any? { |pokemon| breeder?(pokemon) }
    end

    # The Ditto he gives.
    def ditto
      pokemon = PokeBattle_Pokemon.new(:DITTO, 100, $Trainer)
      pokemon.iv = [31] * 6
      pokemon.makeShiny
      pokemon.name = NAME
      pokemon.calcStats
      pokemon.heal
      pokemon.instance_variable_set(:@the_breeder, true)
      pokemon
    end

    def on?
      RebornSettings.on?(:breeder)
    end

    # The event a map event's Script command runs.
    def talk
      return unless on?
      say("I breed Pokémon. Have done all my life.")
      say("Bring me an Egg, any Egg, and I'll give you one of my Ditto for it. Shiny, level 100, perfect in every way.")
      say("Mind you, it's a lover, not a fighter. It won't battle, ever. But leave it at the Day Care and it'll breed with just about anything.")
      return say("Some challenges only allow one kind of Pokémon. I can't help you here.") if one_species_challenge?
      return say("Come back when you have an Egg with you.") unless $Trainer.party.any? { |p| p && p.isEgg? }
      index = choose_egg
      return say("Come back any time.") if index.nil?
      trade(index)
    end

    # Takes the Egg at `index` from the party and puts the Ditto in its place.
    def trade(index)
      pokemon = ditto
      $Trainer.party[index] = pokemon
      dex = $Trainer.pokedex
      dex.dexList[pokemon.species][:seen?] = true
      dex.dexList[pokemon.species][:owned?] = true
      dex.setFormSeen(pokemon)
      pokemon.pbRecordFirstMoves
      say("You handed over the Egg.")
      Kernel.pbMessage(_INTL("{1} received {2}!\\se[itemlevel]\1", $Trainer.name, pokemon.name))
      say("Take good care of it. It'll take good care of your Eggs.")
      pokemon
    end

    # The party index of the Egg the player picks, or nil.
    def choose_egg
      chosen = -1
      pbFadeOutIn(99999) {
        screen = PokemonScreen.new(PokemonScreen_Scene.new, $Trainer.party)
        chosen = screen.pbChooseAblePokemon(proc { |pokemon| pokemon.isEgg? }, false, false)
      }
      chosen >= 0 ? chosen : nil
    end

    # Challenge runs where every new Pokémon turns into one species (Pokemon.rb's Just_Budew / Just_Vulpix).
    def one_species_challenge?
      $game_switches[:Just_Budew] || $game_switches[:Just_Vulpix]
    end

    def say(text)
      Kernel.pbMessage(_INTL(text))
      nil
    end

    # Puts the man on `map` (a Game_Map that has just loaded its events) unless he is there already or something
    # else now stands where he would.
    def place(map)
      return unless map.map_id == MAP && map.events && on?
      events = map.events.values
      return if events.any? { |e| e.instance_variable_get(:@event).name == NAME }
      return if events.any? { |e| e.x == X && e.y == Y }
      id = (map.events.keys.max || 0) + 1
      map.events[id] = Game_Event.new(MAP, event(id), map)
    end

    def event(id)
      event = RPG::Event.new(X, Y)
      event.id = id
      event.name = NAME
      page = event.pages[0]
      page.graphic.character_name = SPRITE
      page.graphic.direction = FACING
      page.trigger = 0   # the action button
      page.list = [RPG::EventCommand.new(355, 0, [TALK]), RPG::EventCommand.new(0, 0, [])]
      event
    end

    # Whether the Breeder is among the player's own Pokémon in this battle and nothing else of theirs can fight,
    # counted the way the battle counts (so another mod's block, such as the draft connector's, counts too).
    def nobody_left?(battle, party)
      own = party.compact.select { |p| $Trainer.party.any? { |q| q.equal?(p) } }
      any?(own) && battle.pbPokemonCount(own) == 0
    end
  end
end

RebornSettings.add(:breeder, "The Breeder", "The Grand Hall's old man who trades a perfect Ditto for an Egg.")

RebornHook.around('Game_Map', :setup, :breeder) do |game, *args|
  result = game.call(*args)
  Breeder.place(self)
  result
end

# A battle where only the Breeder could fight is lost before it starts.
RebornHook.around('PokeBattle_Battle', :pbStartBattle, :breeder) do |game, *args|
  if Breeder.nobody_left?(self, @party1)
    breeder = $Trainer.party.find { |p| Breeder.breeder?(p) }
    Kernel.pbMessage(_INTL("{1} won't battle, and none of your other Pokémon can fight!", breeder.name))
    next @decision = 2   # a loss: the caller blacks the player out unless the battle can be lost
  end
  game.call(*args)
end

# How many in a party can fight, which "all fainted" asks: the Breeder can't. Asked every turn, so a party without
# it goes straight to the game's own count.
RebornHook.around('PokeBattle_Battle', :pbPokemonCount, :breeder) do |game, party|
  next game.call(party) unless Breeder.any?(party)
  game.call(party.reject { |p| Breeder.breeder?(p) })
end

# Who to send out first, which doesn't ask pbCanSwitchLax?.
RebornHook.around('PokeBattle_Battle', :pbFindNextUnfainted, :breeder) do |game, party, start, finish = -1|
  i = game.call(party, start, finish)
  i = game.call(party, i + 1, finish) while i >= 0 && Breeder.breeder?(party[i])
  i
end

# Every switch-in the player can pick or the game forces asks this.
RebornHook.around('PokeBattle_Battle', :pbCanSwitchLax?, :breeder) do |game, index, to, show|
  pokemon = to >= 0 ? pbParty(index)[to] : nil
  if Breeder.breeder?(pokemon)
    pbDisplayPaused(_INTL("{1} won't battle!", pokemon.name)) if show
    next false
  end
  game.call(index, to, show)
end

# Online battles: refused before anything is sent while the Breeder is in the party.
%i[battlechallenge battlehost randbat].each do |name|
  RebornHook.around('Connect', name, :breeder) do |game, *args|
    breeder = $Trainer.party.find { |p| Breeder.breeder?(p) }
    next game.call(*args) unless breeder
    Kernel.pbMessage(_INTL("{1} won't battle. Leave it in the PC to battle online.", breeder.name))
    tradeorbattle
  end
end
