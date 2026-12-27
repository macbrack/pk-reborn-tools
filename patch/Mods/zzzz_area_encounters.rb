# Area Encounters: an "Encounters" button in the Reborn Pokégear that lists, with icons, every wild Pokémon of the
# map the player is on, by method: walking (each time-of-day table its own page), surfing, cave, each rod, Headbutt and
# Rock Smash. Every method the map has gets a page. The ones that apply from the spot the player stands on right now
# (the hour, the water or tree they face) come first, marked "now"; then the ones within reach on screen around them
# (grass, water, a Headbutt tree or Rock Smash rock in view), marked "nearby"; then the rest of the map. Static
# Pokémon standing on screen (one-off wild battles placed on the map) get a page of their own while in view. Nothing
# about encounters changes.
# With a draft in force through the draft connector, each icon carries the connector's mark: a gold check on a drafted
# species, a red X on an undrafted one (or only one of them, or none, by the player's Draft Checks choice in Options).
#
# Which table applies where mirrors the game, so keep these in step with it:
#  - walking and surfing: PokemonEncounters#pbEncounterType, #isEncounterPossibleHere? and #pbGenerateEncounter's
#    rate check (patch/Mods/Encounters.rb under AllGen, Scripts/Encounters.rb without);
#  - fishing: the rods' guard in ItemHandlers::UseInField[:OLDROD] (Scripts/ItemEffects.rb);
#  - Headbutt and Rock Smash: the "HeadbuttTree" and "Rock" event checks in Scripts/HiddenMoves.rb;
#  - static Pokémon: map events whose live page calls pbWildBattle, pbDoubleWildBattle or pbGenerateWildPokemon
#    (for pbWildBattleObject) in a script command (Scripts/Field.rb).
# Weather never changes Reborn's encounter tables, so there are no weather pages.

module AreaEncounters
  LABEL = "Encounters".freeze
  RODS = [[:OldRod, "Old Rod"], [:GoodRod, "Good Rod"], [:SuperRod, "Super Rod"]].freeze
  TIMES = { LandMorning: "Morning", LandDay: "Day", LandNight: "Night" }.freeze

  NEARBY = [8, 6]   # tiles across and down from the player that count as nearby: about the 512x384 screen

  # A static Pokémon's battle in an event's script: the species and level of each Pokémon it fights.
  STATIC_CALL = /pb(?:Double)?WildBattle\(\s*:(\w+)\s*,\s*(\d+)(?:\s*,\s*:(\w+)\s*,\s*(\d+))?|pbGenerateWildPokemon\(\s*:(\w+)\s*,\s*(\d+)/
  SCRIPT = [355, 655].freeze   # the event commands that hold a script: its first line and the lines after it
  BY_PLAYER = [0, 1, 2].freeze   # event triggers the player sets off (action, player touch, event touch)

  # One list on the screen. `now`: it applies from this spot right now. `near`: what it needs (`kind`, a key of
  # surroundings) is on screen around the player.
  Page = Struct.new(:title, :note, :now, :entries, :kind, :near)
  # One species in a table: its form (for the icon), its level range and its chance in percent (a Float). A static
  # Pokémon has no chance; `count` says how many of that species stand on screen.
  Entry = Struct.new(:species, :form, :min, :max, :chance, :count)

  # A species' wild form as the game picks it (its OnCreation code), as of `time`. Random picks show the first form.
  class FormClock
    def initialize(time)
      @time = time
    end

    def pbGetTimeNow
      @time
    end

    def rand(*)
      0
    end
  end

  class << self
    # Every page for this map, whether or not it applies from the spot the player stands on: walking (a page per
    # time-of-day table), surfing, cave, each rod, Headbutt and Rock Smash, wherever the map has encounters for them,
    # and the static Pokémon on screen (on any map, tables or not). The ones that apply right now come first, then the
    # nearby ones, then the rest. Empty where there is nothing.
    def pages
      map = $cache.mapdata[$game_map.map_id]
      now = pbGetTimeNow
      list = map ? table_pages(map, now) : []
      list = (list + [RebornSettings.on?(:encounter_statics) ? static_page(now) : nil]).compact
      around = surroundings
      list.each do |p|
        p.near = !p.now && !!around[p.kind]
        p.title = "#{p.title} (#{p.now ? 'now' : 'nearby'})" if (p.now || p.near) && list.size > 1
      end
      list.each_with_index.sort_by { |p, i| [p.now ? 0 : p.near ? 1 : 2, i] }.map(&:first)
    end

    # The pages of the map's encounter tables.
    def table_pages(map, now)
      here = step_type(map, now)
      walking_pages(map, now, here) + stepping_pages(map, now, here) + facing_pages(map, now)
    end

    # What is on screen around the player (NEARBY): :grass, :water (water to surf), :fishing (water or Grime a rod
    # could fish), :headbutt and :rock (a Headbutt tree or Rock Smash rock not yet used), :static (a static Pokémon
    # to battle), and :cave on a cave map,
    # where every step counts. The same tile and event tests as the walking, rod and field move checks. Steps follow
    # pbEncounterType: on a cave map grass draws the cave table, and with wild battles off no step draws at all.
    def surroundings
      found = scan
      cave = $PokemonEncounters.isCave?
      found[:grass] = false if cave
      found[:cave] = cave
      %i[grass water cave].each { |kind| found[kind] = false } if $game_switches[:WildBattles]
      found
    end

    def scan
      px = $game_player.x
      py = $game_player.y
      found = {}
      (px - NEARBY[0]..px + NEARBY[0]).each do |x|
        (py - NEARBY[1]..py + NEARBY[1]).each do |y|
          next unless $game_map.valid?(x, y)
          tag = $game_map.terrain_tag(x, y)
          found[:grass] = true if pbIsGrassTag?(tag)
          found[:water] = true if pbIsPassableWaterTag?(tag)
          found[:fishing] = true if pbIsWaterTag?(tag) || pbIsGrimeTag?(tag)
        end
      end
      on_screen.each do |event|
        next unless event.list && event.list.length > 1
        found[:headbutt] = true if event.name == "HeadbuttTree"
        found[:rock] = true if event.name == "Rock"
        found[:static] = true if statics(event).any?
      end
      found
    end

    # The map's events within NEARBY of the player, closest first.
    def on_screen
      px = $game_player.x
      py = $game_player.y
      near = $game_map.events.values.select { |e| (e.x - px).abs <= NEARBY[0] && (e.y - py).abs <= NEARBY[1] }
      near.sort_by { |e| (e.x - px).abs + (e.y - py).abs }
    end

    # The static Pokémon an event fights right now, as [species, level] pairs: only from its live page (so one not
    # yet unlocked or already beaten, which the game turns to another page or erases, gives none), only one the
    # player can walk up to, and only the species its sprite shows. That leaves out the surprises the game hides on
    # purpose: invisible ones (Kecleon), ones disguised as something else (a Magcargo rock, an item that is an
    # Amoonguss, a Teddiursa that is a Zorua) and battles a cutscene starts. A visible one whose battle waits on an
    # item or a story step inside its script (about a fifth of them) still shows: its sprite gives it away already.
    def statics(event)
      return [] unless event.list && BY_PLAYER.include?(event.trigger) && !event.transparent
      shown = event.character_name.to_s[/\Apkmn_([a-z]{3})/i, 1]
      return [] unless shown
      text = event.list.select { |c| SCRIPT.include?(c.code) }.map { |c| c.parameters[0].to_s }.join("\n")
      text.scan(STATIC_CALL).flat_map { |m| m.compact.each_slice(2).to_a }
          .map { |species, level| [species.upcase.to_sym, level.to_i] }
          .select { |species, _| species.to_s[0, 3].casecmp?(shown) && $cache.pkmn[species] }
    end

    # The table a step from this spot draws from at `time`, as pbEncounterType picks it, or nil when no step here
    # can start a battle (not on grass or water, wild battles off, a rate of 0).
    def step_type(map, time)
      encounters = $PokemonEncounters
      return nil if $game_switches[:WildBattles] || !encounters.isEncounterPossibleHere?
      type = if $PokemonGlobal && $PokemonGlobal.surfing then :Water
             elsif encounters.isCave? then :Cave
             elsif encounters.isGrass? then land_type(map, time)
             end
      type if type && steps?(map, type)
    end

    # The walking table in force at `time`, whether or not the player stands on grass.
    def land_type(map, time)
      type = :Land
      type = :LandNight if map.LandNight && PBDayNight.isNight?(time)
      type = :LandDay if map.LandDay && PBDayNight.isDay?(time)
      type = :LandMorning if map.LandMorning && PBDayNight.isMorning?(time)
      type
    end

    def walking_pages(map, now, here)
      return [] unless steps?(map, :Land)
      hours = (0...24).group_by { |hour| land_type(map, at_hour(now, hour)) }
      hours.sort_by { |type, _| TIMES.keys.index(type) || TIMES.size }.map do |type, list|
        label = TIMES[type] || (hours.size == 1 ? nil : "Other times")
        title = label ? "Walking: #{label}" : "Walking"
        time = type == here ? now : at_hour(now, list.first)
        kind = :grass if type == land_type(map, now)   # grass nearby only counts for the table in force
        page(map, type, title, hours.size == 1 ? nil : spans(list), time, now: type == here, kind: kind)
      end
    end

    def stepping_pages(map, now, here)
      [[:Water, "Surfing", :water], [:Cave, "Cave", :cave]].map do |type, title, kind|
        page(map, type, title, nil, now, now: type == here, kind: kind) if steps?(map, type)
      end
    end

    def facing_pages(map, now)
      fish = fishing?
      event = $game_player.pbFacingEvent
      live = event && event.list && event.list.length > 1
      found = RODS.map do |type, name|
        page(map, type, name, "Fished from the water's edge", now, now: fish, kind: :fishing)
      end
      found << page(map, :Headbutt, "Headbutt", "Shake a tree", now, now: !!(live && event.name == "HeadbuttTree"),
                    kind: :headbutt)
      found << page(map, :RockSmash, "Rock Smash", "1 in 4 rocks hides one", now,
                    now: !!(live && event.name == "Rock"), kind: :rock)
    end

    # The static Pokémon on screen, closest first, one entry per species. Marked now when the player faces one.
    def static_page(now)
      found = on_screen.flat_map { |event| statics(event) }
      return nil if found.empty?
      entries = found.group_by(&:first).map do |species, list|
        levels = list.map(&:last)
        Entry.new(species, form_of(species, now), levels.min, levels.max, nil, list.size)
      end
      facing = $game_player.pbFacingEvent
      Page.new("Static Pokémon", "Walk up to battle", !!(facing && statics(facing).any?), entries, :static)
    end

    # True when a rod would work from here.
    def fishing?
      terrain = Kernel.pbFacingTerrainTag
      ahead = $game_map.passable?($game_player.x, $game_player.y, $game_player.direction)
      (pbIsWaterTag?(terrain) || pbIsGrimeTag?(terrain)) && (ahead || ($PokemonGlobal && $PokemonGlobal.surfing))
    end

    # Walking and surfing never start a battle while the map's rate for them is 0.
    def steps?(map, type)
      rate = case type
             when :Water then map.waterrate
             when :Cave then map.caverate
             else map.landrate
             end
      rate.to_i > 0
    end

    def page(map, type, title, note, time, now: false, kind: nil)
      table = map.send(type)
      return nil if table.nil? || table.empty?
      Page.new(title, note, now, entries(table, time), kind)
    end

    # One entry per species: its slots' chances added up and their level ranges joined. Likeliest first. The game
    # draws from the table's own total, which some tables leave off 100, so the chance is a share of that total.
    def entries(table, time)
      total = table.values.flatten(1).sum { |s| s[0] }.to_f
      list = table.map do |species, slots|
        Entry.new(species, form_of(species, time), slots.map { |s| s[1] }.min, slots.map { |s| s[2] }.max,
                  slots.sum { |s| s[0] } * 100 / total)
      end
      list.each_with_index.sort_by { |e, i| [-e.chance, i] }.map(&:first)
    end

    # The draft connector's mark picture for an entry (DraftMarks.mark: the player's choice of checks, red X's, both or
    # none), or nil without the connector or a draft in force.
    def draft_mark(entry)
      return nil unless RebornDraft.in_force? && defined?(DraftMarks) && DraftMarks.respond_to?(:mark)
      DraftMarks.mark(RebornDraft.drafted?(entry.species, entry.form))
    end

    def form_of(species, time)
      data = $cache.pkmn[species]
      code = data && data.formInit
      return 0 if code.nil? || (code.respond_to?(:empty?) && code.empty?)
      code = eval(code) if code.is_a?(String)
      return 0 unless code.respond_to?(:call)
      form = FormClock.new(time).instance_exec(&code)
      form.is_a?(Integer) && data.hasForm?(form) ? form : 0
    rescue StandardError, ScriptError   # one species' broken form code must not close the screen
      0
    end

    def at_hour(now, hour)
      Time.local(now.year, now.month, now.day, hour)
    end

    # Hours as clock spans, joined across midnight: [0..5, 20..23] reads "20:00-6:00".
    def spans(hours)
      runs = hours.slice_when { |a, b| b != a + 1 }.to_a
      runs.unshift(runs.pop + runs.shift) if runs.size > 1 && runs.first.first == 0 && runs.last.last == 23
      runs.map { |run| format("%d:00-%d:00", run.first, (run.last + 1) % 24) }.join(", ")
    end
  end
end

# The screen: one page at a time, Left/Right to turn, Up/Down to scroll a long list, B back to the Pokégear.
class Scene_AreaEncounters
  COLUMNS = 6
  ROWS = 3
  CELL_W = 84
  CELL_H = 98
  GRID_X = 4
  GRID_Y = 66
  WHITE = Color.new(248, 248, 248)
  SHADOW = Color.new(40, 40, 40)
  GOLD = Color.new(248, 208, 80)
  MARK_AT = [42, 44]   # the draft mark in the icon's 64x64 frame: bottom right, where the connector puts it in the PC
  COUNTER_X = 396   # the background's own "BACK" badge fills the top right corner, so the page count sits left of it

  def initialize(return_index = 0)
    @return_index = return_index
  end

  def main
    RebornDraft.soon
    @pages = AreaEncounters.pages
    @page = @pages.index(&:now) || 0
    @row = 0
    @viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    @viewport.z = 99999
    @sprites = {}
    @sprites["background"] = IconSprite.new(0, 0, @viewport)
    @sprites["background"].setBitmap("Graphics/Pictures/Pokegear/pokegearbg")
    @sprites["text"] = BitmapSprite.new(Graphics.width, Graphics.height, @viewport)
    refresh
    Graphics.transition
    loop do
      Graphics.update
      Input.update
      update
      break if $scene != self
    end
    Graphics.freeze
    pbDisposeSpriteHash(@sprites)
    @viewport.dispose
  end

  def update
    pbUpdateSpriteHash(@sprites)
    if Input.trigger?(Input::B)
      pbPlayCancelSE()
      $scene = Scene_Pokegear.new(@return_index)
    elsif Input.repeat?(Input::RIGHT) && @pages.size > 1
      turn(1)
    elsif Input.repeat?(Input::LEFT) && @pages.size > 1
      turn(-1)
    elsif Input.repeat?(Input::DOWN) && @row < last_row
      scroll(1)
    elsif Input.repeat?(Input::UP) && @row > 0
      scroll(-1)
    end
  end

  private

  def turn(by)
    pbPlayCursorSE()
    @page = (@page + by) % @pages.size
    @row = 0
    refresh
  end

  def scroll(by)
    pbPlayCursorSE()
    @row += by
    refresh
  end

  def last_row
    page = @pages[@page]
    page ? [(page.entries.size + COLUMNS - 1) / COLUMNS - ROWS, 0].max : 0
  end

  def refresh
    bitmap = @sprites["text"].bitmap
    bitmap.clear
    pbSetSystemFont(bitmap)
    text = [[_INTL("{1}", $game_map.name), 12, 6, 0, WHITE, SHADOW]]
    page = @pages[@page]
    unless page
      text << [_INTL("No wild Pokémon here."), Graphics.width / 2, Graphics.height / 2 - 16, 2, WHITE, SHADOW]
      return pbDrawTextPositions(bitmap, text)
    end
    text << [_INTL("< {1}/{2} >", @page + 1, @pages.size), COUNTER_X, 6, 1, WHITE, SHADOW] if @pages.size > 1
    text << [_INTL(page.title), 12, 36, 0, page.now ? GOLD : WHITE, SHADOW]
    pbDrawTextPositions(bitmap, text)
    pbSetSmallFont(bitmap)
    small = []
    small << [_INTL(page.note), Graphics.width - 12, 42, 1, WHITE, SHADOW] if page.note
    page.entries.drop(@row * COLUMNS).first(COLUMNS * ROWS).each_with_index do |entry, i|
      x = GRID_X + (i % COLUMNS) * CELL_W
      y = GRID_Y + (i / COLUMNS) * CELL_H
      draw_icon(bitmap, entry, x + (CELL_W - 64) / 2, y)
      middle = x + CELL_W / 2
      levels = entry.min == entry.max ? _INTL("Lv. {1}", entry.min) : _INTL("Lv. {1}-{2}", entry.min, entry.max)
      small << [getMonName(entry.species, entry.form), middle, y + 56, 2, WHITE, SHADOW]
      small << [levels, middle, y + 72, 2, WHITE, SHADOW]
      shown = tally(entry)
      small << [shown, middle, y + 86, 2, GOLD, SHADOW] if shown
    end
    small << [_INTL("More below"), Graphics.width / 2, Graphics.height - 18, 2, GOLD, SHADOW] if @row < last_row
    pbDrawTextPositions(bitmap, small)
  end

  # A table entry's chance, or how many of a static Pokémon stand on screen when it's more than one.
  def tally(entry)
    return (_INTL("x{1}", entry.count) if entry.count > 1) unless entry.chance
    entry.chance < 1 ? _INTL("<1%") : _INTL("{1}%", entry.chance.round)
  end

  def draw_icon(bitmap, entry, x, y)
    icon = pbIconBitmap(entry.species, entry.form)
    bitmap.blt(x, y, icon, Rect.new(0, 0, 64, 64))
    icon.dispose
    mark = AreaEncounters.draft_mark(entry)
    pbDrawImagePositions(bitmap, [[mark, x + MARK_AT[0], y + MARK_AT[1], 0, 0, -1, -1]]) if mark
  end
end

RebornSettings.add(:encounters, "Area Encounters", "An Encounters button in the Pokégear: the wild Pokémon around you.")
RebornSettings.add(:encounter_statics, "Static Pokémon", "The Encounters page for one-off Pokémon standing on screen.")
RebornPokegear.add(:encounters, AreaEncounters::LABEL,
                   shown: -> { RebornSettings.on?(:encounters) }, open: ->(index) { $scene = Scene_AreaEncounters.new(index) })
