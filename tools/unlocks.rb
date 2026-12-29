# Builds patch/Data/badge_unlocks.rb, the lists the Guide screen shows: ruby tools/unlocks.rb "<Reborn folder>"
#
# When a thing opens up comes from the community guide sheets in data/unlocks/ (data/unlocks/README.md says which);
# what it is and where comes from the game folder, with AllGen installed: its item and move data (patch/Mods/PBS first)
# and its map events (patch/Data first). The game checks the sheets and adds what they miss:
#  - every TM's number must teach the move the sheet names, and every sheet tutor must teach in some map's event;
#  - the move tutors are the game's own: one per map event that teaches, named, priced and timed by the walkthrough,
#    never before its map opens (the sheets' tutor sections run early);
#  - TMs the game hands out that no sheet lists are added, placed by the map that gives them;
#  - the in-game trades are the map events that call pbStartTrade, with their map and event ids for the arrow;
#  - items are listed at every place the walkthrough finds, gives or sells them; the AllGen guide's items it lacks,
#    with evolution items and Mega Stones, by the first map that gives or sells them;
#  - the Department Store floors' stock and the mining spots are read from the maps;
#  - every entry the Guide's arrow can lead to carries the map events that stand for it (`spots`).
# A map is placed by its name (or the area it sits in) in the location sheets; data/unlocks/places.csv places the ones
# the sheets don't name. Problems are printed; a contradiction (a TM teaching another move, a tutor or name the game
# doesn't have) fails the build, so the shipped lists never disagree with the game.
require 'csv'
require 'fileutils'
require 'json'

module Unlocks
  ROOT = File.expand_path('..', __dir__)
  DATA = File.join(ROOT, 'data/unlocks')
  OUT = File.join(ROOT, 'patch/Data/badge_unlocks.rb')

  # The badge-givers in order: a sheet's "Before Gym" names the next one, so its badge count is that one's place here.
  LEADERS = %w[Julia Florinia Shelly Shade Aya Serra Noel Radomus Luna Samson Charlotte Terra Ciel Adrienn Titania
               Amaria Hardy Saphira].freeze
  BADGES = %w[Volt Canopy Cocoon Omen Blight Rime Standard Millenium Eclipse Strike Cinder Gravity Suspension Amaranth
              Alloy Torrent Geode Treasure].freeze   # LEADERS' badges, in the same order
  # Corey and Kiki give no badge, so their sections share a count with the leader after them, who says so.
  AFTER = { 'corey' => [2, nil], 'shelly' => [2, 'after Corey'], 'kiki' => [4, nil], 'aya' => [4, 'after Kiki'] }.freeze
  FLOOR_NAME = '(?:B?\d+F|Penthouse|Basement|Rooftop|Roof)'
  FLOOR = /\s+#{FLOOR_NAME}\z/i

  # `spots`: [map id, event id] of each event the entry stands for (one thing can be got in several places), or [].
  Entry = Struct.new(:badges, :kind, :key, :place, :note, :extra, :after, :spots)

  module_function

  # "005 - Shade" -> [3, nil]; "007 - Aya" -> [4, "after Kiki"]; post-game tiers -> [18, "post-game"]; nil to skip.
  def section(text)
    name = text.to_s.sub(/\A\s*\d+\s*-\s*/, '').strip.downcase
    return nil if name.empty? || name.match?(%r{\An/a\z|eeveelutions})
    return [0, nil] if name == 'starters'
    return [18, nil] if name.start_with?('elite')
    return [18, 'post-game'] if name.match?(/post[ -]?game|\Aend\z/)
    return AFTER[name] if AFTER.key?(name)
    at = LEADERS.index { |l| l.downcase == name }
    at && [at, nil]
  end

  def norm(text)
    text.to_s.dup.force_encoding('utf-8').scrub.unicode_normalize(:nfkd).downcase.gsub(/[^a-z0-9]/, '')
  end

  def rows(file)
    CSV.read(File.join(DATA, file), headers: true, encoding: 'bom|utf-8').map(&:to_h)
  end

  # The walkthrough's prices: a number is money; "3 Red Shards" or "24 BP" stays as written.
  def price(value)
    value.is_a?(Integer) ? "$#{value}" : value
  end

  def blank(text)
    text.nil? || text.strip.empty? ? nil : text.strip
  end

  # The game folder's data, AllGen's copies first.
  class Game
    attr_reader :items, :moves, :maps, :setters

    def initialize(dir)
      @dir = dir
      @items = hash_file('itemtext.rb', :ITEMHASH)
      @moves = hash_file('movetext.rb', :MOVEHASH)
      @aliases = Unlocks.rows('names.csv').to_h { |row| [Unlocks.norm(row['Sheet']), row['Game'].strip.to_sym] }
      @move_by_name = by_name(@moves)
      @item_by_name = by_name(@items)
      load_maps
    end

    # Every move a sheet's name can mean (Hidden Power is one move per type; AllGen keeps dummy copies), the names.csv
    # spelling first.
    def moves_named(name)
      key = @aliases[Unlocks.norm(name)]
      return [key] if key && @moves.key?(key)
      @move_by_name[Unlocks.norm(name)] || []
    end

    def move(name)
      moves_named(name).first
    end

    def item(name)
      key = @aliases[Unlocks.norm(name)]
      return key if key && @items.key?(key)
      by_name = @item_by_name[Unlocks.norm(name)]&.first
      return by_name if by_name || !name.to_s.end_with?('s')
      item(name.to_s.chomp('s'))   # the walkthrough's "Ability Capsules"
    end

    # A TM sheet's number is the name the game shows: "57" is the item named TM57, "X3" the one named TMX3 (Reborn's
    # HMs). Reborn reuses some numbers' keys for its HMs, so the key alone can't be trusted.
    def tm(number)
      item(number.start_with?('X') ? "TM#{number}" : "TM#{number.rjust(2, '0')}")
    end

    def map_name(id)
      @infos[id]&.name.to_s.dup.force_encoding('utf-8')   # Marshal hands RPG Maker's strings back as bytes
    end

    def region?(id)
      @infos[id] && @infos[id].parent_id.to_i == 0 && @infos.any? { |_, info| info.parent_id == id }
    end

    # The map's name, then each area it sits in.
    def names_up(id)
      names = []
      seen = {}
      while id && id > 0 && !seen[id] && @infos[id]
        seen[id] = true
        names << map_name(id)
        id = @infos[id].parent_id
      end
      names
    end

    # The game's own name for a switch or variable (RPG Maker's System data), or nil.
    def flag_name(kind, id)
      names = kind == :switch ? @system.switches : @system.variables
      names && names[id] ? names[id].dup.force_encoding('utf-8') : nil
    end

    # Every value a page condition or Conditional Branch tests a variable for, and every switch some page turns off.
    def tested(var) = (@tested ||= Hash.new { |h, k| h[k] = [] })[var]
    def turned_off = (@turned_off ||= Hash.new { |h, k| h[k] = [] })
    # Each event's pages as [variable condition or nil, whether a switch or self switch condition is there too].
    def pages = (@pages ||= {})

    # The names of every map under this one.
    def names_under(id)
      @infos.select { |_, info| info.parent_id == id }.flat_map { |child, _| [map_name(child)] + names_under(child) }
    end

    # What an event takes from the player, as [:money, sum] (Change Gold, decrease by a number) or [item, how many]
    # (pbDeleteItem), from the pages that can run: a page with no conditions hides every page before it.
    def costs(map, event) = @costs[[map, event]] || []

    private

    def by_name(hash)
      found = Hash.new { |h, k| h[k] = [] }
      hash.each { |sym, d| found[Unlocks.norm(d[:name])] << sym }
      found.each_value { |syms| syms.sort_by! { |s| s.to_s.include?('DUMMY') ? 1 : 0 } }
      found
    end

    def file(*parts)
      patched = File.join(@dir, 'patch', *parts)
      File.exist?(patched) ? patched : File.join(@dir, *parts)
    end

    def hash_file(name, const)
      path = [File.join(@dir, 'patch/Mods/PBS', name), File.join(@dir, 'Scripts/Reborn', name)].find { |p| File.exist?(p) }
      raise "no #{name} in #{@dir}" unless path
      box = Module.new
      verbose = $VERBOSE
      $VERBOSE = nil   # the game's files repeat a few keys
      box.module_eval(File.read(path, encoding: 'utf-8'), path)
      box.const_get(const)
    ensure
      $VERBOSE = verbose
    end

    # Each map's events as [event id, scripts]: the Script command with its continuation lines, and script conditions.
    # Every page that turns a switch on or sets a variable to a number is kept too, for the story's steps.
    def load_maps
      RxStubs.define
      @infos = Marshal.load(File.binread(file('Data', 'MapInfos.rxdata')))
      @system = Marshal.load(File.binread(file('Data', 'System.rxdata')))
      @maps = {}
      @setters = []
      @costs = {}
      @infos.each_key do |id|
        path = file('Data', format('Map%03d.rxdata', id))
        next unless File.exist?(path)
        events = Marshal.load(File.binread(path)).events || {}
        @maps[id] = events.map { |eid, ev| [eid, scripts(ev), ev.x, ev.y] }
        events.each { |eid, ev| read_setters(id, eid, ev) }
        events.each do |eid, ev|
          found = costs_of(ev)
          @costs[[id, eid]] = found unless found.empty?
        end
      end
    end

    def costs_of(event)
      pages = event.pages || []
      last = pages.rindex { |page| unconditional?(page.condition) } || 0
      commands = pages.drop(last).flat_map { |page| page.list || [] }
      money = commands.filter_map { |c| [:money, c.parameters[2]] if c.code == 125 && c.parameters[0] == 1 && c.parameters[1] == 0 }
      code = commands.filter_map { |c| c.parameters[0].to_s if [355, 655].include?(c.code) }.join("\n")
      items = code.scan(/pbDeleteItem\(\s*:(\w+)\s*(?:,\s*(\d+))?\)/).map { |key, n| [key.to_sym, (n || 1).to_i] }
      (money + items).uniq.sort_by { |key, n| [key == :money ? 0 : 1, key.to_s, n] }
    end

    def unconditional?(c)
      c.nil? || !(c.switch1_valid || c.switch2_valid || c.variable_valid || c.self_switch_valid)
    end

    # A page that moves a switch or variable on: turns a switch on (Control Switches), or sets a variable to a number or
    # adds a number to it (Control Variables, Set or Add, Constant). `range` is the values of that variable it runs at,
    # as far as the page's condition and the Conditional Branches around it say ([low, high or nil], nil when they say
    # nothing); `gates` the switches the page needs.
    Setter = Struct.new(:kind, :id, :value, :map, :event, :trigger, :hidden, :person, :speaker, :needs, :adds, :range,
                        :gates, :page)

    def read_setters(map, eid, event)
      pages[[map, eid]] = (event.pages || []).map do |page|
        c = page.condition
        [c.variable_valid ? [c.variable_id, c.variable_value] : nil, c.switch1_valid || c.switch2_valid || c.self_switch_valid]
      end
      (event.pages || []).each_with_index do |page, index|
        cond = page.condition
        needs = cond.variable_valid ? [cond.variable_id, cond.variable_value] : nil
        tested(needs[0]) << needs[1] if needs
        branches = []
        found = []
        (page.list || []).each do |command|
          branches.pop while branches.any? && branches.last[0] >= command.indent
          first, last, how, *rest = command.parameters
          case command.code
          when 111 then branches << [command.indent, branch(command.parameters)]
          when 411 then branches << [command.indent, nil]
          when 121
            (first..last).each { |sw| how == 0 ? found << [:switch, sw, 1, false, nil] : turned_off[sw] << map }
          when 122
            next unless rest[0] == 0 && how <= 1
            (first..last).each do |var|
              found << [:variable, var, rest[1], how == 1, value_range(var, needs, branches)]
            end
          end
        end
        next if found.empty?
        graphic = page.graphic
        hidden = graphic.character_name.to_s.empty? && graphic.tile_id.to_i.zero?
        person = graphic.character_name.to_s.start_with?('trchar')   # Reborn's people; the rest are things
        gates = [cond.switch1_valid && cond.switch1_id, cond.switch2_valid && cond.switch2_id].select { |g| g }
        found.uniq.each do |kind, id, value, adds, range|
          @setters << Setter.new(kind, id, value, map, eid, page.trigger, hidden, person, speaker(page.list), needs,
                                 adds, range, gates, index)
        end
      end
    end

    # A Conditional Branch on a variable against a number, as [variable, low, high or nil]; nil for any other.
    def branch(params)
      kind, var, against, value, op = params
      return nil unless kind == 1 && against == 0
      tested(var) << (op == 3 ? value + 1 : value) if [0, 1, 3].include?(op)
      case op
      when 0 then [var, value, value]
      when 1 then [var, value, nil]
      when 2 then [var, 0, value]
      when 3 then [var, value + 1, nil]
      when 4 then [var, 0, value - 1]
      end
    end

    def value_range(var, needs, branches)
      known = branches.filter_map { |_, b| b && b[0] == var ? b.drop(1) : nil }
      known << [needs[1], nil] if needs && needs[0] == var
      return nil if known.empty?
      [known.map(&:first).max, known.map(&:last).compact.min]
    end

    # Who speaks first on the page: Reborn's lines start "CAIN: ...". Nil for none, "???" or the player.
    def speaker(list)
      list.each do |command|
        next unless command.code == 101
        name = command.parameters[0].to_s.dup.force_encoding('utf-8')[/\A([A-Z][A-Z.' -]*[A-Z]):/, 1]
        return name.split(' ').map(&:capitalize).join(' ') if name
      end
      nil
    end

    def scripts(event)
      (event.pages || []).flat_map do |page|
        found = []
        (page.list || []).each do |command|
          case command.code
          when 355 then found << command.parameters[0].to_s.dup
          when 655 then found.last << "\n" << command.parameters[0].to_s if found.last
          when 111 then found << command.parameters[1].to_s if command.parameters[0] == 12
          end
        end
        found
      end
    end
  end

  # Just enough of RPG Maker XP's classes for Marshal to read the map files.
  module RxStubs
    class Plain
      def self._load(_) = new
      def method_missing(name, *args) = name.to_s.end_with?('=') ? nil : instance_variable_get(:"@#{name}")
      def respond_to_missing?(*) = true
    end

    def self.define
      Object.const_set(:RPG, Module.new) unless Object.const_defined?(:RPG)
      %w[RPG::MapInfo RPG::Map RPG::Map::Encounter RPG::Event RPG::Event::Page RPG::Event::Page::Condition
         RPG::Event::Page::Graphic RPG::EventCommand RPG::MoveRoute RPG::MoveCommand RPG::AudioFile RPG::System
         RPG::System::Words RPG::System::TestBattler Table Color Tone].each do |path|
        path.split('::').inject(Object) do |owner, part|
          owner.const_defined?(part, false) ? owner.const_get(part, false) : owner.const_set(part, Class.new(Plain))
        end
      end
    end
  end

  # BIGJRA's Reborn walkthrough (src/_raw/reborn of github.com/BIGJRA/bigjra.github.io), read in play order: what the
  # player is handed, finds or can buy, with the heading it's under and the badges they have by then. The next badge
  # counts from the first line (not a heading) that names it, which is where the guide hands it over, so the reward on
  # that line counts it too. The post-game episodes count as 18 badges, post-game.
  class Walkthrough
    Find = Struct.new(:badges, :after, :place, :text)
    Stall = Struct.new(:badges, :after, :place, :label, :goods)   # goods: [name, price or nil]

    attr_reader :finds, :shops, :tutors, :license, :episodes

    def initialize(dir)
      root = File.expand_path('../../..', dir)   # src/_raw/reborn of the checkout
      license = File.join(root, 'LICENSE')
      raise "no LICENSE at the walkthrough checkout's root (#{root}): its notice goes in the built file" unless File.exist?(license)
      @license = File.read(license, encoding: 'utf-8')
      @finds = []
      @shops = []
      @tutors = []
      @episodes = {}   # main episode number -> [its title, its headings in order]
      files = (1..19).map { |n| format('main_ep_%02d.md', n) } + (1..9).map { |n| format('post_ep_%02d.md', n) }
      missing = files.reject { |f| File.exist?(File.join(dir, f)) }
      raise "not BIGJRA's walkthrough folder (no #{missing.first}): #{dir}" unless missing.empty?
      badges = 0
      files.each do |name|
        post = name.start_with?('post')
        episode = (@episodes[name[/\d+/].to_i] = [nil, []]) unless post
        place = nil
        File.foreach(File.join(dir, name), encoding: 'utf-8') do |line|
          if (heading = line[/\A#+\s+(.+?)\s*\z/, 1])
            place = heading
            if episode && line.start_with?('# ')
              episode[0] ||= heading
            elsif episode
              episode[1] << heading
            end
            next
          end
          badges += 1 if badges < BADGES.size && line.include?("#{BADGES[badges]} Badge")
          read(line, *(post ? [18, 'post-game'] : [badges, nil]), place)
        end
      end
      raise "the walkthrough hands over #{badges} of #{BADGES.size} badges" unless badges == BADGES.size
    end

    private

    def read(line, badges, after, place)
      if (shop = line[/\A!shop\((.*)\)\s*\z/, 1])
        label, goods = JSON.parse("[#{shop}]")
        @shops << Stall.new(badges, after, place, label, goods.map { |g| g.is_a?(Array) ? g : [g, nil] })
      elsif (tutor = line[/\A!tutor\((.*)\)\s*\z/, 1])
        label, moves = JSON.parse("[#{tutor}]")
        @tutors << Stall.new(badges, after, place, label, moves)
      elsif !line.start_with?('!')
        line.scan(/(?<![*\w])\*([^*\s][^*]*?)\*(?![*\w])/) { @finds << Find.new(badges, after, place, $1.strip) }
      end
    end
  end

  class Builder
    attr_reader :entries, :quests, :problems, :notes

    def initialize(game, walk)
      @game = game
      @walk = walk
      @entries = []
      @problems = []   # contradictions: the build fails
      @notes = []      # what the game added or couldn't place
      @unplaced = {}   # maps with something to list that no sheet places
      @where = place_table
      # A guide's spelling -> the right one(s): "-" leaves a sheet's non-place out, "A; B" is two places.
      @spelling = Unlocks.rows('place_names.csv').to_h do |row|
        [Unlocks.norm(row['Guide']), row['Game'].strip == '-' ? [] : row['Game'].split(';').map(&:strip)]
      end
      @fixed = Unlocks.rows('item_places.csv').to_h do |row|
        key = @game.item(row['Item'])
        sec = Unlocks.section(row['Before Gym'])
        @problems << "item_places.csv: #{row['Item']}: the game has no such #{key ? 'section' : 'item'}" unless key && sec
        [key, sec]
      end
      @sticker = Unlocks.rows('e19_stickers.csv').to_h do |row|
        [Unlocks.norm(row['Floor']), Unlocks.section(row['Before Gym'])]
      end
    end

    def build
      areas
      tms
      tutors
      trades
      services
      items
      shops
      floors
      mining
      locate
      one_spelling
      @quests = [['Main story', story, false]] + side_quests
      @entries.sort_by! { |e| [e.badges, KINDS.index(e.kind), e.after.to_s, e.place.to_s, e.key.to_s] }
      self
    end

    KINDS = %i[area tm tutor trade service item shop floor mining].freeze

    private

    def add(badges, kind, key, where, *rest)
      (@entries << Entry.new(badges, kind, key, kind == :area ? where : place(where), *rest)).last
    end

    # Each place spelt one way across every list, so reading and search don't split it ("Onyx Trainer's School" and
    # "Onyx Trainers' School"): a second spelling fails the build, to be mended in place_names.csv.
    def one_spelling
      names = @entries.flat_map { |e| [e.place, (e.key if %i[area mining shop].include?(e.kind))] }.compact
      names.uniq.group_by { |n| Unlocks.norm(n) }.each_value do |spellings|
        @problems << "places spelt more than one way (add to place_names.csv): #{spellings.join(' / ')}" if spellings.size > 1
      end
    end

    # Location name -> [badges, after]: the first section any location sheet lists it in, then places.csv.
    def place_table
      table = {}
      Unlocks.rows('locations.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        key = Unlocks.norm(row['Location'])
        table[key] = sec if sec && (table[key].nil? || (sec <=> table[key]) == -1)
      end
      @floors = {}
      Unlocks.rows('places.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        @problems << "places.csv: #{row['Map']}: no section #{row['Before Gym']}" unless sec
        (row['Under'].to_s.strip == 'yes' ? @floors : table)[Unlocks.norm(row['Map'])] = sec
      end
      table
    end

    # The map's [badges, after]: from its name without a floor, or the area it sits in, but never before a region it
    # sits under opens (Neo Reborn City's maps share the old city's names, and open after Adrienn).
    def map_section(id)
      names = @game.names_up(id)
      own = names.lazy.flat_map { |name| [name, name.sub(FLOOR, '')] }.map { |n| @where[Unlocks.norm(n)] }.find(&:itself)
      floor = names.filter_map { |name| @floors[Unlocks.norm(name)] }.max
      return floor if own.nil? && floor
      own && floor && (floor <=> own) == 1 ? floor : own
    end

    # Maps a player can be on: not marked removed or unused, and not a region's root, which only holds the maps under it
    # (Reborn's "Reborn" root also keeps spare copies of events).
    def live_maps
      @live ||= @game.maps.reject do |id, _|
        @game.map_name(id).match?(/removed|unused|test/i) || @game.region?(id)
      end
    end

    # [badges, after, map id] of the first placed map whose scripts match, or nil. Unplaced maps are noted.
    def first_map(pattern)
      found = live_maps.filter_map do |id, events|
        next unless events.any? { |_, scripts| scripts.any? { |s| s.match?(pattern) } }
        sec = map_section(id)
        @unplaced[id] = true unless sec
        sec && [*sec, id]
      end
      found.min_by { |b, after, id| [b, after.to_s, id] }
    end

    # The location sheets' cells as the game's map names: a cell can hold several places ("Citrine Mountain 1F, 3F",
    # "Upper Route 4, Agate City"), the renovated city's maps are "X Renovated" or "Neo X", the New World's and Glitch
    # City's are "New World - X", and place_names.csv mends the rest. A name that still isn't a map fails the build.
    def areas
      firsts = {}
      Unlocks.rows('locations.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        next unless sec
        cell_places(row['Location']).each do |name|
          key = Unlocks.norm(name)
          firsts[key] = [name, sec] if firsts[key].nil? || (sec <=> firsts[key][1]) == -1
        end
      end
      firsts.each_value { |name, (badges, after)| add(badges, :area, name, nil, nil, nil, after) }
    end

    # A location cell's places, as the game names them.
    def cell_places(cell)
      cell.split(/\s*,\s*/).flat_map do |part|
        next [] if part.match?(/\A#{FLOOR_NAME}\z/i)   # "1F, 3F": the floors of the place before
        area_names(part.strip.sub(FLOOR, ''))
      end
    end

    def area_names(cell)
      fixed = @spelling[Unlocks.norm(cell)]
      return fixed.flat_map { |name| area_names(name) } if fixed
      name = map_spelling(cell)
      @problems << "locations.csv: #{cell} is no map in the game: add it to place_names.csv" unless name
      name ? [name] : []
    end

    # A place as the lists spell it: the game's map name ("X (renovated)", "New World: X" for the rebuilt city's and the
    # New World's maps), or nil when it's none.
    def map_spelling(name)
      if (base = name[/\A(.+?) Renovated\z/, 1] || name[/\ANeo (.+)\z/, 1]) && map_named(base)
        return "#{map_named(base)} (renovated)"
      end
      if (region, part = name.match(/\A(New World|Glitch City) - (.+)\z/)&.captures) && region_parts(region)[Unlocks.norm(part)]
        return "#{map_named(region)}: #{region_parts(region)[Unlocks.norm(part)]}"
      end
      map_named(name)
    end

    # The places of a region's maps, by norm. A New World map hangs under the place it's reached from: its parent, or
    # for the train the place above that (Grandview Station > Q81RK7 > New World), never the city or region higher up.
    # Glitch City's places are the maps under it.
    REGION_UP = { 'New World' => 2, 'Glitch City' => 0 }.freeze

    def region_parts(region)
      (@region_parts ||= {})[region] ||= begin
        ids = @game.maps.keys.select { |id| @game.map_name(id).start_with?(region) }
        names = ids.flat_map do |id|
          up = @game.names_up(id).drop(1).reject { |n| n.start_with?(region) }.first(REGION_UP[region])
          up + @game.names_under(id).reject { |n| n.start_with?(region) }
        end
        names.map { |n| n.sub(FLOOR, '') }.to_h { |n| [Unlocks.norm(n), n] }
      end
    end

    # The game's own spelling of a map name, floors aside, or nil.
    def map_named(name)
      @map_names ||= @game.maps.keys.each_with_object({}) do |id, names|
        plain = @game.map_name(id).sub(FLOOR, '')
        names[Unlocks.norm(plain)] ||= plain
      end
      @map_names[Unlocks.norm(name)]
    end

    # A guide's place name with place_names.csv's spelling (one place only; for labels, not areas).
    def place(text)
      return nil unless text
      fixed = @spelling[Unlocks.norm(text)]
      text = fixed.first if fixed && fixed.size == 1
      map_spelling(text) || text
    end

    def tms
      listed = {}
      [['e19_tms.csv', 'TM', 'Location', 'Notes', 'Before Gym'],
       ['allgen_tms.csv', 'Tm/TR', 'Location (mainly Vendors)', nil, 'Before Badge']].each do |file, num, loc, note, sec|
        Unlocks.rows(file).each do |row|
          key = @game.tm(row[num].to_s.strip)
          move = @game.move(row['Move'])
          section = Unlocks.section(row[sec])
          if key.nil? || move.nil? || section.nil?
            @problems << "#{file}: TM #{row[num]} #{row['Move']}: the game has no such #{key ? (move ? 'section' : 'move') : 'TM'}"
            next
          end
          taught = @game.items[key][:tm]
          unless @game.moves_named(row['Move']).include?(taught)
            @problems << "#{file}: TM #{row[num]} teaches #{taught} in the game, not #{row['Move']}"
          end
          listed[key] = true
          add(section[0], :tm, key, Unlocks.blank(row[loc]), note && Unlocks.blank(row[note]), nil, section[1])
        end
      end
      @walk.finds.each do |find|
        number, move = find.text.match(/\ATM(X?\d+)\s+(.+)\z/)&.captures
        key = number && @game.tm(number)
        next unless key && !listed[key]
        taught = @game.items[key][:tm]
        unless @game.moves_named(move).include?(taught)
          @notes << "walkthrough: TM#{number} teaches #{taught} in the game, not #{move}: left out"
          next
        end
        listed[key] = true
        add(find.badges, :tm, key, find.place, nil, nil, find.after)
      end
      @game.items.each do |key, data|
        next unless data[:tm] && !listed[key]
        hit = first_map(/\(\s*:#{key}\b/)
        next unless hit
        @notes << "TM added from the game: #{key} (#{data[:tm]}) on #{@game.map_name(hit[2])}"
        add(hit[0], :tm, key, @game.map_name(hit[2]), nil, nil, hit[1])
      end
    end

    # One line per move tutor in the game: each map event that teaches is a tutor, with every move it teaches. The
    # walkthrough names it, prices its moves and says when the story gets there; it shows under the latest badge its map,
    # the walkthrough or a sheet gives. The sheets also check (each move they list must be taught somewhere) and price
    # what the walkthrough doesn't. Their tutor sections can run early (Apophyll Academy's before Shade, though Apophyll opens after the Omen Badge), and a
    # move taught by two tutors (the Pledges at Lapis Ward and Agate Circus) is two lines.
    def tutors
      events = []
      live_maps.each do |id, list|
        list.each do |eid, scripts|
          moves = scripts.flat_map { |s| s.scan(/pbMoveTutorChoose\(\s*:(\w+)/).flatten }.uniq.map(&:to_sym)
          events << [id, moves, eid] unless moves.empty?
        end
      end
      taught = events.flat_map { |id, moves, _| moves.map { |m| [m, id] } }.group_by(&:first)
      sheet = sheet_tutors(taught)
      stalls = @walk.tutors.map { |stall| [stall, stall_moves(stall, taught)] }
      labels = Hash.new(0)
      order = events.sort_by { |id, moves, _| [*(map_section(id) || [99]).then { |b, a| [b, a.to_s] }, id, moves.first.to_s] }
      order.each do |id, moves, eid|
        sec = map_section(id)
        unless sec
          @notes << "tutor on an unplaced map: #{moves.join(', ')} (#{@game.map_name(id)})"
          next
        end
        stall = best_stall(stalls, id, moves)
        stalls.reject! { |s, _| s.equal?(stall) }
        where = tutor_place(id, moves.filter_map { |m| sheet[[m, id]]&.at(1) }.uniq)
        label = stall ? stall.label : "#{where} Move Tutor"
        labels[label] += 1
        label = "#{label} #{labels[label]}" if labels[label] > 1   # two the walkthrough doesn't name on one map
        times = [sec, stall && [stall.badges, stall.after], *moves.map { |m| sheet[[m, id]]&.at(2) }].compact
        badges, after = times.max_by { |b, a| [b, a.to_s] }   # the latest any source says
        prices = stall ? stall.goods.to_h { |name, price| [@game.moves_named(name).find { |m| moves.include?(m) }, price] } : {}
        @notes << "tutor added from the game: #{moves.join(', ')} on #{where}" unless stall
        moves.each do |move|
          price = prices[move] ? Unlocks.price(prices[move]) : sheet[[move, id]]&.first
          add(badges, :tutor, move, label, price, where, after, [[id, eid]])
        end
      end
      stalls.each { |stall, _| @notes << "walkthrough tutor no map event matches: #{stall.label}" }
    end

    # The sheets' tutor rows: each move must be taught by some map event. [cost, place, section] by [move, map id] of
    # the event on the map the row names, or the only one teaching it (the latest section if two rows name it).
    def sheet_tutors(taught)
      found = {}
      [['e19_tutors.csv', 'Move', 'Location', 'Cost', 'Before Gym'],
       ['allgen_tutors.csv', 'Tutor Move', 'Location', nil, 'Before Badge']].each do |file, col, loc, cost, sec|
        Unlocks.rows(file).each do |row|
          named = @game.moves_named(row[col])
          move = named.find { |m| taught.key?(m) } || named.first
          section = Unlocks.section(row[sec])
          if move.nil? || section.nil?
            @problems << "#{file}: #{row[col]}: the game has no such #{move ? 'section' : 'move'}"
            next
          end
          ids = (taught[move] || []).map(&:last).uniq
          if ids.empty?
            @problems << "#{file}: no map event teaches #{row[col]} (#{move})"
            next
          end
          at = place(Unlocks.blank(row[loc]))
          id = ids.find { |i| at && Unlocks.norm(at).start_with?(Unlocks.norm(map_label(i))) } || (ids.first if ids.size == 1)
          next unless id
          price, place, was = found[[move, id]]
          latest = was && ([was[0], was[1].to_s] <=> [section[0], section[1].to_s]) == 1 ? was : section
          found[[move, id]] = [price || (cost && Unlocks.blank(row[cost])), place || at, latest]
        end
      end
      found
    end

    # Where a tutor stands: the map, unless the sheets name it one way that says more ("Agate Circus (Striker)") or the
    # map is no place the guides know ("2R400 Scrap" is Tourmaline Scrapyard).
    def tutor_place(id, named)
      map = map_label(id)
      return map unless named.size == 1
      base = Unlocks.norm(@game.map_name(id).sub(FLOOR, ''))
      sheet = Unlocks.norm(named.first)
      sheet.start_with?(base) && sheet != base || @where[base].nil? ? named.first : map
    end

    def stall_moves(stall, taught)
      stall.goods.filter_map { |name, _| @game.moves_named(name).find { |m| taught.key?(m) } }
    end

    # The walkthrough's tutor for a map event: more than half of each one's moves in common, the most first, then one
    # whose name holds the map's.
    def best_stall(stalls, id, moves)
      place = Unlocks.norm(@game.map_name(id).sub(FLOOR, ''))
      scored = stalls.filter_map do |stall, known|
        common = (known & moves).size
        [stall, common, Unlocks.norm(stall.label).include?(place) ? 1 : 0] if common * 2 > [known.size, moves.size].max
      end
      scored.max_by { |_, common, named| [common, named] }&.first
    end

    # A map as the lists spell it: "X (renovated)" in the rebuilt city, "New World: X" for the New World's.
    def map_label(id)
      names = @game.names_up(id).map { |n| n.sub(FLOOR, '') }
      region = REGION_UP.keys.find { |r| names.first.start_with?(r) }
      return "#{region}: #{names.drop(1).find { |n| !n.start_with?(region) }}" if region
      renovated = names.drop(1).any? { |n| @floors[Unlocks.norm(n)] }
      renovated ? "#{names.first} (renovated)" : names.first
    end

    # The main story, as the game tracks it: Episode 1 by switches, each later episode by its own variable
    # (data/unlocks/story.csv, in play order). Each is [kind, id, episode title, done value, steps, note], a step
    # [from value, what to do, place, walkthrough heading, spots, near]: it is the one to do from its value until the
    # next step's, and the tracker is done at its done value (a switch: once on).
    def story
      listed = []
      Unlocks.rows('story.csv').filter_map do |row|
        kind, id, fixed = flag_row('story.csv', row)
        next unless kind
        story_order(kind, id, listed)
        listed << id if kind == :switch
        found = tracker(kind, id, row['Episode'].to_i, fixed, row['Beyond'].to_s.strip == 'yes')
        note = Unlocks.blank(row['Note'])
        note = nil if found && at(found, row['At'], note)
        found && found << note
      end
    end

    # Side quests (data/unlocks/quests.csv), each [name, trackers, true] with trackers as the story's, built the same
    # way from the game's own variable for it: the Guide shows one only while it's under way. A Count quest is a tally
    # of one-off gifts instead, its tracker marked with a last `true`.
    def side_quests
      Unlocks.rows('quests.csv').group_by { |row| row['Quest'] }.filter_map do |name, rows|
        trackers = rows.filter_map do |row|
          kind, id, fixed = flag_row('quests.csv', row)
          next unless kind
          count = row['Count'].to_s.strip == 'yes'
          found = count ? tally(kind, id, fixed) : tracker(kind, id, nil, fixed, file: 'quests.csv')
          found && found << Unlocks.blank(row['Note'])
          count && found ? found << true : found
        end
        [name, trackers, true] unless trackers.empty?
      end
    end

    # A tracker row's [kind, id, done value or nil], or nil (a problem) when the game names that flag otherwise.
    def flag_row(file, row)
      kind = row['Kind'].strip.to_sym
      id = row['Id'].to_i
      name = @game.flag_name(kind, id)
      unless name == row['Name']
        @problems << "#{file}: #{kind} #{id} is #{name.inspect} in the game, not #{row['Name'].inspect}"
        return nil
      end
      [kind, id, row['Done'].to_s.strip.empty? ? nil : row['Done'].to_i]
    end

    # A tally (the Department Store stickers): every event that adds one, in one step whose arrow skips those that
    # have given theirs (the needle names the variable the giving command changes); done at the highest count the game
    # tests for.
    def tally(kind, id, fixed)
      adds = @game.setters.select { |s| s.kind == kind && s.id == id && s.adds && story_map?(s.map) && !@game.region?(s.map) }
      if adds.empty?
        @problems << "quests.csv: nothing in the game adds to #{kind} #{id}"
        return nil
      end
      done = fixed || @game.tested(id).max
      [kind, id, nil, done, [[0, 'Talk to whoever still has one to give.', nil, nil, spots(adds), false, needle(kind, id)]]]
    end

    # `At` ("357:2 357:37") puts a switch's step on other events, saying the note: where the player goes when what
    # turns it on is a scene they can't walk to (Episode 15 ends in a cutscene played on leaving the Big Top).
    def at(tracker, cell, note)
      spots = cell.to_s.split.map { |spot| spot.split(':').map(&:to_i) }
      return false if spots.empty?
      @problems << "story.csv: #{tracker[1]}: At needs a Note to say what to do there" unless note
      bad = spots.reject { |map, event| @game.maps[map]&.any? { |eid, _| eid == event } }
      @problems << "story.csv: #{tracker[1]}: no event #{bad.map { |s| s.join(':') }.join(', ')}" unless bad.empty?
      place = map_label(spots[0][0])
      tracker[4] = [[0, note, place, nil, spots, false]]
      true
    end

    # Maps the story can move on in: any not marked removed or unused. A region's root counts here (the post-game
    # starts on the New World's), though its spare events never list anything.
    def story_map?(id)
      @game.maps.key?(id) && !@game.map_name(id).match?(/removed|unused|test/i)
    end

    # A switch marks progress only if nothing turns it off again; a variable's first step must not wait on a switch
    # the list hasn't had yet (Episode 6 starts once the fifth badge's switch is on).
    def story_order(kind, id, listed)
      if kind == :switch
        off = @game.turned_off[id].select { |map| story_map?(map) }.uniq
        @problems << "story.csv: switch #{id} is turned off again on map #{off.join(', ')}" unless off.empty?
        return
      end
      sets = @game.setters.select { |s| s.kind == kind && s.id == id && !s.adds && story_map?(s.map) && s.value.positive? }
      first = sets.select { |s| s.value == sets.map(&:value).min }
      return unless first.any? && first.all? { |s| s.gates.any? } && first.none? { |s| (s.gates & listed).any? }
      @problems << "story.csv: variable #{id} starts only once switch #{first.flat_map(&:gates).uniq.join(' or ')} is on: list it before"
    end

    # `fixed`: the value that ends it when that isn't the highest the game sets (the Elite Four's 25; 999 marks a
    # rematch); with `beyond`, the game goes past it first and the steps go on above it (Episode 16's volunteer
    # errand runs at 50 and up before the battle sets 48).
    def tracker(kind, id, episode, fixed = nil, beyond = false, file: 'story.csv')
      all = @game.setters.select { |s| s.kind == kind && s.id == id && story_map?(s.map) }
      sets = all.reject { |s| s.adds || !s.value.positive? }
      adds = all.select(&:adds)
      title, headings = @walk.episodes[episode]
      if sets.empty?
        @problems << "#{file}: nothing in the game sets #{kind} #{id}"
        return nil
      end
      values = sets.map(&:value).uniq.sort
      top = adds_reach(id, values.max, adds)
      @problems << "#{file}: #{kind} #{id} never reaches its done value #{fixed}" if fixed && !values.include?(fixed)
      done = fixed || top
      steps = []
      (beyond ? (0..top) : (0...done)).each do |value|
        next if value == fixed
        upto = values.find { |v| v > value }
        found = sets.select { |s| s.value == upto }
        found = sets.reject { |s| s.value == value } if fixed && value > fixed   # past the end it may go back down
        live = found.select { |s| runs_at?(s, value) }
        # Else a count-up: Adds whose conditions cover the value, or past the last Set, Adds nothing places.
        live = adds.select { |s| s.range && runs_at?(s, value, adds) } if live.empty?
        live = adds.reject(&:range) if live.empty? && value >= values.max
        if live.empty?
          @notes << "story: #{kind} #{id} at #{value}: no page that moves it on runs there; showing the next one"
          live = found
        end
        step = story_step(live, headings || [])
        steps << [value, *step] unless steps.last && steps.last.drop(1) == step
      end
      [kind, id, title, done, steps]
    end

    # Where the last Set leaves a variable when Adds carry it on past there (the Yureyu power plant's monitors after
    # Episode 5's last Set, Episode 16's volunteers): as far as the game tests it, one value per such event.
    def adds_reach(id, top, adds)
      carry = adds.select { |s| s.range.nil? || s.range[0] >= top }.map { |s| [s.map, s.event] }.uniq.size
      reach = @game.tested(id).select { |t| t > top }.max
      carry.positive? && reach ? [reach, top + carry].min : top
    end

    # Whether a page runs at a value: within its range, where an open-ended Add range ends after one value per event
    # that shares its start (each runs once).
    def runs_at?(setter, value, adds = nil)
      return false if replaced?(setter, value)
      low, high = setter.range
      return true unless low
      if high.nil? && setter.adds && adds
        high = low + adds.select { |a| a.range == [low, nil] }.map { |a| [a.map, a.event] }.uniq.size - 1
      end
      value >= low && (high.nil? || value <= high)
    end

    # Whether a later page of the same event, on this variable alone, has taken over at this value (RPG Maker runs the
    # last page whose conditions hold).
    def replaced?(setter, value)
      later = (@game.pages[[setter.map, setter.event]] || []).drop(setter.page + 1)
      later.any? { |cond, other| !other && cond && cond[0] == setter.id && cond[1] <= value }
    end

    # What to do for the pages that move the story on: talk to whoever speaks first, search where nothing shows,
    # or go where the scene starts by itself. The most direct kind wins; every page of that kind is a spot.
    def story_step(setters, headings)
      rank = lambda do |s|
        next 0 if s.trigger.zero? && !s.hidden && s.speaker
        next 1 if s.trigger.zero?
        [1, 2].include?(s.trigger) ? 2 : 3
      end
      best = setters.min_by { |s| [rank.call(s), s.map, s.event] }
      # A count-up (Adds) needs every one of its events; otherwise the most direct kind of page will do.
      picks = setters.all?(&:adds) ? setters : setters.select { |s| rank.call(s) == rank.call(best) }
      place = map_label(best.map)
      place = @game.names_up(best.map).find { |n| n.match?(/[A-Za-z]/) } || place unless place.match?(/[A-Za-z]/)   # "???"
      place = @game.map_name(best.map) if place.end_with?(': ')   # a region's own map
      count_up = picks.all?(&:adds) && picks.map { |s| [s.map, s.event] }.uniq.size > 1
      names = picks.map(&:speaker).uniq
      spread = picks.map { |s| map_label(s.map) }.uniq.size > 1
      people = picks.all? { |s| s.person && s.trigger.zero? }
      text = case rank.call(best)
             when ->(_) { count_up && names.all? && names.size.between?(2, 3) }
               "Talk to #{names[0..-2].join(', ')} and #{names[-1]}."
             when ->(_) { count_up && spread } then "Talk to people in several places, starting with #{place}."
             when ->(_) { count_up && people } then "Talk to the people around #{place}."
             when 0 then "Talk to #{best.speaker} in #{place}."
             when 1
               if best.hidden then "Search around #{place}."
               elsif best.person then "Talk to someone in #{place}."
               else "Examine something in #{place}."
               end
             else "Head to #{place}."
             end
      near = rank.call(best) == 3 || (rank.call(best) == 1 && best.hidden)
      step = [text, place, heading(headings, place), spots(picks), near]
      count_up ? step << needle(best.kind, best.id) : step
    end

    # Each setter's [map, event], with `true` after it for something to search for: nothing to see, used with the
    # action button (the arrow leads to its area only). A scene that starts as the player walks in stays exact.
    def spots(setters)
      setters.map { |s| s.hidden && s.trigger.zero? ? [s.map, s.event, true] : [s.map, s.event] }.uniq
    end

    # How the arrow names a page that changes the variable, so it skips an event that has done its part (one of several
    # people to talk to, a sticker given). A switch needs none: its step ends when it turns on.
    def needle(kind, id)
      kind == :variable ? "$game_variables[#{id}]" : nil
    end

    # The walkthrough's heading for a place in its episode: the one named for it, else the only one that holds its
    # name, naming no route the player may not be on ("Reshiram Route: Fiore Gym") and not one of the guide's grinding
    # sections ("Grand Hall Trainers 6"); nil when that's just the place.
    def heading(headings, place)
      base = Unlocks.norm(place.sub(/ \(renovated\)\z/, ''))
      return nil if base.empty?
      named = headings.select { |h| Unlocks.norm(h) == base }
      held = headings.select { |h| Unlocks.norm(h).include?(base) && !h.match?(/\bRoute:|Trainers \d+\z/) }
      found = named.first || (held.size == 1 ? held.first : nil)
      found unless found.nil? || Unlocks.norm(found) == base
    end

    # In-game trades: each map event that calls pbStartTrade, once per trainer and what they swap (one NPC can stand on
    # two maps: Anderson's Tyrogue on Route 1 and in the Nature Center, under the earlier). The key is the trainer,
    # `extra` [wanted species (none: any Pokémon), given, egg] where a given one is a species or [species, form]
    # (several: the game picks one) and egg says it comes as an Egg; `spots` every event that makes the trade.
    GIVEN = /pbStartTrade\(\s*pbGet\(\d+\),\s*:(\w+)|PokeBattle_Pokemon\.new\(\s*:(\w+)\s*,\s*\d+\s*,\s*\w+\s*,\s*\w+\s*,\s*(\d+)/

    def trades
      found = {}
      live_maps.each do |id, events|
        events.each do |eid, scripts|
          code = scripts.join("\n")
          next unless code.include?('pbStartTrade')
          gives = code.scan(GIVEN).map { |plain, species, form| plain ? plain.to_sym : form.to_i.zero? ? species.to_sym : [species.to_sym, form.to_i] }.uniq
          nickname, trainer = code.match(/pbStartTrade\(\s*pbGet\(\d+\),\s*:?\w+,\s*"([^"]*)",\s*"([^"]+)"/)&.captures
          wants = code.scan(/species\s*==\s*:(\w+)/).flatten.map(&:to_sym).uniq
          sec = map_section(id)
          unless sec && trainer && !gives.empty?
            @notes << "trade not placed: #{@game.map_name(id)} event #{eid}"
            next
          end
          trade = (found[[trainer, wants, gives, nickname == 'Egg']] ||= { spots: [] })
          trade[:spots] << [id, eid]
          next if trade[:sec] && ([trade[:sec][0], trade[:sec][1].to_s] <=> [sec[0], sec[1].to_s]) <= 0
          trade.update(sec: sec, where: map_label(id))
        end
      end
      found.each do |(trainer, wants, gives, egg), trade|
        add(trade[:sec][0], :trade, trainer, trade[:where], nil, [wants, gives, egg], trade[:sec][1], trade[:spots])
      end
    end

    # What people do for a player's Pokémon, each kind known by the script its events run (a Move Relearner calls
    # pbRelearnMoveScreen): [name, what the events run, what it does]. An event that also hands something over or
    # battles is a quest that checks a Pokémon (the salon's Su), not a service.
    SERVICES = [
      ['Move Relearner', /pbRelearnMoveScreen\(/, 'Teaches a Pokémon moves it could have learnt by now'],
      ['Move Deleter', /pbDeleteMove\(/, 'Makes a Pokémon forget a move'],
      ['Name Rater', /pbTextEntry\(.*nickname/m, 'Renames a Pokémon'],
      ['Nature changer', /\.setNature\(/, "Changes a Pokémon's nature"],
      ['Hidden Power changer', /HiddenPowerChanger\(/, "Changes a Pokémon's Hidden Power type"],
      ['Hidden Power checker', /pbHiddenPower\(/, "Tells a Pokémon's Hidden Power type"],
      ['Friendship checker', /=\s*poke\.happiness\b/, 'Tells how much a Pokémon likes you'],
      ['Groomer', /changeHappiness\("groom/, "Raises a Pokémon's friendship"],
      ['Moveset recorder', /movesetRecorder\(|pbRestoreMovesetScreen\(/, "Saves a Pokémon's moves, to give it them back later"],
      ['Day Care', /pbDayCareDeposit\(/, 'Raises two Pokémon, and finds Eggs when they get on'],
      ['Incubator', /daycareEgg\s*=\s*1/, "Finds an Egg from the Day Care's pair at once and makes party Eggs ready to hatch"],
      ['Form changer', /(?:pbGetPokemon\(\d+\)|party\[[^\]]+\])\s*\n?.*?\.form\s*=(?!=)/m, "Changes the Pokémon's form"]
    ].freeze
    QUEST = /pbReceiveItem|pbTrainerBattle|pbAddPokemon|PokeBattle_Pokemon\.new/

    # One line per service and place, with every event there that does it. A service only some species can use is
    # named for them (form changers always are: Rotom's in Ametrine City); `extra` is [species, costs], a cost
    # [:money, amount] or [item, how many], one per way the service is paid for. It shows under the badge its map
    # opens with (a Department Store floor: its sticker's), or the one services.csv gives where the game opens it later
    # (a locked house, a donation).
    def services
      later = Unlocks.rows('services.csv').to_h do |row|
        sec = Unlocks.section(row['Before Gym'])
        @problems << "services.csv: #{row['Service']} at #{row['Place']}: no section #{row['Before Gym']}" unless sec
        [[row['Service'].strip, row['Place'].strip], sec]
      end
      found = {}
      live_maps.each do |id, events|
        events.each do |eid, scripts|
          code = scripts.join("\n")
          SERVICES.each do |name, runs, does|
            next unless code.match?(runs)
            next @notes << "#{name} left out, as it also gives or battles: #{@game.map_name(id)} event #{eid}" if code.match?(QUEST)
            species = code.scan(/species\s*==\s*:(\w+)/).flatten.uniq.map(&:to_sym)
            next @notes << "form changer for no species: #{@game.map_name(id)} event #{eid}" if name == 'Form changer' && species.empty?
            where = service_place(id)
            sec = later.fetch([name, where]) { service_section(id) }
            next @notes << "#{name} on an unplaced map: #{@game.map_name(id)}" unless sec
            line = (found[[name, species, where]] ||= { sec: sec, does: does, costs: [], spots: [] })
            line[:spots] << [id, eid]
            line[:costs] |= @game.costs(id, eid)
          end
        end
      end
      later.each_key { |name, where| @problems << "services.csv: no #{name} at #{where} in the game" unless found.keys.any? { |n, _, w| [n, w] == [name, where] } }
      found.each do |(name, species, where), line|
        add(line[:sec][0], :service, name, where, line[:does], [species, line[:costs]],
            line[:sec][1], line[:spots])
      end
    end

    # A service's place: the map as the lists spell it, with its floor where it has one (the Department Store
    # Penthouse's groomer).
    def service_place(id)
      floor = @game.map_name(id)[FLOOR]
      floor ? "#{map_label(id)} #{floor.strip}" : map_label(id)
    end

    def service_section(id)
      floor = @game.map_name(id)[FLOOR]
      store = floor && @game.names_up(id).any? { |n| n.start_with?('Department Store') }
      (store && @sticker[Unlocks.norm(floor.strip)]) || map_section(id)
    end

    # Items worth knowing about: evolution items, Mega Stones and Z-Crystals, held items, plates, mints, fossils, key
    # tools and Ability Capsules (not story or quest items), where the player first gets or can buy them.
    WORTH = %i[evoitem crystal zcrystal keyitem battlehold consumehold utilityhold legendhold plate mint fossil].freeze
    PLOT = %i[questitem sidequest story keys].freeze
    ALSO = %i[ABILITYCAPSULE].freeze

    def worth?(key)
      data = @game.items[key]
      ALSO.include?(key) || (WORTH.any? { |f| data[f] } && PLOT.none? { |f| data[f] })
    end

    # One line per place an item can be got, each under the badge it opens with (a Focus Sash is found on the Grand
    # Stairway, in the desert and more, and sold in the Department Store and the Nightclub). The key items sheet's rows
    # (Ability Capsules, Datachips, the early Itemfinder) keep their own sections; then every walkthrough mention (a
    # find, gift or shop), once a place; then the AllGen guide's items the walkthrough doesn't have, which it predates;
    # then every event that gives one and no line has claimed (an item ball or a gift no guide names), by its map.
    def items
      @givers = givers
      placed = {}   # item key -> places already listed, by plain name
      finds = []    # [entry, words] for each line that names a place it was found, to claim its event
      stalls = []   # the same for each shop, by its own name, never its area's
      sold = {}     # item key -> shops already listed, by plain name
      Unlocks.rows('e19_key_items.csv').each do |row|
        key = @game.item(row['Item'])
        section = Unlocks.section(row['Before Gym'])
        unless key && section
          @problems << "e19_key_items.csv: #{row['Item']}: the game has no such #{key ? 'section' : 'item'}"
          next
        end
        note = [Unlocks.blank(row['Hidden Item?']) == 'Y' ? 'Hidden' : nil, Unlocks.blank(row['Notes'])].compact.join('. ')
        where = Unlocks.blank(row['Location'])
        (placed[key] ||= {})[plain(place(where))] = true
        finds << [add(section[0], :item, key, where, note.empty? ? nil : note, nil, section[1], nil), [where].compact]
      end
      walk_items.each do |key, badges, after, where, note, area|
        next unless worth?(key)
        # A shop's name stays out of the places found, so an item ball on its map ("Nightclub") is still listed.
        seen = area ? (sold[key] ||= {}) : (placed[key] ||= {})
        placed[key] ||= {}
        next if seen[plain(place(where))]
        seen[plain(place(where))] = true
        entry = add(badges, :item, key, where, note, nil, after, nil)
        (area ? stalls : finds) << [entry, [where]]
      end
      Unlocks.rows('allgen_items.csv').each do |row|
        key = @game.item(row['Item'])
        unless key
          @problems << "allgen_items.csv: the game has no item #{row['Item']}"
          next
        end
        next if placed[key]   # the walkthrough's places beat the guide's one line
        where = Unlocks.blank(row['Location'])
        at = text_section(key, where) || first_map(/(?:pbItemBall|pbReceiveItem)\(\s*:#{key}\b|pbPokemonMart\(\[[^\]]*:#{key}\b/m)
        unless at
          @notes << "AllGen item not placed (add a place to its location): #{key} (#{where})"
          next
        end
        placed[key] = { plain(place(where)) => true }
        finds << [add(at[0], :item, key, where, nil, nil, at[1], nil), [where].compact]
      end
      claim(stalls, finds)
      map_items(placed)
    end

    # Item key -> the events that give it, each [map id, event id, map's section, claimed, how many items it gives].
    GIVES = /(?:pbItemBall|pbReceiveItem|pbStoreItem)\(\s*:(\w+)/

    def givers
      found = Hash.new { |h, k| h[k] = [] }
      gift_events.each do |id, eid, keys|
        sec = map_section(id)
        keys.each { |key| found[key] << [id, eid, sec, false, keys.size] } if sec
      end
      found
    end

    # [map id, event id, item keys] of every live event that gives items.
    def gift_events
      @gift_events ||= live_maps.flat_map do |id, events|
        events.filter_map do |eid, scripts|
          keys = scripts.join("\n").scan(GIVES).flatten.uniq.map(&:to_sym)
          [id, eid, keys] unless keys.empty?
        end
      end
    end

    # Each guide line takes the giving event it means as its spots, so a place the guide names one way ("Victory over
    # Victory Road") and the game another (Victory Road Pokemon Center) is one line. A shop takes only a counter (an
    # event that hands out a choice of COUNTER or more items: the Nightclub's BP rewards) on a map its own name names,
    # never an item ball in its area. Then every find takes an event on a map its words name, open by a few badges after
    # it (a map can open long before its ball can be reached: Tanzan Depths opens at 6, its Focus Sash takes Rock
    # Climb); a find whose named event an earlier line already took is that line again ("Climbin' in Tanzan Depths"
    # after the sheet's Tanzan Depths) and goes. Then each find left takes the free event whose map opens
    # closest to its badge, within one, on a map that shares a word with it (the Victory Road Pokemon Center), else any
    # (a quest's reward; Victory Road's puzzles, a badge after its maps open). [] when none: `locate` fills it later.
    COUNTER = 3

    def claim(stalls, finds)
      stalls.each do |entry, words|
        entry.spots = named(entry, words).select { |*, count| count >= COUNTER }.first&.then { |pick| take(entry.key, pick) } || []
      end
      gone = {}.compare_by_identity
      finds.each do |entry, words|
        events = named(entry, words, taken: true)
        pick = events.reject { |event| event[3] }.min_by { |_, _, sec| (sec[0] - entry.badges).abs }
        if pick
          entry.spots = take(entry.key, pick)
        elsif events.any?
          gone[entry] = true
        end
      end
      finds.each do |entry, words|
        next if entry.spots || gone[entry]
        said = words.flat_map { |w| w.downcase.scan(/[a-z]{5,}/) }
        free = @givers[entry.key].reject { |event| event[3] }
        near = free.select do |id, _, (b, _)|
          (b - entry.badges).abs <= 1 && places_up(id).any? { |n| (n.downcase.scan(/[a-z]{5,}/) & said).any? }
        end
        near = free.select { |_, _, (b, _)| (b - entry.badges).abs <= 1 } if near.empty?
        pick = near.min_by { |_, _, sec| (sec[0] - entry.badges).abs }
        entry.spots = pick ? take(entry.key, pick) : []
      end
      @entries.reject! { |entry| gone[entry] }
    end

    # The events giving the line's item on maps its words name, open by a few badges after it; free ones only unless
    # `taken`.
    def named(entry, words, taken: false)
      @givers[entry.key].select do |id, _, sec, took|
        (taken || !took) && sec[0] <= entry.badges + 3 && words.any? { |w| names?(w, id) }
      end
    end

    # The event and the same map's other parts (the desert's four, each under the last; never a renovated copy),
    # marked taken, as spots.
    def take(key, pick)
      place = squeeze(@game.names_up(pick[0]))
      @givers[key].select { |id, _, _, taken| !taken && squeeze(@game.names_up(id)) == place }
                  .each { |event| event[3] = true }.map { |id, eid| [id, eid] }
    end

    def squeeze(names)
      names.chunk_while { |a, b| a == b }.map(&:first)
    end

    # The map's name and the places it sits in, below its region: every map is in Reborn and some region, so a line
    # called "Reborn Restoration Project" names none of them.
    def places_up(id)
      @regions ||= @game.maps.keys.select { |map| @game.region?(map) }.map { |map| @game.map_name(map) }
      @game.names_up(id).reject { |name| @regions.include?(name) || name.end_with?(' Region') }
    end

    # Whether a guide's words name the map or a place it sits in ("Upper Route 4" holds Route 4, above Charous
    # Mountain's map).
    def names?(words, id)
      said = plain(words)
      places_up(id).any? do |name|
        map = plain(name.sub(FLOOR, ''))
        map.size >= 5 && (said.include?(map) || (said.size >= 5 && map.include?(said)))
      end
    end

    # The events no guide line claimed, one line per item and place, under the map's opening, the events as its spots
    # (an item ball or gift no guide names); skipped where a listed place already names the map.
    def map_items(placed)
      @givers.each do |key, events|
        next unless @game.items[key] && (placed.key?(key) || worth?(key))
        seen = (placed[key] ||= {})
        events.reject { |event| event[3] }.group_by { |id, _| map_label(id).sub(FLOOR, '') }.each do |where, list|
          base = plain(where.sub(/ \(renovated\)\z/, ''))
          next if seen.keys.any? { |listed| listed.include?(base) || (listed.size >= 5 && base.include?(listed)) }
          _, _, sec = list.min_by { |_, _, (b, a)| [b, a.to_s] }
          seen[plain(where)] = true
          add(sec[0], :item, key, where, nil, nil, sec[1], list.map { |id, eid| [id, eid] })
        end
      end
    end

    # A place's name for telling places apart: Unlocks.norm without a leading "the" ("The Nightclub" is the Nightclub
    # Interior's place), a street's number as the game writes it (Seventh Street is the 7th Street map).
    ORDINALS = %w[first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth
                  fifteenth sixteenth seventeenth].each_with_index.to_h { |word, i| [word, "#{i + 1}#{%w[st nd rd][i] || 'th'}"] }
    ORDINAL = /\A(#{ORDINALS.keys.sort_by { -_1.size }.join('|')})(?=street)/

    def plain(name)
      Unlocks.norm(name).sub(/\Athe(?=.{5})/, '').sub(ORDINAL) { ORDINALS[$1] }
    end

    # [item key, badges, after, place, note, area] for every mention in the walkthrough, finds and shops, in play order;
    # area is a shop's walkthrough section.
    def walk_items
      found = []
      @walk.finds.each do |find|
        names = @game.item(find.text) ? [find.text] : find.text.split(/\s*,\s*|\s+and\s+/)
        names.each { |name| (key = @game.item(name)) && found << [key, find.badges, find.after, find.place, nil] }
      end
      @walk.shops.each do |stall|
        stall.goods.each do |name, price|
          (key = @game.item(name)) && found << [key, stall.badges, stall.after, stall.label, Unlocks.price(price), stall.place]
        end
      end
      found.sort_by { |_, badges, after| [badges, after.to_s] }
    end

    # A guide's free-text location placed: item_places.csv first (for what the text can't say); post-game text at 18;
    # "after beating Saphira" with her badge; a Department Store floor with its sticker; else the earliest location
    # sheet name the text holds. Post-restoration text never opens before the restored city (places.csv). nil when
    # nothing in it is known.
    def text_section(key, text)
      return @fixed[key] if @fixed.key?(key)
      return nil unless text
      return [18, 'post-game'] if text.match?(/post-?game/i)
      found = if (leader = text[/after (?:beating|defeating) (\w+)/i, 1]) && (at = LEADERS.index { |l| l.casecmp?(leader) })
                [at + 1, nil]
              elsif (floor = text[/(?:Department|Dep\.) Store (?:F(\d+)|(\d+)F|(Penthouse))/i] && ($1 || $2 || $3))
                @sticker[Unlocks.norm(floor.match?(/\A\d+\z/) ? "#{floor}F" : floor)]
              else
                norm = Unlocks.norm(text)
                @where.select { |name, _| name.size >= 5 && norm.include?(name) }.values.min_by { |b, a| [b, a.to_s] }
              end
      restored = @floors.values.max
      return found unless text.match?(/post[- ]?restoration|renovated/i) && restored
      found && (found <=> restored) == 1 ? found : restored
    end

    # An item a shop line means: "TM45 Attract", "2 Heart Scales" and "5x EV Tuners" too. nil for what isn't an item
    # (coins, Pokemon), which the screen shows as written.
    def goods_key(name)
      tm = name.match(/\ATM(X?\d+)\s/)&.captures&.first
      return @game.tm(tm) if tm
      plain = name.sub(/\A\d+x?\s+/, '')
      @game.item(name) || @game.item(plain) || @game.item(plain.sub(/ies\z/, 'y').sub(/(?<=[^s])s\z/, '')) ||
        @game.item(plain.sub(/ies\b/, 'y').sub(/(\w)s\b/, '\\1'))
    end

    # Shops from the walkthrough, but not the Department Store's floors: the stickers open those (floors).
    def shops
      seen = {}
      @walk.shops.each do |stall|
        next if stall.label.start_with?('Department Store') || seen[stall.label]
        seen[stall.label] = true
        goods = stall.goods.map { |name, price| [goods_key(name) || name, price] }
        add(stall.badges, :shop, stall.label, stall.place, nil, goods, stall.after)
      end
    end

    # Each sticker opens a floor of the Obsidia Department Store; the floor's stock is read from its map's marts, which
    # are its spots.
    def floors
      Unlocks.rows('e19_stickers.csv').each do |row|
        section = Unlocks.section(row['Before Gym'])
        floor = row['Floor'].strip
        names = [Unlocks.norm("Department Store #{floor}")]
        names << Unlocks.norm('Department Store') if floor == '2F'
        marts = mart_events.select { |id, _, _| names.include?(Unlocks.norm(@game.map_name(id))) }
        goods = marts.flat_map(&:last).select { |k| @game.items.key?(k) }.uniq
        @notes << "no stock found for the Department Store #{floor}" if goods.empty?
        add(section[0], :floor, floor, Unlocks.blank(row['Location']),
            "#{row['Sticker'].strip}: #{Unlocks.blank(row['Notes'])}", goods, section[1],
            marts.map { |id, eid, _| [id, eid] })
      end
    end

    # Mining spots per place and badge: a place's maps (Tanzan Depths has six) make one line with their spots added up,
    # the mining events its spots.
    def mining
      spots = Hash.new { |h, k| h[k] = [] }
      live_maps.each do |id, events|
        found = events.select { |_, scripts| scripts.any? { |s| s.include?('pbMiningGame') } }.map { |eid, _| [id, eid] }
        next if found.empty?
        sec = map_section(id)
        unless sec
          @notes << "mining spots on an unplaced map: #{@game.map_name(id)} (#{found.size})"
          next
        end
        spots[[@game.map_name(id).sub(FLOOR, ''), *sec]].concat(found)
      end
      spots.each { |(name, badges, after), list| add(badges, :mining, name, nil, nil, list.size, after, list) }
      @unplaced.each_key { |id| @notes << "map not placed (add it to places.csv): #{id} #{@game.map_name(id)}" }
    end

    # Each entry's spots, for the Guide's arrow, where the lists didn't already give them (tutors, trades, floors,
    # mining and most items carry their own): the map events that hand an item or TM over (a ball, a gift, a shop that
    # stocks it; the ones at the entry's place when any are), and the shop events whose stock a walkthrough shop's
    # goods match best.
    def locate
      @entries.each do |e|
        next unless (e.spots || []).empty?
        e.spots =
          case e.kind
          when :item, :tm then at_place(sources[e.key], e.place)
          when :shop then shop_spots(e.extra.map(&:first), e.place)
          else []
          end
      end
    end

    # Item key -> [map id, event id] of every live map event that gives it or sells it.
    def sources
      @sources ||= begin
        found = Hash.new { |h, k| h[k] = [] }
        gift_events.each { |id, eid, keys| keys.each { |key| found[key] << [id, eid] } }
        mart_events.each { |id, eid, stock| stock.each { |key| found[key] << [id, eid] unless found[key].include?([id, eid]) } }
        found
      end
    end

    # The spots on the entry's own place when any are, else all of them.
    def at_place(spots, place)
      here = spots.select { |id, _| map_label(id) == place }
      here.empty? ? spots : here
    end

    # [map id, event id, stock] of every live shop event.
    def mart_events
      @mart_events ||= live_maps.flat_map do |id, events|
        events.filter_map do |eid, scripts|
          stock = scripts.flat_map { |s| s.scan(/pbPokemonMart\(\[([^\]]*)\]/m).flat_map { |(list)| list.scan(/:(\w+)/).flatten } }
          [id, eid, stock.map(&:to_sym).uniq] unless stock.empty?
        end
      end
    end

    # The shop events that stock the most of a walkthrough shop's goods, at least half of them; for a shop no mart
    # matches, the counters that hand its goods over by script (the Game Corner's prizes, the shard and BP exchanges).
    # Those at the shop's own place, when any are: a snack stand's goods are sold all over.
    def shop_spots(goods, place)
      keys = goods.map { |good| good.is_a?(Symbol) ? good : good.to_s.upcase.gsub(/[^A-Z0-9]/, '').to_sym }.uniq
      return [] if keys.empty?
      marts = mart_events.map { |id, eid, stock| [[id, eid], stock] }
      found = best_matches(marts, keys)
      found = best_matches(named_events, keys) if found.empty?
      at_place(found, place)
    end

    def best_matches(events, keys)
      scored = events.map { |spot, named| [spot, (named & keys).size] }
      best = scored.map(&:last).max.to_i
      return [] if best.zero? || best * 2 < keys.size
      scored.select { |_, n| n == best }.map(&:first).uniq
    end

    # [[map id, event id], the keys its scripts name] of every live event that names any.
    def named_events
      @named_events ||= live_maps.flat_map do |id, events|
        events.filter_map do |eid, scripts|
          named = scripts.flat_map { |s| s.scan(/:([A-Z][A-Z0-9_]*)\b/).flatten }.uniq.map(&:to_sym)
          [[id, eid], named] unless named.empty?
        end
      end
    end
  end

  # The shipped file: plain Ruby the mod evaluates when the screen first opens. The badges' names go with the lists, so
  # the screen names them as this tool counts them.
  def write(entries, quests, path, license)
    lines = entries.map do |e|
      "    [#{e.badges}, #{e.kind.inspect}, #{e.key.inspect}, #{e.place.inspect}, #{e.note.inspect}, " \
        "#{e.extra.inspect}, #{e.after.inspect}, #{(e.spots || []).inspect}],"
    end
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, <<~RUBY)
      # The Guide screen's lists (zzzz_badge_unlocks.rb), made by tools/unlocks.rb from the guide sheets in
      # data/unlocks/, BIGJRA's walkthrough and the game's own files. Don't edit by hand: run the tool again.
      # Shops, item places and some tutors come from BIGJRA's Reborn walkthrough (github.com/BIGJRA/bigjra.github.io),
      # under its licence:
      #
      #{license.strip.lines.map { |l| "# #{l.rstrip}".rstrip }.join("\n")}
      #
      # badges: [badge, leader] in the order they're won. Each entry: [badges, kind, key, place, note, extra, after, spots].
      # quests: [name, trackers, side quest?], a tracker [kind, id, episode, done value, steps, note, tally?], a step
      # [from value, what to do, place, walkthrough heading, spots, near, arrow needle].
      {
        badges: #{BADGES.zip(LEADERS).inspect},
        entries: [
      #{lines.join("\n")}
        ],
        quests: [
      #{quest_lines(quests).join("\n")}
        ]
      }
    RUBY
  end

  def quest_lines(quests)
    quests.flat_map do |name, trackers, side|
      ["    [#{name.inspect}, ["] + trackers.flat_map do |kind, id, title, done, steps, note, tally|
        ["      [#{kind.inspect}, #{id}, #{title.inspect}, #{done}, ["] +
          steps.map { |step| "        #{step.inspect}," } + ["      ], #{note.inspect}#{', true' if tally}],"]
      end + ["    ], #{side}],"]
    end
  end

  def run(argv)
    usage = 'usage: ruby tools/unlocks.rb "<Reborn folder>" --walkthrough "<bigjra.github.io>/src/_raw/reborn" [--out FILE]'
    option = ->(name) { argv.include?(name) ? argv[argv.index(name) + 1] : nil }
    dir = argv[0] or abort usage
    walk = option.call('--walkthrough') or abort usage
    out = option.call('--out') || OUT
    walkthrough = Walkthrough.new(walk)
    builder = Builder.new(Game.new(dir), walkthrough).build
    builder.notes.uniq.each { |n| puts "note: #{n}" }
    builder.problems.uniq.each { |p| puts "PROBLEM: #{p}" }
    counts = builder.entries.group_by(&:kind).transform_values(&:size)
    puts "unlocks: #{builder.entries.size} entries #{counts}, #{builder.quests.sum { |_, t| t.sum { |x| x[4].size } }} quest steps in #{builder.quests.size} quests"
    abort "unlocks: #{builder.problems.uniq.size} problem(s): nothing written" unless builder.problems.empty?
    write(builder.entries, builder.quests, out, walkthrough.license)
    puts "unlocks: wrote #{out}"
  end
end

Unlocks.run(ARGV) if $PROGRAM_NAME == __FILE__
