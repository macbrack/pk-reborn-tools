require_relative 'support/game'

# Stand-ins for the parts of the game The Breeder uses, modelled on Reborn 19.5 + AllGen 0.9.9: RGSS's RPG::Event (built
# the way Scripts/DependentEvents.rb builds one), Scripts/Game_Map.rb and Game_Event.rb, AllGen's patch/Mods/Pokemon.rb,
# the battle methods of AllGen's patch/Mods/Battle.rb (trimmed to what matters here), Scripts/Party.rb's
# pbChooseAblePokemon and Scripts/Online/Connect&Register&Login&New.rb.
module RPG
  class EventCommand
    attr_accessor :code, :indent, :parameters
    def initialize(code = 0, indent = 0, parameters = []); @code = code; @indent = indent; @parameters = parameters; end
  end
  class Event
    class Page
      Graphic = Struct.new(:character_name, :direction)
      attr_accessor :graphic, :trigger, :list
      def initialize; @graphic = Graphic.new('', 2); @trigger = 0; @list = [EventCommand.new]; end
    end
    attr_accessor :id, :name, :x, :y, :pages
    def initialize(x, y); @x = x; @y = y; @id = 0; @name = ''; @pages = [Page.new]; end
  end
end

class Game_Event
  attr_reader :x, :y, :map_id
  def initialize(map_id, event, map = nil); @map_id = map_id; @event = event; @x = event.x; @y = event.y; end
  def event; @event; end
end

class Game_Map
  attr_reader :map_id, :events
  attr_accessor :layout   # { id => [name, x, y] }: what the map file holds
  def setup(map_id, from_load = false)
    @map_id = map_id
    @events = {}
    (layout || {}).each do |id, (name, x, y)|
      e = RPG::Event.new(x, y); e.id = id; e.name = name
      @events[id] = Game_Event.new(map_id, e, self)
    end
    :set_up
  end
end

class PokeBattle_Pokemon
  attr_accessor :species, :level, :iv, :name, :hp, :totalhp, :egg, :stats_for, :first_moves
  def initialize(species, level, player = nil, with_moves = true, form = 0)
    @species = species; @level = level; @iv = [0] * 6; @hp = 1; @totalhp = 1; @name = species.to_s.capitalize
  end
  def makeShiny; @shinyflag = true; end
  def isShiny?; @shinyflag == true; end
  def calcStats; @stats_for = @iv.dup; @totalhp = 100 + @iv[0]; end
  def heal; @hp = @totalhp; end
  def isEgg?; egg == true; end
  def pbRecordFirstMoves; @first_moves = true; end
end

def mon(name, hp: 10, egg: false)
  p = PokeBattle_Pokemon.new(name.upcase.to_sym, 50)
  p.name = name; p.hp = hp; p.egg = egg
  p
end

class Dex
  attr_reader :dexList, :forms
  def initialize; @dexList = Hash.new { |h, k| h[k] = {} }; @forms = []; end
  def setFormSeen(p); @forms << p.species; end
end
FakeTrainer = Struct.new(:name, :party, :pokedex)

$said = []
$egg_pick = -1
$able = nil
module Kernel
  def self.pbMessage(m, *); $said << m; 0; end
end
def pbFadeOutIn(z); yield; end
class PokemonScreen_Scene; end
class PokemonScreen
  def initialize(scene, party); @party = party; end
  def pbChooseAblePokemon(able, allow_ineligible = false, give_away = true)
    $able = @party.map { |p| able.call(p) }
    $egg_pick
  end
end

class PokeBattle_Battle
  attr_accessor :party1, :decision, :started
  attr_reader :shown
  def initialize(party1); @party1 = party1; @shown = []; @decision = 0; end
  def pbParty(index); @party1; end
  def pbDisplayPaused(m); @shown << m; end

  def pbStartBattle(canlose = false); @started = canlose; :fought; end

  def pbPokemonCount(party)
    party.count { |i| i && i.hp > 0 && !i.isEgg? }
  end

  def pbFindNextUnfainted(party, start, finish = -1)
    finish = party.length if finish < 0
    (start...finish).each { |i| return i if party[i] && party[i].hp > 0 && !party[i].isEgg? }
    -1
  end

  def pbCanSwitchLax?(idxPokemon, pkmnidxTo, showMessages)
    return true if pkmnidxTo < 0
    pkmn = pbParty(idxPokemon)[pkmnidxTo]
    return false if pkmn.nil?
    if pkmn.isEgg?
      pbDisplayPaused("An Egg can't battle!") if showMessages
      return false
    end
    pkmn.hp > 0
  end
end

class Connect
  attr_reader :log
  def initialize; @log = []; end
  def battlechallenge; @log << :challenge; end
  def battlehost; @log << :host; end
  def randbat; @log << :random; end
  def tradeorbattle; @log << :menu; end
end

load_core
MOD = File.join(ROOT, 'patch/Mods/zzzz_breeder.rb')
load MOD

class BreederTest < Minitest::Test
  def setup
    $said.clear
    $egg_pick = -1
    $able = nil
    $game_switches = Switches.new
    @pal = mon('Pal')
    @egg = mon('Egg', egg: true)
    $Trainer = FakeTrainer.new('Ash', [@pal, @egg], Dex.new)
  end

  def breeder
    Breeder.ditto
  end

  # ---- the Ditto ----

  def test_the_ditto_is_a_shiny_level_100_ditto_with_every_iv_at_31
    d = breeder
    assert_equal :DITTO, d.species
    assert_equal 100, d.level
    assert_equal [31] * 6, d.iv
    assert d.isShiny?
    assert_equal 'The Breeder', d.name
    assert_equal [31] * 6, d.stats_for, 'stats are worked out from the new IVs'
    assert_equal d.totalhp, d.hp
    assert Breeder.breeder?(d)
  end

  def test_other_pokemon_are_not_the_breeder
    refute Breeder.breeder?(mon('Ditto'))
    refute Breeder.breeder?(nil)
  end

  # The mark is on the Pokémon, so it survives a save (Marshal) and a new nickname.
  def test_the_mark_survives_a_save_and_a_nickname
    d = breeder
    d.name = 'Bob'
    assert Breeder.breeder?(Marshal.load(Marshal.dump(d)))
  end

  # ---- the trade ----

  def test_he_takes_the_egg_the_player_picks_and_puts_the_ditto_in_its_place
    $egg_pick = 1
    Breeder.talk
    assert_equal [false, true], $able, 'only Eggs can be picked'
    assert_same @pal, $Trainer.party[0]
    assert Breeder.breeder?($Trainer.party[1])
    assert_equal 2, $Trainer.party.length
    assert_includes $said, 'You handed over the Egg.'
    assert_includes $said, "Ash received The Breeder!\\se[itemlevel]\1"
    dex = $Trainer.pokedex
    assert_equal({ seen?: true, owned?: true }, dex.dexList[:DITTO])
    assert_equal [:DITTO], dex.forms
    assert $Trainer.party[1].first_moves
  end

  def test_he_trades_again_for_every_egg
    $Trainer.party << mon('Egg2', egg: true)
    $egg_pick = 1
    Breeder.talk
    $egg_pick = 2
    Breeder.talk
    assert_equal 2, $Trainer.party.count { |p| Breeder.breeder?(p) }
    refute_same $Trainer.party[1], $Trainer.party[2], 'each trade gives a new Ditto'
  end

  def test_cancelling_the_pick_changes_nothing
    $egg_pick = -1
    Breeder.talk
    assert_equal [@pal, @egg], $Trainer.party
    assert_equal 'Come back any time.', $said.last
  end

  def test_without_an_egg_he_only_talks
    $Trainer.party = [@pal]
    Breeder.talk
    assert_nil $able, 'no party screen'
    assert_equal 'Come back when you have an Egg with you.', $said.last
  end

  def test_one_species_challenges_get_no_ditto
    %i[Just_Budew Just_Vulpix].each do |switch|
      $game_switches = Switches.new
      $game_switches[switch] = true
      $egg_pick = 1
      Breeder.talk
      assert_nil $able
      assert_same @egg, $Trainer.party[1]
    end
  end

  # ---- the man on the map ----

  def grand_hall(layout = { 1 => ['right pokéballs', 7, 20], 66 => ['EV066', 2, 22] })
    map = Game_Map.new
    map.layout = layout
    map
  end

  def test_he_stands_in_the_grand_hall
    map = grand_hall
    assert_equal :set_up, map.setup(38)
    man = map.events[67]
    assert_equal [3, 23], [man.x, man.y]
    event = man.event
    assert_equal 'The Breeder', event.name
    assert_equal 67, event.id
    page = event.pages[0]
    assert_equal ['trchar037', 6], [page.graphic.character_name, page.graphic.direction]
    assert_equal 0, page.trigger
    assert_equal [[355, ['Breeder.talk if defined?(Breeder)']], [0, []]], page.list.map { |c| [c.code, c.parameters] }
  end

  # What his event runs is safe in a save that outlives the mod: with no Breeder it does nothing.
  def test_his_script_does_nothing_without_the_mod
    script = grand_hall.tap { |m| m.setup(38) }.events[67].event.pages[0].list[0].parameters[0]
    kept = Object.send(:remove_const, :Breeder)
    assert_nil eval(script)
  ensure
    Object.const_set(:Breeder, kept) if kept
  end

  def test_he_is_nowhere_else
    map = grand_hall
    map.setup(39)
    assert_equal [1, 66], map.events.keys
  end

  def test_setting_up_again_never_adds_him_twice
    map = grand_hall
    map.setup(38)
    Breeder.place(map)
    assert_equal 1, map.events.values.count { |e| e.event.name == 'The Breeder' }
  end

  # A map update that puts something in his corner: he stays away rather than stand on it.
  def test_he_never_stands_on_another_event
    map = grand_hall({ 5 => ['New thing', 3, 23] })
    map.setup(38)
    assert_equal [5], map.events.keys
  end

  # ---- battles ----

  def test_a_battle_never_sends_him_out_first
    b = breeder
    battle = PokeBattle_Battle.new([b, @egg, @pal])
    assert_equal 2, battle.pbFindNextUnfainted(battle.party1, 0)
    assert_equal(-1, PokeBattle_Battle.new([b, @egg]).pbFindNextUnfainted([b, @egg], 0))
  end

  def test_he_does_not_count_as_able_to_fight
    b = breeder
    battle = PokeBattle_Battle.new([b, @pal])
    assert_equal 1, battle.pbPokemonCount(battle.party1)
    @pal.hp = 0
    assert_equal 0, battle.pbPokemonCount(battle.party1), 'the battle is lost once the rest have fainted'
  end

  def test_no_switch_can_bring_him_in
    b = breeder
    battle = PokeBattle_Battle.new([@pal, b])
    refute battle.pbCanSwitchLax?(0, 1, true)
    assert_equal ["The Breeder won't battle!"], battle.shown
    refute battle.pbCanSwitchLax?(0, 1, false)
    assert_equal 1, battle.shown.length, 'quiet when the game asks quietly (Roar, the AI)'
  end

  def test_other_switches_are_the_games_own
    battle = PokeBattle_Battle.new([@pal, @egg, mon('Two')])
    assert battle.pbCanSwitchLax?(0, 2, true)
    refute battle.pbCanSwitchLax?(0, 1, true)
    assert_equal ["An Egg can't battle!"], battle.shown
    assert battle.pbCanSwitchLax?(0, -1, true)
  end

  def test_a_battle_with_someone_else_able_goes_ahead
    $Trainer.party = [breeder, @pal]
    battle = PokeBattle_Battle.new($Trainer.party)
    assert_equal :fought, battle.pbStartBattle(true)
    assert_equal true, battle.started
  end

  def test_a_battle_where_only_he_could_fight_is_lost_at_once
    $Trainer.party = [breeder, @egg, mon('Down', hp: 0)]
    battle = PokeBattle_Battle.new($Trainer.party)
    assert_equal 2, battle.pbStartBattle
    assert_equal 2, battle.decision
    assert_nil battle.started
    assert_equal ["The Breeder won't battle, and none of your other Pokémon can fight!"], $said
  end

  # A partner's Pokémon share the battle's party but aren't the player's: they can't stand in for the player's own.
  def test_a_partners_pokemon_dont_count_for_the_player
    $Trainer.party = [breeder]
    battle = PokeBattle_Battle.new($Trainer.party + [mon('Partner')])
    assert_equal 2, battle.pbStartBattle
  end

  def test_a_party_that_was_already_down_is_left_to_the_game
    $Trainer.party = [mon('Down', hp: 0)]
    battle = PokeBattle_Battle.new($Trainer.party)
    assert_equal :fought, battle.pbStartBattle
  end

  # The draft connector loads after this file and wraps the same methods by alias, blocking undrafted Pokémon for
  # the battle (patch/Mods/zzzz_draft_connector.rb, games/reborn/battle.rb). Its block and this one add up.
  def test_the_draft_connectors_block_counts_too
    eval(<<~'CONNECTOR', TOPLEVEL_BINDING)
      class PokeBattle_Battle
        alias_method :draft_pbPokemonCount, :pbPokemonCount
        def pbPokemonCount(party); draft_pbPokemonCount(party.reject { |p| p && p.instance_variable_get(:@draft_blocked) }); end
        alias_method :draft_pbStartBattle, :pbStartBattle
        def pbStartBattle(canlose = false); draft_pbStartBattle(canlose); end
      end
    CONNECTOR
    undrafted = mon('Undrafted')
    undrafted.instance_variable_set(:@draft_blocked, true)
    $Trainer.party = [breeder, undrafted]
    battle = PokeBattle_Battle.new($Trainer.party)
    assert_equal 0, battle.pbPokemonCount(battle.party1)
    assert_equal 2, battle.pbStartBattle
  ensure
    eval(<<~'UNDO', TOPLEVEL_BINDING)
      class PokeBattle_Battle
        alias_method :pbPokemonCount, :draft_pbPokemonCount
        alias_method :pbStartBattle, :draft_pbStartBattle
      end
    UNDO
  end

  # ---- online ----

  def test_online_battles_wait_until_he_is_out_of_the_party
    $Trainer.party = [@pal, breeder]
    c = Connect.new
    c.battlechallenge
    c.battlehost
    c.randbat
    assert_equal %i[menu menu menu], c.log, 'back to the online menu, nothing sent'
    assert_equal ["The Breeder won't battle. Leave it in the PC to battle online."] * 3, $said
  end

  def test_online_battles_without_him_are_the_games_own
    c = Connect.new
    c.battlechallenge
    c.battlehost
    c.randbat
    assert_equal %i[challenge host random], c.log
  end

  # ---- F12 ----

  def test_loading_again_neither_stacks_nor_loops
    load MOD
    load MOD
    $Trainer.party = [breeder, @pal]
    battle = PokeBattle_Battle.new($Trainer.party)
    assert_equal 1, battle.pbPokemonCount(battle.party1)
    refute battle.pbCanSwitchLax?(0, 0, true)
    assert_equal 1, battle.shown.length
    map = grand_hall
    map.setup(38)
    assert_equal 1, map.events.values.count { |e| e.event.name == 'The Breeder' }
  end

  def test_turned_off_in_the_settings_he_is_gone_but_his_ditto_still_wont_battle
    with_setting(:breeder, false) do
      map = grand_hall
      map.setup(38)
      assert_equal [1, 66], map.events.keys
      $said.clear
      Breeder.talk
      assert_empty $said, 'a man left on the map from a save says nothing'
      battle = PokeBattle_Battle.new([@pal, breeder])
      refute battle.pbCanSwitchLax?(0, 1, false)
    end
  end
end
