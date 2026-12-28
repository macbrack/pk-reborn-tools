# The Guide's arrow: the shortest walk to what the Guide lists, on small made-up maps built the way the game's map
# files are, with the player's switches, badges and moves as they are in the game.
require_relative 'support/game'

# Stand-ins for RPG Maker XP's map data and the game's classes the search reads.
module RPG
  Condition = Struct.new(:switch1_valid, :switch1_id, :switch2_valid, :switch2_id, :variable_valid, :variable_id,
                         :variable_value, :self_switch_valid, :self_switch_ch)
  Graphic = Struct.new(:character_name, :tile_id)
  Page = Struct.new(:condition, :graphic, :through, :trigger, :list)
  Event = Struct.new(:id, :x, :y, :name, :pages)
  Command = Struct.new(:code, :indent, :parameters)
  MoveRoute = Struct.new(:list)
  MoveCommand = Struct.new(:code, :parameters)
  Map = Struct.new(:width, :height, :data, :tileset_id, :events)
  Tileset = Struct.new(:passages, :priorities, :terrain_tags)
end

class Table
  def initialize(rows) = @rows = rows
  def [](x, y, z) = z.zero? ? @rows[y][x] : 0
end

module PBTerrain
  Ledge = 1
  Waterfall = 8
  WaterfallCrest = 9
  Ice = 12
  DownConveyor = 20
  LeftConveyor = 21
  RightConveyor = 22
  UpConveyor = 23
end

def pbIsPassableWaterTag?(tag) = [5, 6, 7, 9].include?(tag)
def pbCheckMove(move) = $known.include?(move)
HIDDENMOVESCOUNTBADGES = true
BADGEFORCUT = 1
BADGEFORSURF = 2
BADGEFORROCKCLIMB = 3
BADGEFORWATERFALL = 4
BADGEFORROCKSMASH = 1
BADGEFORSTRENGTH = 1
BADGEFORDIVE = 5

class Game_Event
  attr_reader :id, :x, :y, :name, :tile_id, :character_name, :through, :trigger, :list, :event

  def initialize(map_id, rpg)
    @event = rpg
    @id, @x, @y, @name = rpg.id, rpg.x, rpg.y, rpg.name
    index = rpg.pages.rindex do |p|
      c = p.condition
      !(c.switch1_valid && !switchIsOn?(c.switch1_id)) && !(c.variable_valid && variableIsActive?(c.variable_id, c.variable_value)) &&
        !(c.self_switch_valid && $game_self_switches[[map_id, rpg.id, c.self_switch_ch]] != true)
    end
    page = index && rpg.pages[index]
    @tile_id = page ? page.graphic.tile_id : 0
    @character_name = page ? page.graphic.character_name : ""
    @through = page ? page.through : true
    @trigger = page && page.trigger
    @list = page && page.list
  end

  def switchIsOn?(id) = $game_switches[id]
  def variableIsActive?(id, value) = $game_variables[id].to_i < value
end

module MapFactoryHelper
  def self.getMapConnections = $connections
  def self.getMapDims(id) = [$maps[id].width, $maps[id].height]
end

class FakeCache
  def mapinfos = $maps
  def map_load(id) = $maps[id]
  def RXtilesets = [nil, TILESET]
  def RXsystem = nil
end

GameMap = Struct.new(:map_id, :events)
Player = Struct.new(:x, :y) do
  def screen_x = x * 32 + 16
  def screen_y = y * 32 + 32
end
Interpreter = Struct.new(:running) { def running? = running }
GameSystem = Struct.new(:map_interpreter)
TrainerData = Struct.new(:numbadges)
class Bag
  def initialize(items = {}) = @items = Hash.new(0).merge(items)
  def pbQuantity(item) = @items[item]
  def pbHasItem?(item) = @items[item] > 0
  def add(item) = @items[item] += 1
end

# Drawing stand-ins, enough for the overlay to be made and used.
class Viewport
  attr_accessor :z
  def initialize(*) = nil
  def dispose = @disposed = true
end
class Sprite
  attr_accessor :bitmap, :ox, :oy, :x, :y, :angle, :visible
  def initialize(_viewport = nil) = nil
  def dispose = nil
end
class Bitmap
  Size = Struct.new(:width)
  def initialize(*) = nil
  def clear = nil
  def fill_rect(*) = nil
  def text_size(text) = Size.new(text.size * 7)
  def dispose = nil
end
Color = Struct.new(:r, :g, :b, :a)
module Graphics
  def self.width = 512
  def self.height = 384
end
$shown = []
def pbSetSmallFont(_bitmap) = nil
def pbDrawTextPositions(_bitmap, text) = $shown << text[0][0]
class Scene_Map
  def update = nil
  def disposeSpritesets = nil
end

# Tiles by letter: ground, wall, water, ledge (enter it moving down only), counter, ice, conveyor pushing right. Tile
# 0 is the empty tile of the layers above, which RPG Maker gives priority 5 so passage looks through it.
TILES = { '.' => 1, '#' => 2, '~' => 3, 'v' => 4, 'C' => 5, 'i' => 6, '>' => 7 }.freeze
TILESET = RPG::Tileset.new([0, 0, 0x0f, 0x0f, 0x07, 0x8f, 0, 0], [5] + [0] * 7,
                           [0, 0, 0, 7, PBTerrain::Ledge, 0, PBTerrain::Ice, PBTerrain::RightConveyor])

load_core
load_mod('zzzz_guide_arrow')

class GuideArrowTest < Minitest::Test
  def setup
    $maps = {}
    $connections = []
    $known = []
    $cache = FakeCache.new
    $game_switches = Switches.new
    $game_variables = Hash.new(0)
    $game_self_switches = {}
    $Trainer = TrainerData.new(0)
    $PokemonBag = Bag.new
    $game_system = GameSystem.new(Interpreter.new(false))
    $DEBUG = false
    $shown.clear
    GuideArrow.stop
    GuideArrow::Overlay.dispose
  end

  # ---- building maps ----

  def cmd(code, indent, *params) = RPG::Command.new(code, indent, params)

  def page(list, trigger: 0, graphic: "", through: false, self_switch: nil, switch: nil)
    cond = RPG::Condition.new(!switch.nil?, switch, false, 0, false, 0, 0, !self_switch.nil?, self_switch)
    RPG::Page.new(cond, RPG::Graphic.new(graphic, 0), through, trigger, list + [cmd(0, 0)])
  end

  def event(id, x, y, *pages, name: "Event") = RPG::Event.new(id, x, y, name, pages)

  # A ball: picked up once (self switch A), then gone.
  def ball(id, x, y, item = :POTION, name: "Item")
    event(id, x, y,
          page([cmd(111, 0, 12, "Kernel.pbItemBall(:#{item})"), cmd(123, 1, 'A', 0), cmd(412, 0)], graphic: name == "Item" ? "itemball" : ""),
          page([], self_switch: 'A'), name: name)
  end

  def door(id, x, y, to_map, tx, ty) = event(id, x, y, page([cmd(201, 0, 0, to_map, tx, ty, 2, 0)], trigger: 1))

  def npc(id, x, y) = event(id, x, y, page([cmd(101, 0, "Hello!")], graphic: "trainer"))

  def map(id, rows, *events)
    grid = rows.map { |r| r.chars.map { |c| TILES.fetch(c) } }
    $maps[id] = RPG::Map.new(grid[0].size, grid.size, Table.new(grid), 1, events.to_h { |e| [e.id, e] })
  end

  def stand(map_id, x, y)
    $game_map = GameMap.new(map_id, $maps[map_id].events.values.to_h { |e| [e.id, Game_Event.new(map_id, e)] })
    $game_player = Player.new(x, y)
  end

  def find(spots, needle: ":POTION", near: false)
    target = GuideArrow::Target.new("Potion", spots, needle, nil, near)
    start = GuideArrow::Finder.key($game_map.map_id, $game_player.x, $game_player.y)
    GuideArrow::Finder.new(target).search(start, Float::INFINITY)
  end

  def steps(result) = result[3].last

  def frame
    $scene = Scene_Map.new
    $scene.update
  end

  def tiles(result) = result[1].map { |k| [k >> 20, k & 0x3ff, (k >> 10) & 0x3ff] }

  # ---- walking ----

  def test_the_way_goes_round_walls_by_the_fewest_steps
    map(1, ['.....',
            '.###.',
            '.#...',
            '.#.#.',
            '...#.'], ball(1, 2, 3))
    stand(1, 0, 4)
    result = find([[1, 1]])
    assert_equal :route, result[0]
    assert_equal 2, steps(result)   # below the ball, not round the top
    assert_equal [1, 2, 4], tiles(result).last
  end

  def test_people_in_the_way_block_it_and_a_walk_through_one_does_not
    map(1, ['.#.', '...', '.#.'], npc(2, 1, 1), ball(1, 2, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[1, 1]])[0]
    $maps[1].events[2].pages[0].through = true
    stand(1, 0, 0)
    assert_equal :route, find([[1, 1]])[0]
  end

  def test_a_ball_already_picked_up_is_none_left
    map(1, ['...'], ball(1, 2, 0))
    stand(1, 0, 0)
    $game_self_switches[[1, 1, 'A']] = true
    stand(1, 0, 0)
    assert_equal :gone, find([[1, 1]])[0]
  end

  def test_of_several_places_the_nearest_live_one_wins
    map(1, ['.........'], ball(1, 0, 0), ball(2, 8, 0))
    stand(1, 2, 0)
    assert_equal [1, 1, 0], tiles(find([[1, 1], [1, 2]])).last
    $game_self_switches[[1, 1, 'A']] = true
    stand(1, 2, 0)
    assert_equal [1, 7, 0], tiles(find([[1, 1], [1, 2]])).last
  end

  def test_doors_lead_across_maps
    map(1, ['...', '.#.'], door(1, 1, 0, 2, 0, 1))
    map(2, ['...', '...'], ball(1, 2, 0))
    stand(1, 0, 1)
    result = find([[2, 1]])
    assert_equal :route, result[0]
    assert_includes tiles(result), [2, 0, 1]
    assert_equal 4, steps(result)   # two steps to the door, two to the ball
  end

  def test_a_door_locked_by_a_story_switch_opens_with_it
    locked = event(1, 1, 0, page([cmd(111, 0, 0, 5, 0), cmd(201, 1, 0, 2, 0, 0, 2, 0), cmd(412, 0)], trigger: 1))
    map(1, ['...'], locked)
    map(2, ['..'], ball(1, 1, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[2, 1]])[0]
    $game_switches[5] = true
    assert_equal :route, find([[2, 1]])[0]
  end

  def test_a_way_past_a_battle_or_choice_is_never_assumed
    guard = event(1, 1, 0, page([cmd(111, 0, 12, "pbTrainerBattle(:YOUNGSTER,\"Joey\")"),
                                 cmd(201, 1, 0, 2, 0, 0, 2, 0), cmd(412, 0)], trigger: 1))
    map(1, ['...'], guard)
    map(2, ['..'], ball(1, 1, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[2, 1]])[0]
  end

  # An elevator: the panel's message asks for a floor (\ch sets variable 68, then one is added), and the lift's floor
  # tile sends the player by variable 68.
  def test_a_floor_the_player_picks_in_an_elevator_is_a_way_there
    panel = event(2, 0, 0, page([cmd(101, 0, "Which floor?\\ch[68,-1,"), cmd(401, 0, "1F,2F,"), cmd(401, 0, "3F]"),
                                 cmd(111, 0, 1, 68, 0, -1, 5), cmd(122, 1, 68, 68, 1, 0, 1), cmd(412, 0)], graphic: "clerk"))
    lift = event(3, 2, 0, page([cmd(111, 0, 1, 68, 0, 2, 0), cmd(201, 1, 0, 2, 0, 0, 2, 0), cmd(412, 0),
                                cmd(111, 0, 1, 68, 0, 3, 0), cmd(201, 1, 0, 3, 0, 0, 2, 0), cmd(412, 0)], trigger: 1))
    map(1, ['...'], panel, lift)
    map(2, ['..'])
    map(3, ['..'], ball(1, 1, 0))
    stand(1, 1, 0)
    result = find([[3, 1]])
    assert_equal :route, result[0]
    assert_equal 1, steps(result)   # onto the lift, out beside the ball
  end

  def test_each_answer_of_a_choice_is_a_way
    ask = event(1, 1, 0, page([cmd(102, 0, %w[No Yes], 1), cmd(402, 0, 0, "No"), cmd(0, 1), cmd(402, 0, 1, "Yes"),
                               cmd(201, 1, 0, 2, 0, 0, 2, 0), cmd(0, 1), cmd(404, 0)], trigger: 1))
    map(1, ['...'], ask)
    map(2, ['..'], ball(1, 1, 0))
    stand(1, 0, 0)
    assert_equal :route, find([[2, 1]])[0]
  end

  def test_a_variable_the_event_sets_itself_is_read_as_set
    gate = event(1, 1, 0, page([cmd(122, 0, 5, 5, 0, 0, 3), cmd(111, 0, 1, 5, 0, 3, 0), cmd(201, 1, 0, 2, 0, 0, 2, 0),
                                cmd(412, 0)], trigger: 1))
    map(1, ['...'], gate)
    map(2, ['..'], ball(1, 1, 0))
    stand(1, 0, 0)
    assert_equal :route, find([[2, 1]])[0]
    gate.pages[0].list[0] = cmd(122, 0, 5, 5, 4, 0, 0)   # divided by nothing: unknown, so never assumed
    stand(1, 0, 0)
    assert_equal :none, find([[2, 1]])[0]
    gate.pages[0].list[0] = cmd(122, 0, 5, 5, 0, 2, 0, 9)   # a random number: unknown too
    stand(1, 0, 0)
    assert_equal :none, find([[2, 1]])[0]
  end

  # A scene it can't follow closes its tile on the way, but not when the scene is where it leads: getting there is the
  # point (Azurine Island: Aster and Eclipse's ambush, a touch tile in the middle of the island).
  def test_a_scene_it_cant_follow_can_still_be_the_goal
    scene = ->(id, x) { event(id, x, 1, page([cmd(111, 0, 12, "pbTrainerBattle(:ASTER)"), cmd(412, 0)], trigger: 1)) }
    map(1, ['#.###', '.....', '#.###'], scene.call(1, 2), ball(2, 4, 1))
    stand(1, 0, 1)
    assert_equal 2, steps(find([[1, 1]], needle: nil))
    assert_equal :none, find([[1, 2]])[0]   # past it, the scene still bars the way
  end

  # A scene that moves the player on (a transfer, a cutscene walk) still counts as reached once its tile is (Lapis Gym,
  # Calcenon Checkpoint).
  def test_a_scene_that_moves_the_player_on_is_still_the_goal
    scene = event(1, 2, 0, page([cmd(201, 0, 0, 2, 0, 0, 2, 0)], trigger: 1))
    map(1, ['...'], scene)
    map(2, ['.'])
    stand(1, 0, 0)
    assert_equal 2, steps(find([[1, 1]], needle: nil))
  end

  # A guard on the way that turns the player back unless a condition it can't read holds: never walked through.
  def test_a_tile_that_may_turn_the_player_back_is_closed
    back = RPG::MoveRoute.new([RPG::MoveCommand.new(13, [])])
    guard = event(2, 1, 0, page([cmd(111, 0, 12, "$game_variables[50] >= 3"), cmd(411, 0), cmd(101, 1, "Not yet."),
                                 cmd(209, 1, -1, back), cmd(412, 0)], trigger: 1))
    map(1, ['...'], guard, ball(1, 2, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[1, 1]])[0]
  end

  def test_map_edges_lead_into_the_connected_map
    map(1, ['...'])
    map(3, ['...'], ball(1, 2, 0))
    $connections = [[1, 3, 0, 3, 0, 0]]   # map 1's x 3 meets map 3's x 0
    stand(1, 0, 0)
    result = find([[3, 1]])
    assert_equal :route, result[0]
    assert_equal 4, steps(result)
  end

  def test_ledges_are_jumped_down_and_never_climbed
    map(1, ['.', 'v', '.', '.'], ball(1, 0, 3))
    stand(1, 0, 0)
    assert_equal 2, steps(find([[1, 1]]))   # one step, then a jump of two
    map(1, ['.', 'v', '.', '.'], ball(1, 0, 0))
    stand(1, 0, 3)
    assert_equal :none, find([[1, 1]])[0]
  end

  def test_ice_slides_to_the_end
    map(1, ['.iii.', '#####', '.....'], ball(1, 4, 2))
    $maps[1].data.instance_variable_get(:@rows)[1][4] = TILES['.']
    stand(1, 0, 0)
    result = find([[1, 1]])
    assert_equal :route, result[0]
    refute_includes tiles(result), [1, 2, 0]   # slid past the middle of the ice without stopping
  end

  def test_items_on_a_counter_are_reached_across_it
    map(1, ['...', 'CCC', '...'], npc(1, 1, 0))
    stand(1, 1, 2)
    result = find([[1, 1]], needle: nil)
    assert_equal :route, result[0]
    assert_equal [1, 1, 2], tiles(result).last
  end

  # A needle can name a variable a page changes (Control Variables), so a giver that has handed its gift over (the
  # Department Store stickers' tally) is skipped for the next one.
  def test_a_variable_needle_skips_a_giver_that_has_given
    giver = ->(id, x) { event(id, x, 0, page([cmd(122, 0, 175, 175, 1, 0, 1)], graphic: "trainer"), page([], graphic: "trainer", switch: id)) }
    map(1, ['.........', '.........'], giver.call(1, 2), giver.call(2, 8))
    stand(1, 0, 0)
    assert_equal 1, steps(find([[1, 1], [1, 2]], needle: "$game_variables[175]"))
    $game_switches[1] = true   # the near one has given its sticker
    assert_equal 9, steps(find([[1, 1], [1, 2]], needle: "$game_variables[175]"))   # around the near one, which still stands there
    $game_switches[2] = true
    assert_equal :gone, find([[1, 1], [1, 2]], needle: "$game_variables[175]")[0]
  end

  # A gift handed over once inside "switch X is off", which then turns X on, on a page that stays (Spinel Town's
  # Chansey sticker), or inside the event's own self switch (the Department Store elevator): used up once given.
  def test_a_gift_given_once_in_a_branch_on_a_page_that_stays_is_used_up
    once = lambda do |id, x, branch, mark|
      event(id, x, 0, page([cmd(111, 0, *branch), cmd(122, 1, 175, 175, 1, 0, 1), mark, cmd(0, 1), cmd(412, 0),
                            cmd(101, 0, "Hello again.")], graphic: "trainer"))
    end
    map(1, ['.........', '.........'], once.call(1, 2, [0, 92, 1], cmd(121, 1, 92, 92, 0)),
        once.call(2, 8, [2, 'A', 1], cmd(123, 1, 'A', 0)))
    stand(1, 0, 0)
    spots = [[1, 1], [1, 2]]
    assert_equal 1, steps(find(spots, needle: "$game_variables[175]"))
    $game_switches[92] = true   # the near one has given
    assert_equal 9, steps(find(spots, needle: "$game_variables[175]"))
    $game_self_switches[[1, 2, 'A']] = true
    assert_equal :gone, find(spots, needle: "$game_variables[175]")[0]
  end

  # Any other branch never hides a gift: what it tests may change before it's reached (a choice, a Pokémon picked, a
  # battle won) or wants something the player can still get (Blast Powder for a rock mined once).
  def test_other_branches_never_hide_a_gift
    mint = [cmd(101, 0, "Your favourite Nature? \\ch[62,-1,Hardy ,Adamant ]"), cmd(111, 0, 1, 62, 0, 1, 0),
            cmd(111, 1, 12, "Kernel.pbReceiveItem(:ADAMANTMINT)"), cmd(412, 1), cmd(123, 1, 'A', 0), cmd(412, 0)]
    trade = [cmd(355, 0, "pbChoosePokemon(1,2)"), cmd(111, 0, 1, 1, 0, -1, 0), cmd(101, 1, "Oh well"), cmd(411, 0),
             cmd(355, 1, "pbStartTrade($game_variables[1],:MUNNA,'a','b')"), cmd(412, 0)]
    battle = [cmd(111, 0, 1, 117, 0, 1, 0), cmd(123, 1, 'A', 0), cmd(412, 0),
              cmd(111, 0, 2, 'A', 0), cmd(122, 1, 586, 586, 1, 0, 1), cmd(412, 0)]
    rock = [cmd(111, 0, 12, "$PokemonBag.pbQuantity(:BLASTPOWDER)>0"), cmd(355, 1, "pbMiningGame"), cmd(123, 1, 'B', 0),
            cmd(412, 0)]
    [[mint, ":ADAMANTMINT"], [trade, "pbStartTrade"], [battle, "$game_variables[586]"], [rock, "pbMiningGame"]].each do |list, needle|
      map(1, ['.....'], event(1, 4, 0, page(list, graphic: "trainer"), page([], self_switch: 'B')))
      stand(1, 0, 0)
      $game_variables[62] = -1
      $game_variables[1] = -1
      assert_equal 3, steps(find([[1, 1]], needle: needle)), needle
    end
  end

  # ---- field moves ----

  def test_water_needs_surf_its_badge_and_a_pokemon_that_knows_it
    map(1, ['.~~.'], ball(1, 3, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[1, 1]])[0]
    $known << :SURF
    assert_equal :none, find([[1, 1]])[0]   # still no badge
    $Trainer.numbadges = 2
    assert_equal :route, find([[1, 1]])[0]
    $game_switches[:Cant_Surf] = true
    assert_equal :none, find([[1, 1]])[0]
  end

  def test_the_golden_tool_and_its_hm_also_surf
    map(1, ['.~~.'], ball(1, 3, 0))
    stand(1, 0, 0)
    $Trainer.numbadges = 2
    $PokemonBag = Bag.new(GOLDENSURFBOARD: 1, HM03: 1)
    assert_equal :route, find([[1, 1]])[0]
  end

  def test_rock_climb_carries_the_player_up_the_rock
    route = RPG::MoveRoute.new([RPG::MoveCommand.new(4, []), RPG::MoveCommand.new(4, []), RPG::MoveCommand.new(0, [])])
    climb = event(2, 1, 1, page([cmd(111, 0, 12, "Kernel.pbRockClimb"), cmd(209, 1, -1, route), cmd(412, 0)]),
                  name: "RockClimb")
    rows = ['...', '###', '...']
    map(1, rows, climb, ball(1, 0, 0))
    stand(1, 1, 2)
    assert_equal :none, find([[1, 1]])[0]
    $known << :ROCKCLIMB
    $Trainer.numbadges = 3
    map(1, rows, climb, ball(1, 0, 0))
    result = find([[1, 1]])
    assert_equal :route, result[0]
    assert_equal 3, steps(result)   # the climb (1 + two tiles) ends beside the ball
  end

  def test_cut_clears_a_tree
    tree = event(2, 1, 0, page([cmd(111, 0, 12, "Kernel.pbCut"), cmd(355, 1, "pbEraseThisEvent"), cmd(412, 0)],
                               graphic: "tree"), name: "Tree")
    map(1, ['...'], tree, ball(1, 2, 0))
    stand(1, 0, 0)
    assert_equal :none, find([[1, 1]])[0]
    $known << :CUT
    $Trainer.numbadges = 1
    assert_equal :route, find([[1, 1]])[0]
  end

  def test_debug_mode_lets_any_field_move_by_as_the_game_does
    map(1, ['.~~.'], ball(1, 3, 0))
    stand(1, 0, 0)
    $Trainer.numbadges = 2
    $DEBUG = true
    assert_equal :route, find([[1, 1]])[0]
  end

  # ---- searched-for targets ----

  def test_a_hidden_item_leads_to_its_area_not_its_tile
    rows = ['.' * 30]
    map(1, rows, ball(1, 29, 0, name: "HiddenItem"))
    stand(1, 0, 0)
    result = find([[1, 1]])
    assert_equal :route, result[0]
    assert result[4]
    assert_equal 19, steps(result)   # ten tiles short of it
  end

  def test_near_leads_to_the_area_of_any_target
    map(1, ['.' * 30], ball(1, 29, 0))
    stand(1, 0, 0)
    assert_equal 19, steps(find([[1, 1]], near: true))
    assert_equal 19, steps(find([[1, 1, true]]))   # one spot marked to search for, as a quest's invisible giver
  end

  # ---- in game ----

  def test_the_arrow_points_along_the_path_and_counts_down
    map(1, ['.....', '.....', '.....'], ball(1, 4, 2))
    stand(1, 0, 0)
    GuideArrow.start("Potion", [[1, 1]], needle: ":POTION", item: :POTION)
    frame until GuideArrow.state != :finding
    assert_equal :route, GuideArrow.state
    assert_equal "Potion: 5 steps", $shown.last
    assert_includes [0, 315, 270], GuideArrow.arrow_angle
    $game_player.x = 1
    frame
    assert_equal "Potion: 4 steps", $shown.last
  end

  def test_getting_the_item_ends_it
    map(1, ['...'], ball(1, 2, 0))
    stand(1, 0, 0)
    GuideArrow.start("Potion", [[1, 1]], needle: ":POTION", item: :POTION)
    frame
    $PokemonBag.add(:POTION)
    frame
    assert_equal "Potion: got it!", $shown.last
    GuideArrow::GOT_FRAMES.times { frame }
    refute GuideArrow.active?
  end

  # A quest step ends the arrow once an event has moved the story on; until then it stays.
  def test_a_done_check_ends_it_after_an_event
    map(1, ['...'], ball(1, 2, 0))
    stand(1, 0, 0)
    moved = false
    GuideArrow.start("Talk to Julia.", [[1, 1]], near: true, done: -> { moved })
    frame
    $game_system.map_interpreter.running = true
    frame
    $game_system.map_interpreter.running = false
    frame
    assert GuideArrow.active?
    refute_equal "Talk to Julia.: done!", $shown.last
    $game_system.map_interpreter.running = true
    frame
    moved = true
    $game_system.map_interpreter.running = false
    frame
    assert_equal "Talk to Julia.: done!", $shown.last
    GuideArrow::GOT_FRAMES.times { frame }
    refute GuideArrow.active?
  end

  # A target the player can't reach yet leads to what unlocks it, says so, and turns back to the target once it
  # opens; with nothing to unlock it, it says there's no way.
  def test_a_locked_target_leads_to_what_unlocks_it
    locked = event(1, 1, 0, page([cmd(111, 0, 0, 5, 0), cmd(201, 1, 0, 2, 0, 0, 2, 0), cmd(412, 0)], trigger: 1))
    map(1, ['....'], locked, ball(2, 3, 0))
    map(2, ['..'], ball(1, 1, 0))
    stand(1, 0, 0)
    GuideArrow.start("6F", [[2, 1]], instead: -> { { name: "Stickers", spots: [[1, 2]], needle: nil } })
    frame until GuideArrow.state != :finding && !GuideArrow.instance_variable_get(:@fiber)
    assert_equal "6F: quest locked, 2 steps to Stickers", $shown.last
    $game_player.x = 2
    frame
    assert_equal "6F: quest locked, Stickers is here", $shown.last
    $game_player.x = 0
    $game_switches[5] = true
    GuideArrow.replan
    frame while GuideArrow.instance_variable_get(:@fiber)
    assert_nil GuideArrow.locked
    assert_match(/\A6F: \d+ steps\z/, $shown.last)
    $game_switches[5] = false
    GuideArrow.start("6F", [[2, 1]], instead: -> { { name: "Stickers", spots: [[3, 1]], needle: nil } })
    frame while GuideArrow.instance_variable_get(:@fiber)
    assert_equal "6F: quest locked, no way to Stickers right now", $shown.last
    GuideArrow.start("6F", [[2, 1]], instead: -> { nil })
    frame while GuideArrow.instance_variable_get(:@fiber)
    assert_equal "6F: no way there right now", $shown.last
  end

  def test_another_save_stops_it
    map(1, ['...'], ball(1, 2, 0))
    stand(1, 0, 0)
    GuideArrow.start("Potion", [[1, 1]], needle: ":POTION")
    $Trainer = TrainerData.new(0)
    frame
    refute GuideArrow.active?
  end

  def test_leaving_the_path_plans_again
    map(1, ['.....', '.....', '.....'], ball(1, 4, 0))
    stand(1, 0, 0)
    GuideArrow.start("Potion", [[1, 1]], needle: ":POTION")
    frame
    assert_equal "Potion: 3 steps", $shown.last
    $game_player.y = 2   # off the path
    frame
    frame
    assert_equal "Potion: 5 steps", $shown.last
  end

  def test_an_event_finishing_plans_again
    locked = event(2, 2, 0, page([cmd(101, 0, "Locked")], graphic: "trainer"), page([], graphic: "trainer", through: true, switch: 7))
    map(1, ['.....', '####.'], locked, ball(1, 4, 1))
    stand(1, 0, 0)
    GuideArrow.start("Potion", [[1, 1]], needle: ":POTION")
    frame
    assert_equal :none, GuideArrow.state
    $game_system.map_interpreter.running = true
    frame
    $game_switches[7] = true
    stand(1, 0, 0)
    $game_system.map_interpreter.running = false
    frame
    assert_equal :route, GuideArrow.state
  end

  def test_a_long_search_runs_a_little_each_frame
    map(1, Array.new(200) { '.' * 200 }, ball(1, 199, 199))
    stand(1, 0, 0)
    target = GuideArrow::Target.new("Potion", [[1, 1]], ":POTION", nil, false)
    finder = GuideArrow::Finder.new(target)
    fiber = Fiber.new { |deadline| finder.search(GuideArrow::Finder.key(1, 0, 0), deadline) }
    frames = 1
    frames += 1 while (result = fiber.resume(0)).nil?   # a deadline already past: one slice a frame
    assert_operator frames, :>, 10
    assert_equal 397, result[3].last
  end

  def test_a_target_on_many_maps_makes_them_a_few_a_frame
    (1..6).each { |id| map(id, ['...'], ball(1, 2, 0)) }
    stand(1, 0, 0)
    target = GuideArrow::Target.new("Potion", (2..6).map { |id| [id, 1] }, ":POTION", nil, false)
    finder = GuideArrow::Finder.new(target)
    fiber = Fiber.new { |deadline| finder.search(GuideArrow::Finder.key(1, 0, 0), deadline) }
    frames = 1
    frames += 1 while (result = fiber.resume(0)).nil?
    assert_operator frames, :>=, 5   # one map made a frame when time is up
    assert_equal :none, result[0]
  end

  def test_reloading_the_scripts_neither_stacks_nor_loops
    calls = 0
    GuideArrow.singleton_class.alias_method(:real_update, :update)
    GuideArrow.define_singleton_method(:update) { calls += 1 }
    3.times do
      load_core
      load_mod('zzzz_guide_arrow')
      GuideArrow.define_singleton_method(:update) { calls += 1 }
    end
    frame
    assert_equal 1, calls
  ensure
    GuideArrow.singleton_class.alias_method(:update, :real_update)
  end
end
