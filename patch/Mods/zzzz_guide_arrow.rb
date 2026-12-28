# Guide arrow: the registered-item button on an item, TM, tutor, trade or shop in the Guide puts an arrow beside the
# player that points along the shortest walk to the nearest place that still has it, across maps, and a line at the top of the
# screen naming it with the steps left. Walking is in four directions, so the arrow (eight ways) points at where the
# path is a few steps ahead.
#
# The walk comes from the game's own map files and the player's game as it is now, moving the player the way the game
# does: tile passage and terrain, events in the way, doors and other transfers, map edges, ledges, ice and conveyors,
# Surf, Waterfall, Rock Climb, Cut and Rock Smash when the player can use them (the game's own badge, move and golden
# tool rules), and events that move the player (stairs, jumps) or let them by only after a story step, with a field
# move or a key item. A way past an event whose condition it can't read (a battle, a choice) is never assumed open, and
# Strength boulders count as walls: then it says there's no way there right now rather than point a wrong way. Places
# already used up (a ball picked up, a gift taken) are skipped. The Guide's lists say which map events stand for each
# entry (tools/unlocks.rb reads them from the maps).
#
# The search runs a little each frame (a Fiber), so the game keeps going while it looks; reading one map is the most
# a frame holds (a few milliseconds, under a tenth of a second for the biggest). The target lasts until the
# player stops it, gets the item, or plays another save; it never goes in a save.
module GuideArrow
  STEPS = { 2 => [0, 1], 4 => [-1, 0], 6 => [1, 0], 8 => [0, -1] }.freeze
  # A field move's badge setting, golden tool and the HM or TM that goes with it (Scripts/HiddenMoves.rb).
  FIELD = { CUT: [:BADGEFORCUT, :GOLDENAXE, :HM01], ROCKSMASH: [:BADGEFORROCKSMASH, :GOLDENHAMMER, :TM94],
            STRENGTH: [:BADGEFORSTRENGTH, :GOLDENGAUNTLET, :HM04], SURF: [:BADGEFORSURF, :GOLDENSURFBOARD, :HM03],
            WATERFALL: [:BADGEFORWATERFALL, :GOLDENJETPACK, :HM05], ROCKCLIMB: [:BADGEFORROCKCLIMB, :GOLDENCLAWS, :TM101],
            DIVE: [:BADGEFORDIVE, :GOLDENSCUBAGEAR, :HM06] }.freeze
  # The field move a script condition asks for, by the game's own call. Strength moves boulders, which are puzzles: a
  # branch on it is never assumed to let the player by.
  MOVE_CALLS = [["pbRockClimb", :ROCKCLIMB], ["pbCut", :CUT], ["pbRockSmash", :ROCKSMASH], ["pbWaterfall", :WATERFALL],
                ["pbWaterfallDialogue", :WATERFALL], ["pbSurf", :SURF], ["pbDive", :DIVE], ["pbStrength", nil]].freeze
  LOOK_AHEAD = 6      # the arrow points at the path this many steps on
  BUDGET = 0.006      # seconds of searching a frame
  CHECK_EVERY = 64    # tiles searched between looks at the clock
  GOT_FRAMES = 120    # how long "got it" stays up
  NEAR = 10           # steps from a hidden target that count as its area

  # A target: the name the top line shows, the [map, event] spots that have it (a third `true` leads only to the area
  # around that one, for something with nothing to see), the text a page that hands it over
  # holds (so a used-up ball or gift is skipped; nil for one that never runs out, like a shop or a tutor), and the item
  # whose arrival in the bag ends it; `near` leads only to the area around it, for what's meant to be searched for (a
  # hidden item, a quest step); `done`, asked each time an event has run, ends it when true (a quest step moved on);
  # `instead`, asked when there's no way there, gives the way to what unlocks it (a Department Store floor's sticker
  # quest), or nil.
  Target = Struct.new(:name, :spots, :needle, :item, :near, :had, :trainer, :done, :instead)

  class << self
    attr_reader :target, :state, :steps, :locked

    def start(name, spots, needle: nil, item: nil, near: false, done: nil, instead: nil)
      had = item && $PokemonBag ? $PokemonBag.pbQuantity(item) : 0
      @target = Target.new(name, spots, needle, item, near, had, $Trainer && $Trainer.object_id, done, instead)
      @path = nil
      replan
    end

    def stop
      @target = @fiber = @path = @state = @locked = nil
      Overlay.hide
    end

    def active?
      !@target.nil?
    end

    # Each map frame: carry the search on, follow the player along the path, and draw.
    def update
      stop if @target && (!$Trainer || $Trainer.object_id != @target.trainer)
      return Overlay.hide unless @target && $game_map && $game_player
      return got if @state == :got
      if @target.item && $PokemonBag && $PokemonBag.pbQuantity(@target.item) > @target.had
        @state = :got
        @got = GOT_FRAMES
        return got
      end
      busy = $game_system && $game_system.map_interpreter.running?
      ran = @was_busy && !busy   # an event just ran: doors, switches or the target may have changed
      @was_busy = busy
      if ran && @target.done && @target.done.call
        @state = :got
        @got = GOT_FRAMES
        return got
      end
      replan if ran
      run_search if @fiber
      follow unless @fiber
      Overlay.show(@target.name, status_line, arrow_angle)
    end

    # The arrow's angle in degrees (0 points right, 90 up), or nil when there's none to show.
    def arrow_angle
      return nil unless @state == :route && @index && @index < @path.size - 1
      ahead = @index
      ahead += 1 while ahead < @path.size - 1 && ahead - @index < LOOK_AHEAD && map_of(@path[ahead + 1]) == $game_map.map_id
      ax, ay = xy(@path[ahead])
      dx = ax - $game_player.x
      dy = ay - $game_player.y
      dx, dy = STEPS[@leave[@index]] if dx == 0 && dy == 0
      ((Math.atan2(-dy, dx) * 180 / Math::PI / 45).round * 45) % 360
    end

    # While the target is locked, what the walk leads to instead comes first: "quest locked, 12 steps to ...".
    def status_line
      return _INTL("quest locked, no way to {1} right now", @locked) if @locked && @state == :none
      return plain_status unless @locked && @state == :route
      return _INTL("quest locked, {1} steps to {2}", @steps, @locked) if @steps.to_i > 0
      @near ? _INTL("quest locked, search around here for {1}", @locked) : _INTL("quest locked, {1} is here", @locked)
    end

    def plain_status
      case @state
      when :finding then _INTL("finding the way...")
      when :route
        return _INTL("{1} steps", @steps) if @steps.to_i > 0
        @near ? _INTL("search around here") : _INTL("here")
      when :gone then _INTL("none left to get")
      when :got then @target.item ? _INTL("got it!") : _INTL("done!")
      else _INTL("no way there right now")
      end
    end

    # Plan again from where the player stands; the old arrow stays until the new path is ready.
    def replan
      @state = :finding unless @path
      target = @target
      start = node_here
      @fiber = Fiber.new { |deadline| search(target, start, deadline) }
    end

    private

    # The way to the target, or, when there's none and something unlocks it, the way to that; sixth, the name of what
    # unlocks it, so the top line says the target is locked even when there's no way to that yet. The
    # target itself is searched first every time, so the arrow turns back to it once it opens.
    def search(target, start, deadline)
      result = Finder.new(target).search(start, deadline)
      return result + [nil] unless result[0] == :none && target.instead
      way = target.instead.call
      return result + [nil] unless way
      unlock = Target.new(way[:name], way[:spots], way[:needle], nil, way[:near] || false)
      found = Finder.new(unlock).search(start, Fiber.yield(nil))
      found[0] == :route ? found + [way[:name]] : result + [way[:name]]   # locked, and no way to the key either
    end

    def got
      @got -= 1
      Overlay.show(@target.name, status_line, nil)
      stop if @got <= 0
    end

    def run_search
      result = @fiber.resume(clock + BUDGET)
      return if result.nil? && @fiber.alive?
      @fiber = nil
      @state, @path, @leave, @costs, @near, @locked = result
      @at = nil
      @index = nil
    end

    # The player moved: still on the path, count down; off it, plan again.
    def follow
      here = node_here
      return if here == @at
      @at = here
      return unless @path
      @index = @path.index(here)
      return replan unless @index
      @steps = @costs.last - @costs[@index]
    end

    def node_here
      Finder.key($game_map.map_id, $game_player.x, $game_player.y)
    end

    def map_of(key) = key >> 20

    def xy(key) = [key & 0x3ff, (key >> 10) & 0x3ff]

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  # One search: the shortest walk from the player's tile to a tile from which a live target event can be used, over
  # every map it needs, with the player's field moves and the game's switches as they are now.
  class Finder
    Ev = Struct.new(:id, :x, :y, :name, :tile_id, :character_name, :through, :trigger, :list, :rpg)

    def self.key(map, x, y) = (map << 20) | (y << 10) | x

    def initialize(target)
      @target = target
      @areas = {}
      @moves = {}
      dependents = $game_player.respond_to?(:pbHasDependentEvents?) && $game_player.pbHasDependentEvents?
      @surf = can_use?(:SURF) && !dependents && !$game_switches[:Cant_Surf]
    end

    # [state, path, leave, costs, near]: :route with the path's tiles, the way each is left, the steps so far at each
    # and whether it ends in a target's area rather than at it; :gone when every place is used up; :none when there's
    # no way. Hands control back (nil) when its time is up.
    def search(start, deadline)
      @deadline = deadline
      goals = goal_nodes
      return [:gone, nil, nil, nil, nil] if goals.empty?
      best = { start => 0 }
      back = {}
      heap = Heap.new
      heap.push(0, start)
      popped = 0
      until heap.empty?
        cost, node = heap.pop
        next if cost > best[node]
        return route(node, back, best, goals[node] == :near) if goals[node]
        popped += 1
        @deadline = Fiber.yield(nil) if (popped % CHECK_EVERY).zero? && clock > @deadline
        each_edge(node) do |to, step, dir|
          total = cost + step
          next if best[to] && best[to] <= total
          best[to] = total
          back[to] = [node, dir]
          heap.push(total, to)
        end
      end
      [:none, nil, nil, nil, nil]
    end

    # The map's view for this search, made the first time the search reaches it; a frame's time spent making maps
    # hands control back like the search does.
    def area(map_id)
      return @areas[map_id] if @areas.key?(map_id)
      @areas[map_id] = Area.build(self, map_id)
      @deadline = Fiber.yield(nil) if @deadline && clock > @deadline
      @areas[map_id]
    end

    def surf?
      @surf
    end

    # Kernel.pbRockClimb and the others' own rule: the badge (or the setting that waives it), then a party Pokémon
    # that knows the move or the golden tool with its HM; debug mode lets anything by, as the game does.
    def can_use?(move)
      return @moves[move] if @moves.key?(move)
      badge, tool, hm = FIELD[move]
      @moves[move] =
        if $game_switches[:NotPlayerCharacter] || !Object.const_defined?(badge)
          false
        else
          need = Object.const_get(badge)
          waived = Kernel.respond_to?(:ignoresBadgeRequirements) && Kernel.ignoresBadgeRequirements
          counts = defined?(HIDDENMOVESCOUNTBADGES) && HIDDENMOVESCOUNTBADGES
          badged = waived || (counts ? $Trainer.numbadges >= need : $Trainer.badges[need])
          (badged && ($DEBUG || pbCheckMove(move) || ($PokemonBag.pbHasItem?(tool) && $PokemonBag.pbHasItem?(hm)))) ? true : false
        end
    end

    # The map's events as the search sees them: the live ones (where they stand now, erased ones gone) on the
    # player's map, elsewhere each event's page as the game would pick it now.
    def events_for(map_id, rpg)
      if map_id == $game_map.map_id
        $game_map.events.values.map do |e|
          Ev.new(e.id, e.x, e.y, e.name, e.tile_id, e.character_name, e.through, e.trigger, e.list, e.event)
        end
      else
        rpg.events.values.map do |r|
          e = Game_Event.new(map_id, r)
          Ev.new(r.id, r.x, r.y, r.name, e.tile_id, e.character_name, e.through, e.trigger, e.list, r)
        end
      end
    end

    # The index of the page the game would run now (Game_Event#refresh's rules, with the event's own switch checks,
    # which read script switches like the time of day), or nil.
    def live_page(map_id, ev)
      probe = (map_id == $game_map.map_id && $game_map.events[ev.id]) || Game_Event.new(map_id, ev.rpg)
      ev.rpg.pages.rindex do |page|
        c = page.condition
        next false if c.switch1_valid && !probe.switchIsOn?(c.switch1_id)
        next false if c.switch2_valid && !probe.switchIsOn?(c.switch2_id)
        next false if c.variable_valid && probe.variableIsActive?(c.variable_id, c.variable_value)
        next false if c.self_switch_valid && $game_self_switches[[map_id, ev.id, c.self_switch_ch]] != true
        true
      end
    end

    # Tiles the player stands on to use the event, with the way they face (nil: any): on it for one walked over,
    # else in front of it, or across a counter.
    def use_tiles(area, ev)
      return [[ev.x, ev.y, nil]] if over_trigger?(area, ev)
      STEPS.flat_map do |dir, (dx, dy)|
        near = [[ev.x - dx, ev.y - dy, dir]]
        near << [ev.x - 2 * dx, ev.y - 2 * dy, dir] if area.counter?(ev.x - dx, ev.y - dy)
        near.select { |x, y, _| area.valid?(x, y) }
      end
    end

    # Game_Event#over_trigger?: set off by standing on it rather than facing it.
    def over_trigger?(area, ev)
      return false if ev.character_name != "" && !ev.through
      return false if ev.name == "HiddenItem"
      area.passable?(ev.x, ev.y, 0, false)
    end

    # Map connections as the game reads them: [map, x, y] on the other side of (x, y) off this map's edge.
    def connection(map_id, x, y)
      (MapFactoryHelper.getMapConnections || []).each do |c|
        next unless c[0] == map_id || c[3] == map_id
        other, nx, ny = c[0] == map_id ? [c[3], c[4] - c[1] + x, c[5] - c[2] + y] : [c[0], c[1] - c[4] + x, c[2] - c[5] + y]
        width, height = MapFactoryHelper.getMapDims(other)
        return [other, nx, ny] if nx >= 0 && ny >= 0 && nx < width && ny < height
      end
      nil
    end

    private

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def route(node, back, best, near)
      path = [node]
      leave = [nil]
      while (prev = back[path.first])
        path.unshift(prev[0])
        leave.unshift(prev[1])
      end
      [:route, path, leave, path.map { |n| best[n] }, near]
    end

    # Every tile from which a still-live target event can be used (:at), or for one meant to be searched for every
    # tile within NEAR steps of it (:near).
    def goal_nodes
      goals = {}
      (@target.spots || []).each do |map_id, event_id, near|
        area = area(map_id)
        ev = area && area.events.find { |e| e.id == event_id }
        next unless ev && live?(area, ev)
        if @target.near || near || ev.name == "HiddenItem"
          (-NEAR..NEAR).each do |dy|
            span = NEAR - dy.abs
            (-span..span).each do |dx|
              key = Finder.key(map_id, ev.x + dx, ev.y + dy)
              goals[key] ||= :near if area.valid?(ev.x + dx, ev.y + dy)
            end
          end
        else
          use_tiles(area, ev).each { |x, y, _| goals[Finder.key(map_id, x, y)] = :at }
        end
      end
      goals
    end

    # Whether the event still hands the target over: it has a page now, and not one after every page that gives it
    # (a ball's taken page, a gift's done page). On the last page that gives it, not once a one-time gift there is
    # done: one inside "switch X is off" (or the event's own self switch) whose branch turns X on, leaving the page as
    # it was (Spinel Town's Chansey sticker, the Department Store elevator).
    def live?(area, ev)
      return false unless ev.list
      return true unless @target.needle
      pages = ev.rpg.pages
      giving = pages.each_index.select { |i| page_text(pages[i]).include?(@target.needle) }
      return true if giving.empty?
      now = live_page(area.id, ev)
      return false unless now && now <= giving.max
      now < giving.max || gives_now?(area, ev, pages[now].list)
    end

    # Whether a command holding the needle can still run on the page: every command counts but those inside a
    # one-time branch that has run. Any other branch counts as open (a choice, a battle or the page itself may change
    # what it tests before it's reached).
    def gives_now?(area, ev, list)
      closed = []   # the indents of one-time branches already used
      list.each_with_index do |c, index|
        closed.reject! { |indent| indent >= c.indent }
        next unless closed.empty?
        return true if command_text(c).to_s.include?(@target.needle)
        closed << c.indent if c.code == 111 && used_once?(area, ev, list, index)
      end
      false
    end

    # A branch on a switch or the event's own self switch being off, whose body turns it on, once it's on.
    def used_once?(area, ev, list, index)
      kind, id, off = list[index].parameters
      return false unless off == 1 && [0, 2].include?(kind)
      body = list[(index + 1)..].take_while { |c| c.indent > list[index].indent }
      if kind == 0
        $game_switches[id] && body.any? { |c| c.code == 121 && c.parameters[2] == 0 && (c.parameters[0]..c.parameters[1]).include?(id) }
      else
        $game_self_switches[[area.id, ev.id, id]] == true && body.any? { |c| c.code == 123 && c.parameters == [id, 0] }
      end
    end

    # A page's scripts, with each Control Variables command written as the script it equals, so a needle can name a
    # variable a page changes ("$game_variables[175]": a Department Store sticker's giver).
    def page_text(page)
      page.list.filter_map { |c| command_text(c) }.join("\n")
    end

    def command_text(c)
      if c.code == 355 || c.code == 655 then c.parameters[0].to_s
      elsif c.code == 111 && c.parameters[0] == 12 then c.parameters[1].to_s
      elsif c.code == 122 then (c.parameters[0]..c.parameters[1]).map { |v| "$game_variables[#{v}]" }.join("\n")
      end
    end

    # Each move from a tile: its node, its cost in steps and the way it leaves.
    def each_edge(node)
      x = node & 0x3ff
      y = (node >> 10) & 0x3ff
      area = area(node >> 20)
      return unless area
      STEPS.each_key do |dir|
        step(area, x, y, dir).each { |to, cost| yield to, cost, dir }
      end
      area.actions_from(x, y).each { |to, cost, dir| yield to, cost, dir }
    end

    # Where a step from (x, y) toward `dir` ends up (Game_Player#move_down and the others, and what the step sets
    # off: a ledge's jump, a touch event, a waterfall's crest, ice, a conveyor), or [] when it's blocked.
    def step(area, x, y, dir)
      dx, dy = STEPS[dir]
      nx = x + dx
      ny = y + dy
      return off_edge(area, nx, ny) unless area.valid?(nx, ny)
      unless area.passable?(x, y, dir, true) && area.passable?(nx, ny, 10 - dir, true) && !area.blocker_at?(nx, ny)
        return bump(area, x, y, nx, ny, dir)
      end
      return arrive(area, nx, ny, dir, 1) unless area.tag(nx, ny) == PBTerrain::Ledge
      lx = nx + dx   # pbLedge: the jump lands past the ledge, or the player stays put
      ly = ny + dy
      return [] unless area.valid?(lx, ly) && area.passable?(lx, ly, 0, true) && !area.blocker_at?(lx, ly)
      arrive(area, lx, ly, dir, 2)
    end

    # Off the map's edge into a connected map (MapFactory#isPassableFromEdge?).
    def off_edge(area, x, y)
      to = connection(area.id, x, y)
      other = to && area(to[0])
      return [] unless other && other.valid?(to[1], to[2]) && other.passable?(to[1], to[2], 0, true) &&
                       !other.blocker_at?(to[1], to[2])
      [[Finder.key(*to), 1]]
    end

    # Blocked: a touch event in the way still runs (Game_Player#check_event_trigger_touch), and may move the player.
    def bump(area, x, y, nx, ny, dir)
      area.events_at(nx, ny).flat_map do |ev|
        next [] unless [1, 2].include?(ev.trigger) && !over_trigger?(area, ev)
        landings(area, ev, x, y, dir).grep(Array)
      end
    end

    # On a tile after a step: touch events here run; a crest carries the player down, ice and conveyors slide them.
    # A touch event it can't follow (a guard that may turn the player back) closes the tile.
    def arrive(area, x, y, dir, cost)
      ran = area.events_at(x, y).flat_map do |ev|
        next [] unless [1, 2].include?(ev.trigger) && over_trigger?(area, ev)
        landings(area, ev, x, y, dir)
      end
      # A live target's own touch tile is the place to get to, whatever its scene then does (moves the player on, or
      # runs something it can't follow).
      return [[Finder.key(area.id, x, y), cost]] if !ran.empty? && target_at?(area, x, y)
      moved = ran.grep(Array)
      return moved.map { |to, c| [to, c - 1 + cost] } unless moved.empty?   # the step itself set it off
      return [] if ran.include?(:unknown)   # a touch event it can't follow closes its tile
      tag = area.tag(x, y)
      if tag == PBTerrain::WaterfallCrest && dir == 2   # Kernel.pbDescendWaterfall
        y += 1 while area.valid?(x, y + 1) && waterfall?(area.tag(x, y))
      elsif tag == PBTerrain::Ice   # Kernel.pbSlideOnIce
        x, y = slide(area, x, y, dir) { |t| t == PBTerrain::Ice }
      elsif conveyor(tag)   # Kernel.pbConveyorMove
        x, y = slide(area, x, y, conveyor(tag)) { |t| conveyor(t) }
      end
      [[Finder.key(area.id, x, y), cost]]
    end

    def target_at?(area, x, y)
      area.events_at(x, y).any? do |ev|
        (@target.spots || []).any? { |map, event| map == area.id && event == ev.id } && live?(area, ev)
      end
    end

    # Slides on while the tile under the player is one the block accepts and the next step is open; a conveyor turns.
    def slide(area, x, y, dir)
      1000.times do
        break unless yield(area.tag(x, y))
        dir = conveyor(area.tag(x, y)) || dir
        dx, dy = STEPS[dir]
        nx = x + dx
        ny = y + dy
        break unless area.valid?(nx, ny) && area.passable?(x, y, dir, true) && area.passable?(nx, ny, 10 - dir, true) &&
                     !area.blocker_at?(nx, ny)
        x = nx
        y = ny
      end
      [x, y]
    end

    def conveyor(tag)
      case tag
      when PBTerrain::DownConveyor then 2
      when PBTerrain::LeftConveyor then 4
      when PBTerrain::RightConveyor then 6
      when PBTerrain::UpConveyor then 8
      end
    end

    def waterfall?(tag)
      tag == PBTerrain::Waterfall || tag == PBTerrain::WaterfallCrest
    end

    # Where running the event can leave the player: [node, cost] for each way it moves them, and :unknown for a way
    # it can't follow.
    def landings(area, ev, x, y, dir)
      Script.new(self, area, ev, dir).run.filter_map do |to|
        next :unknown if to == :unknown
        next unless to.is_a?(Array)
        map_id = to[0] || area.id
        next if map_id == area.id && to[1] == x && to[2] == y
        [Finder.key(map_id, to[1], to[2]), 1 + (map_id == area.id ? (to[1] - x).abs + (to[2] - y).abs : 0)]
      end
    end
  end

  # One map for one search: its tiles (Game_Map#passable? and #playerPassable?, with water open when the player can
  # Surf), its events by tile, which of them block, and the moves its action events and waterfalls offer.
  class Area
    attr_reader :id, :events, :choices

    def self.build(finder, map_id)
      return nil unless $cache.mapinfos && $cache.mapinfos[map_id]
      rpg = $cache.map_load(map_id)
      tileset = rpg && $cache.RXtilesets[rpg.tileset_id]
      tileset ? new(finder, map_id, rpg, tileset) : nil
    end

    def initialize(finder, map_id, rpg, tileset)
      @finder = finder
      @id = map_id
      @width = rpg.width
      @height = rpg.height
      @data = rpg.data
      @passages = tileset.passages
      @priorities = tileset.priorities
      @tags = tileset.terrain_tags
      @events = finder.events_for(map_id, rpg)
      @at = {}
      @events.each { |ev| (@at[ev.y * 1024 + ev.x] ||= []) << ev if ev.list }
      @cleared = {}
      @actions = {}
      @choices = {}
      @events.each { |ev| read_choices(ev) if ev.list && [0, 1, 2].include?(ev.trigger) }
      @events.each { |ev| read_action(ev) if ev.list && ev.trigger == 0 }
      read_waterfalls if finder.surf? && finder.can_use?(:WATERFALL)
    end

    def valid?(x, y) = x >= 0 && y >= 0 && x < @width && y < @height

    def events_at(x, y) = @at[y * 1024 + x] || []

    def actions_from(x, y) = @actions[y * 1024 + x] || []

    # A character in the player's way (Game_Character#passableEx?), unless the player can clear it (a Cut tree, a
    # Rock Smash rock).
    def blocker_at?(x, y)
      events_at(x, y).any? { |ev| !ev.through && ev.character_name != "" && !@cleared[ev.id] }
    end

    def tag(x, y)
      [2, 1, 0].each do |i|
        tile = @data[x, y, i]
        return 0 if tile.nil?
        t = @tags[tile]
        return t if t && t > 0
      end
      0
    end

    def counter?(x, y)
      return false unless valid?(x, y)
      [2, 1, 0].each do |i|
        tile = @data[x, y, i]
        return false if tile.nil?
        return true if @passages[tile] && @passages[tile] & 0x80 == 0x80
      end
      false
    end

    # Game_Map#passable? for the player (`player`, with #playerPassable?'s Surf rule) or for no one (an event's own
    # tile), the tile events' passage first.
    def passable?(x, y, d, player)
      return false unless valid?(x, y)
      bit = (1 << (d / 2 - 1)) & 0x0f
      events_at(x, y).each do |ev|
        next if ev.through || @cleared[ev.id]
        return false if @passages[ev.tile_id] & bit != 0
        return false if @passages[ev.tile_id] & 0x0f == 0x0f
        return true if @priorities[ev.tile_id] == 0
      end
      [2, 1, 0].each do |i|
        tile = @data[x, y, i]
        return false if tile.nil?
        return true if player && @finder.surf? && pbIsPassableWaterTag?(@tags[tile])
        return false if @passages[tile] & bit != 0
        return false if @passages[tile] & 0x0f == 0x0f
        return true if @priorities[tile] == 0
      end
      true
    end

    private

    # An action event that moves the player gives a move from each tile it's used from; one that erases itself when
    # used (a tree, a rock) stops blocking.
    def read_action(ev)
      @finder.use_tiles(self, ev).each do |x, y, dir|
        (dir ? [dir] : STEPS.keys).each do |face|
          Script.new(@finder, self, ev, face).run.each do |to|
            if to == :erased
              @cleared[ev.id] = true
            elsif to.is_a?(Array)
              map_id = to[0] || @id
              next if map_id == @id && to[1] == x && to[2] == y
              cost = 1 + (map_id == @id ? (to[1] - x).abs + (to[2] - y).abs : 0)
              (@actions[y * 1024 + x] ||= []) << [Finder.key(map_id, to[1], to[2]), cost, face]
            end
          end
        end
      end
    end

    # The values the player can give a variable by a choice in one of the map's events (an elevator's floor).
    def read_choices(ev)
      Script.new(@finder, self, ev, 2).run.grep(Hash).each do |set|
        set.each { |var, value| (@choices[var] ||= []) << value if value.is_a?(Numeric) && !(@choices[var] || []).include?(value) }
      end
    end

    # Facing up at a waterfall from the water carries the player to its top (Kernel.pbAscendWaterfall).
    def read_waterfalls
      (1...@height).each do |y|
        (0...@width).each do |x|
          next unless waterfall?(tag(x, y - 1)) && !waterfall?(tag(x, y)) && pbIsPassableWaterTag?(tag(x, y))
          top = y - 1
          top -= 1 while top >= 0 && waterfall?(tag(x, top))
          (@actions[y * 1024 + x] ||= []) << [Finder.key(@id, x, top), y - top, 8] if top >= 0
        end
      end
    end

    def waterfall?(tag)
      tag == PBTerrain::Waterfall || tag == PBTerrain::WaterfallCrest
    end
  end

  # Runs an event's commands far enough to see where they leave the player: a transfer, a move route on the player (a
  # staircase, a jump, a climb) or erasing itself, through the conditional branches it can read (switches, variables,
  # self switches, the player's facing, a field move, a key item in the bag) and down every branch of a choice the
  # player makes (Show Choices, or a message's \ch[variable] list, like an elevator's floors). A variable another event
  # on the map lets the player choose is read as each value it can be given. A branch on anything else (a battle, a
  # script) ends that way with nothing, so it never lets the player by.
  class Script
    FORKS = 64   # ways one event's run may split into, so no event can make the search crawl

    def initialize(finder, area, ev, dir)
      @finder = finder
      @area = area
      @ev = ev
      @dir = dir
    end

    # Every way the event can end: [map or nil for this one, x, y] where it leaves the player, :erased, :unknown for a
    # way it can't follow, and {variable => value} for each set of the player's choices.
    def run
      @out = []
      @runs = 0
      x, y = start
      walk(0, x, y, @dir, false, {}, {}, [])
      @out.uniq
    end

    private

    # Runs on from `index`; a choice runs each of its ways on its own.
    def walk(index, x, y, face, moved, taken, vars, picked)
      return if (@runs += 1) > FORKS
      list = @ev.list || []
      while index < list.size
        cmd = list[index]
        case cmd.code
        when 101   # a message: one that asks (\ch[variable, cancel, choices]) sets the variable to the choice
          var, count = choice_in(list, index)
          if var
            count.times { |i| walk(index + 1, x, y, face, moved, taken.dup, vars.merge(var => i), picked | [var]) }
            return
          end
        when 102   # show choices: each branch
          branches(list, index).each { |j| walk(j + 1, x, y, face, moved, taken.dup, vars.dup, picked) }
          return
        when 402, 403   # a chosen branch's end: on past the choices
          index = past_choices(list, index)
          next
        when 111   # conditional branch: when false, on to its else or its end
          if (var = chosen_elsewhere(cmd.parameters, vars))
            @area.choices[var].each { |v| walk(index, x, y, face, moved, taken.dup, vars.merge(var => v), picked) }
            return
          end
          result = condition(cmd.parameters, face, vars)
          return finish(:unknown, vars, picked) if result.nil?
          taken[cmd.indent] = result
          unless result
            index = past(list, index)
            next
          end
        when 411   # else: skipped when the branch was taken
          if taken[cmd.indent]
            index = past(list, index)
            next
          end
        when 115 then break   # exit event processing
        when 122 then control(cmd.parameters, vars)
        when 201   # transfer player (to a fixed place only)
          return finish(cmd.parameters[0] == 0 ? [cmd.parameters[1], cmd.parameters[2], cmd.parameters[3]] : :unknown, vars, picked)
        when 209   # move route, on the player only
          if cmd.parameters[0] == -1
            x, y, face = route(cmd.parameters[1], x, y, face)
            moved = true
          end
        when 355
          return finish(:erased, vars, picked) if cmd.parameters[0].to_s.strip == "pbEraseThisEvent"
        end
        index += 1
      end
      finish(moved ? [nil, x, y] : nil, vars, picked)
    end

    def finish(outcome, vars, picked)
      @out << outcome if outcome
      @out << picked.to_h { |v| [v, vars[v]] } unless picked.empty?
    end

    # [variable, number of choices] when the message at `index` (with its continuation lines) asks with \ch.
    def choice_in(list, index)
      text = list[index].parameters[0].to_s.dup
      index += 1
      while index < list.size && list[index].code == 401
        text << list[index].parameters[0].to_s
        index += 1
      end
      found = text.match(/\\ch\[(\d+),\s*-?\d+,(.*?)\]/m)
      found && [found[1].to_i, found[2].split(",").size]
    end

    # The command index of each branch (When ..., When Cancel) of the Show Choices at `index`.
    def branches(list, index)
      indent = list[index].indent
      found = []
      index += 1
      while index < list.size && !(list[index].code == 404 && list[index].indent == indent)
        found << index if [402, 403].include?(list[index].code) && list[index].indent == indent
        index += 1
      end
      found
    end

    def past_choices(list, index)
      indent = list[index].indent
      index += 1 until index >= list.size || (list[index].code == 404 && list[index].indent == indent)
      index + 1
    end

    # A variable this condition reads that the player sets through another event's choice, not yet set on this run.
    def chosen_elsewhere(params, vars)
      return nil unless params[0] == 1 && @area.choices.key?(params[1]) && !vars.key?(params[1])
      params[1]
    end

    # Control Variables, on this run's own copy: a constant or another variable set, added, taken away, multiplied,
    # divided or taken modulo. Anything else (a random number, a game value) leaves the variable unknown.
    def control(params, vars)
      first, last, op, kind, operand = params
      value = case kind
              when 0 then operand
              when 1 then read(operand, vars)
              end
      (first..last).each do |id|
        now = read(id, vars)
        vars[id] =
          if !value.is_a?(Numeric) then nil
          elsif op == 0 then value
          elsif !now.is_a?(Numeric) then nil
          else
            case op
            when 1 then now + value
            when 2 then now - value
            when 3 then now * value
            when 4 then value == 0 ? nil : now / value
            when 5 then value == 0 ? nil : now % value
            end
          end
      end
    end

    def read(id, vars)
      vars.key?(id) ? vars[id] : $game_variables[id]
    end

    # The first command after a branch's body: the next one at its indent or shallower.
    def past(list, index)
      indent = list[index].indent
      index += 1
      index += 1 while index < list.size && list[index].indent > indent
      index
    end

    # Where the player is when the event starts: on it (stepped onto, or standing on it) or in front of it.
    def start
      return [@ev.x, @ev.y] if @finder.over_trigger?(@area, @ev)
      dx, dy = STEPS[@dir]
      [@ev.x - dx, @ev.y - dy]
    end

    # A conditional branch's result (RPG Maker's codes, as Interpreter#command_111 reads them), or nil when it can't
    # be read.
    def condition(params, face, vars)
      case params[0]
      when 0
        return nil if script_switch?(params[1])
        ($game_switches[params[1]] ? true : false) == (params[2] == 0)
      when 1 then variable(params, vars)
      when 2
        on = $game_self_switches[[@area.id, @ev.id, params[1]]] == true
        params[2] == 0 ? on : !on
      when 6 then params[1] == -1 ? face == params[2] : nil
      when 12 then script(params[1].to_s.strip)
      end
    end

    def script_switch?(id)
      name = $cache.RXsystem && $cache.RXsystem.switches[id]
      name ? name.start_with?("s:") : false
    end

    def variable(params, vars)
      a = read(params[1], vars)
      b = params[2] == 0 ? params[3] : read(params[3], vars)
      return nil unless a.is_a?(Numeric) && b.is_a?(Numeric)
      case params[4]
      when 0 then a == b
      when 1 then a >= b
      when 2 then a <= b
      when 3 then a > b
      when 4 then a < b
      when 5 then a != b
      end
    end

    def script(text)
      if (item = text[/\A\$PokemonBag\.pbQuantity\(\s*:(\w+)\s*\)\s*>\s*0\z/, 1] ||
                 text[/\A\$PokemonBag\.pbHasItem\?\(\s*:(\w+)\s*\)\z/, 1])
        return $PokemonBag.pbQuantity(item.to_sym) > 0
      end
      call = text[/\A(?:Kernel\.)?(\w+)\z/, 1]
      found = call && MOVE_CALLS.find { |name, _| name == call }
      return nil unless found
      found[1] ? @finder.can_use?(found[1]) : nil
    end

    # A move route's effect on the player: steps, jumps and turns (RPG::MoveCommand codes).
    def route(move_route, x, y, face)
      (move_route.list || []).each do |m|
        dx, dy = STEPS[face]
        case m.code
        when 1 then y += 1
        when 2 then x -= 1
        when 3 then x += 1
        when 4 then y -= 1
        when 5 then x -= 1; y += 1
        when 6 then x += 1; y += 1
        when 7 then x -= 1; y -= 1
        when 8 then x += 1; y -= 1
        when 12 then x += dx; y += dy
        when 13 then x -= dx; y -= dy
        when 14 then x += m.parameters[0].to_i; y += m.parameters[1].to_i
        when 16 then face = 2
        when 17 then face = 4
        when 18 then face = 6
        when 19 then face = 8
        when 20 then face = { 2 => 4, 4 => 8, 8 => 6, 6 => 2 }[face]
        when 21 then face = { 2 => 6, 6 => 8, 8 => 4, 4 => 2 }[face]
        when 22 then face = 10 - face
        end
      end
      [x, y, face]
    end
  end

  # A binary heap of [cost, node], cheapest first.
  class Heap
    def initialize
      @items = []
    end

    def empty? = @items.empty?

    def push(cost, node)
      @items << [cost, node]
      i = @items.size - 1
      while i > 0
        parent = (i - 1) / 2
        break if @items[parent][0] <= @items[i][0]
        @items[parent], @items[i] = @items[i], @items[parent]
        i = parent
      end
    end

    def pop
      top = @items.first
      last = @items.pop
      return top if @items.empty?
      @items[0] = last
      i = 0
      loop do
        l = 2 * i + 1
        small = i
        small = l if l < @items.size && @items[l][0] < @items[small][0]
        small = l + 1 if l + 1 < @items.size && @items[l + 1][0] < @items[small][0]
        break if small == i
        @items[small], @items[i] = @items[i], @items[small]
        i = small
      end
      top
    end
  end

  # The arrow beside the player and the line at the top, in their own viewport over the map: made when first shown,
  # let go with the map's sprites (menus, battles).
  module Overlay
    RADIUS = 34   # pixels from the player's middle to the arrow's

    class << self
      def show(name, status, angle)
        make unless @viewport
        text("#{name}: #{status}")
        @arrow.visible = !angle.nil?
        return unless angle
        rad = angle * Math::PI / 180
        @arrow.angle = angle
        @arrow.x = $game_player.screen_x + (Math.cos(rad) * RADIUS).round
        @arrow.y = $game_player.screen_y - 16 - (Math.sin(rad) * RADIUS).round
      end

      def hide
        return unless @viewport
        @arrow.visible = false
        @line.visible = false
      end

      def dispose
        return unless @viewport
        [@arrow, @line].each do |sprite|
          sprite.bitmap.dispose
          sprite.dispose
        end
        @viewport.dispose
        @viewport = @said = nil
      end

      private

      def make
        @viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
        @viewport.z = 99990
        @arrow = Sprite.new(@viewport)
        @arrow.bitmap = arrow_bitmap
        @arrow.ox = 16
        @arrow.oy = 16
        @line = Sprite.new(@viewport)
        @line.bitmap = Bitmap.new(Graphics.width, 28)
      end

      def text(said)
        @line.visible = true
        return if said == @said
        @said = said
        bitmap = @line.bitmap
        bitmap.clear
        pbSetSmallFont(bitmap)
        width = bitmap.text_size(said).width + 24
        bitmap.fill_rect((Graphics.width - width) / 2, 2, width, 24, Color.new(0, 0, 0, 160))
        pbDrawTextPositions(bitmap, [[said, Graphics.width / 2, 2, 2, Color.new(248, 248, 248), Color.new(40, 40, 40)]])
      end

      # A gold arrow pointing right with a dark edge, drawn once.
      def arrow_bitmap
        bitmap = Bitmap.new(32, 32)
        [[Color.new(40, 32, 16), 0], [Color.new(248, 208, 80), 2]].each do |color, inset|
          bitmap.fill_rect(3 + inset, 12 + inset, 15 - inset, 8 - 2 * inset, color)   # shaft
          (15..29 - inset).each do |x|   # head, narrowing to its tip
            half = 29 - inset - x
            bitmap.fill_rect(x, 16 - half, 1, 2 * half, color) if half > 0
          end
        end
        bitmap
      end
    end
  end
end

RebornHook.around('Scene_Map', :update, :guide_arrow) do |game|
  game.call
  GuideArrow.update if $scene.equal?(self)
end

RebornHook.around('Scene_Map', :disposeSpritesets, :guide_arrow) do |game|
  GuideArrow::Overlay.dispose
  game.call
end
