# Builds patch/Data/badge_unlocks.rb, the lists the Unlocks screen shows: ruby tools/unlocks.rb "<Reborn folder>"
#
# When a thing opens up comes from the community guide sheets in data/unlocks/ (data/unlocks/README.md says which);
# what it is and where comes from the game folder, with AllGen installed: its item and move data (patch/Mods/PBS first)
# and its map events (patch/Data first). The game checks the sheets and adds what they miss:
#  - every TM's number must teach the move the sheet names, and every sheet tutor must teach in some map's event;
#  - tutors and TMs the game hands out that no sheet lists are added, placed by the map that gives them;
#  - evolution items, Mega Stones and the AllGen guide's items are placed by the first map that gives or sells them;
#  - the Department Store floors' stock and the mining spots are read from the maps.
# A map is placed by its name (or the area it sits in) in the location sheets; data/unlocks/places.csv places the ones
# the sheets don't name. Problems are printed; a contradiction (a TM teaching another move, a tutor or name the game
# doesn't have) fails the build, so the shipped lists never disagree with the game.
require 'csv'

module Unlocks
  ROOT = File.expand_path('..', __dir__)
  DATA = File.join(ROOT, 'data/unlocks')
  OUT = File.join(ROOT, 'patch/Data/badge_unlocks.rb')

  # The badge-givers in order: a sheet's "Before Gym" names the next one, so its badge count is that one's place here.
  LEADERS = %w[Julia Florinia Corey Shelly Shade Aya Serra Noel Radomus Luna Samson Charlotte Terra Ciel Adrienn
               Titania Hardy Saphira].freeze
  # Sections that share a badge count with another: the later one says what it comes after.
  AFTER = { 'kiki' => [5, nil], 'aya' => [5, 'after Kiki'], 'amaria' => [15, 'after Titania'] }.freeze
  FLOOR = /\s+(?:B?\d+F|Penthouse|Basement|Rooftop|Roof)\z/i

  Entry = Struct.new(:badges, :kind, :key, :place, :note, :extra, :after)

  module_function

  # "005 - Shade" -> [4, nil]; "007 - Aya" -> [5, "after Kiki"]; post-game tiers -> [18, "post-game"]; nil to skip.
  def section(text)
    name = text.to_s.sub(/\A\s*\d+\s*-\s*/, '').strip.downcase
    return nil if name.empty? || name.match?(%r{\An/a\z|eeveelutions})
    return [0, nil] if name == 'starters'
    return [18, nil] if name.start_with?('elite')
    return [18, 'post-game'] if name.match?(/post ?game|\Aend\z/)
    return AFTER[name] if AFTER.key?(name)
    at = LEADERS.index { |l| l.downcase == name }
    at && [at, nil]
  end

  def norm(text)
    text.to_s.downcase.gsub(/[^a-z0-9]/, '')
  end

  def rows(file)
    CSV.read(File.join(DATA, file), headers: true, encoding: 'bom|utf-8').map(&:to_h)
  end

  def blank(text)
    text.nil? || text.strip.empty? ? nil : text.strip
  end

  # The game folder's data, AllGen's copies first.
  class Game
    attr_reader :items, :moves, :maps

    def initialize(dir)
      @dir = dir
      @items = hash_file('itemtext.rb', :ITEMHASH)
      @moves = hash_file('movetext.rb', :MOVEHASH)
      @move_by_name = @moves.to_h { |sym, d| [Unlocks.norm(d[:name]), sym] }
      @item_by_name = @items.to_h { |sym, d| [Unlocks.norm(d[:name]), sym] }
      load_maps
    end

    def move(name)
      @move_by_name[Unlocks.norm(name)]
    end

    def item(name)
      @item_by_name[Unlocks.norm(name)]
    end

    # A TM sheet's number: "57" -> :TM57, "X3" -> the item named TMX3 (Reborn's HMs).
    def tm(number)
      return item("TMX#{number[1..]}") if number.start_with?('X')
      key = :"TM#{number.rjust(2, '0')}"
      @items.key?(key) ? key : nil
    end

    def map_name(id)
      @infos[id]&.name.to_s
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

    private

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
    def load_maps
      RxStubs.define
      @infos = Marshal.load(File.binread(file('Data', 'MapInfos.rxdata')))
      @maps = {}
      @infos.each_key do |id|
        path = file('Data', format('Map%03d.rxdata', id))
        next unless File.exist?(path)
        events = Marshal.load(File.binread(path)).events || {}
        @maps[id] = events.map { |eid, ev| [eid, scripts(ev)] }
      end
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
         RPG::Event::Page::Graphic RPG::EventCommand RPG::MoveRoute RPG::MoveCommand RPG::AudioFile Table Color
         Tone].each do |path|
        path.split('::').inject(Object) do |owner, part|
          owner.const_defined?(part, false) ? owner.const_get(part, false) : owner.const_set(part, Class.new(Plain))
        end
      end
    end
  end

  class Builder
    attr_reader :entries, :problems, :notes

    def initialize(game)
      @game = game
      @entries = []
      @problems = []   # contradictions: the build fails
      @notes = []      # what the game added or couldn't place
      @unplaced = {}   # maps with something to list that no sheet places
      @where = place_table
    end

    def build
      areas
      tms
      tutors
      items
      floors
      mining
      @entries.sort_by! { |e| [e.badges, KINDS.index(e.kind), e.after.to_s, e.place.to_s, e.key.to_s] }
      self
    end

    KINDS = %i[area tm tutor item floor mining].freeze

    private

    def add(*fields)
      @entries << Entry.new(*fields)
    end

    # Location name -> [badges, after]: the first section any location sheet lists it in, then places.csv.
    def place_table
      table = {}
      Unlocks.rows('locations.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        key = Unlocks.norm(row['Location'])
        table[key] = sec if sec && (table[key].nil? || (sec <=> table[key]) == -1)
      end
      Unlocks.rows('places.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        @problems << "places.csv: #{row['Map']}: no section #{row['Before Gym']}" unless sec
        table[Unlocks.norm(row['Map'])] = sec
      end
      table
    end

    # The map's [badges, after], from its name without a floor, or the area it sits in.
    def map_section(id)
      @game.names_up(id).each do |name|
        [name, name.sub(FLOOR, '')].each { |n| return @where[Unlocks.norm(n)] if @where[Unlocks.norm(n)] }
      end
      nil
    end

    def live_maps
      @game.maps.reject { |id, _| @game.map_name(id).match?(/removed|unused|test/i) }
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

    def areas
      firsts = {}
      Unlocks.rows('locations.csv').each do |row|
        sec = Unlocks.section(row['Before Gym'])
        name = row['Location'].strip
        next unless sec
        firsts[name] = sec if firsts[name].nil? || (sec <=> firsts[name]) == -1
      end
      known = @game.maps.keys.map { |id| Unlocks.norm(@game.map_name(id).sub(FLOOR, '')) }.to_h { |n| [n, true] }
      firsts.each do |name, (badges, after)|
        @notes << "area not a map name in the game: #{name}" unless known[Unlocks.norm(name)]
        add(badges, :area, name, nil, nil, nil, after)
      end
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
          @problems << "#{file}: TM #{row[num]} teaches #{taught} in the game, not #{row['Move']}" unless taught == move
          listed[key] = true
          add(section[0], :tm, key, Unlocks.blank(row[loc]), note && Unlocks.blank(row[note]), nil, section[1])
        end
      end
      @game.items.each do |key, data|
        next unless data[:tm] && !listed[key]
        hit = first_map(/\(\s*:#{key}\b/)
        next unless hit
        @notes << "TM added from the game: #{key} (#{data[:tm]}) on #{@game.map_name(hit[2])}"
        add(hit[0], :tm, key, @game.map_name(hit[2]), nil, nil, hit[1])
      end
    end

    def tutors
      taught = Hash.new { |h, k| h[k] = [] }   # move -> maps whose events teach it
      live_maps.each do |id, events|
        events.each do |_, scripts|
          scripts.each { |s| s.scan(/pbMoveTutorChoose\(\s*:(\w+)/) { taught[$1.to_sym] << id } }
        end
      end
      listed = {}
      [['e19_tutors.csv', 'Move', 'Location', 'Cost', 'Before Gym'],
       ['allgen_tutors.csv', 'Tutor Move', 'Location', nil, 'Before Badge']].each do |file, col, loc, cost, sec|
        Unlocks.rows(file).each do |row|
          move = @game.move(row[col])
          section = Unlocks.section(row[sec])
          if move.nil? || section.nil?
            @problems << "#{file}: #{row[col]}: the game has no such #{move ? 'section' : 'move'}"
            next
          end
          @problems << "#{file}: no map event teaches #{row[col]} (#{move})" if taught[move].empty?
          listed[move] = true
          add(section[0], :tutor, move, Unlocks.blank(row[loc]), cost && Unlocks.blank(row[cost]), nil, section[1])
        end
      end
      taught.each do |move, ids|
        next if listed[move]
        placed = ids.uniq.filter_map { |id| (sec = map_section(id)) && [*sec, id] }.min_by { |b, a, id| [b, a.to_s, id] }
        unless placed
          @notes << "tutor the game teaches on an unplaced map: #{move} (#{ids.uniq.map { |i| @game.map_name(i) }.join(', ')})"
          next
        end
        @notes << "tutor added from the game: #{move} on #{@game.map_name(placed[2])}"
        add(placed[0], :tutor, move, @game.map_name(placed[2]), nil, nil, placed[1])
      end
    end

    # Evolution items, Mega Stones, the AllGen guide's items and the Mining Kit, where the game first gives or sells
    # them. The key items sheet's rows (Ability Capsules, Datachips, the early Itemfinder) keep their own sections.
    def items
      described = {}
      Unlocks.rows('allgen_items.csv').each do |row|
        key = @game.item(row['Item'])
        @problems << "allgen_items.csv: the game has no item #{row['Item']}" unless key
        described[key] ||= Unlocks.blank(row['Location']) if key
      end
      Unlocks.rows('e19_key_items.csv').each do |row|
        key = @game.item(row['Item'])
        section = Unlocks.section(row['Before Gym'])
        unless key && section
          @problems << "e19_key_items.csv: #{row['Item']}: the game has no such #{key ? 'section' : 'item'}"
          next
        end
        note = [Unlocks.blank(row['Hidden Item?']) == 'Y' ? 'Hidden' : nil, Unlocks.blank(row['Notes'])].compact.join('. ')
        add(section[0], :item, key, Unlocks.blank(row['Location']), note.empty? ? nil : note, nil, section[1])
      end
      wanted = @game.items.select { |_, d| d[:evoitem] || d[:crystal] }.keys | described.keys | [:MININGKIT]
      wanted.each do |key|
        hit = first_map(/(?:pbItemBall|pbReceiveItem)\(\s*:#{key}\b|pbPokemonMart\(\[[^\]]*:#{key}\b/m)
        unless hit
          @notes << "item no placed map gives or sells: #{key}" if described[key]
          next
        end
        add(hit[0], :item, key, described[key] || @game.map_name(hit[2]), nil, nil, hit[1])
      end
    end

    def stock(map_names)
      ids = live_maps.keys.select { |id| map_names.include?(Unlocks.norm(@game.map_name(id))) }
      ids.flat_map do |id|
        @game.maps[id].flat_map do |_, scripts|
          scripts.flat_map { |s| s.scan(/pbPokemonMart\(\[([^\]]*)\]/m).flat_map { |(list)| list.scan(/:(\w+)/).flatten } }
        end
      end.map(&:to_sym).select { |k| @game.items.key?(k) }.uniq
    end

    # Each sticker opens a floor of the Obsidia Department Store; the floor's stock is read from its map.
    def floors
      Unlocks.rows('e19_stickers.csv').each do |row|
        section = Unlocks.section(row['Before Gym'])
        floor = row['Floor'].strip
        names = [Unlocks.norm("Department Store #{floor}")]
        names << Unlocks.norm('Department Store 2F') << Unlocks.norm('Department Store') if floor == '2F'
        goods = stock(names)
        @notes << "no stock found for the Department Store #{floor}" if goods.empty?
        add(section[0], :floor, floor, Unlocks.blank(row['Location']),
            "#{row['Sticker'].strip}: #{Unlocks.blank(row['Notes'])}", goods, section[1])
      end
    end

    def mining
      live_maps.each do |id, events|
        spots = events.count { |_, scripts| scripts.any? { |s| s.include?('pbMiningGame') } }
        next if spots.zero?
        sec = map_section(id)
        unless sec
          @notes << "mining spots on an unplaced map: #{@game.map_name(id)} (#{spots})"
          next
        end
        add(sec[0], :mining, @game.map_name(id), nil, nil, spots, sec[1])
      end
      @unplaced.each_key { |id| @notes << "map not placed (add it to places.csv): #{id} #{@game.map_name(id)}" }
    end
  end

  # The shipped file: plain Ruby the mod evaluates when the screen first opens.
  def write(entries, path)
    lines = entries.map do |e|
      "  [#{e.badges}, #{e.kind.inspect}, #{e.key.inspect}, #{e.place.inspect}, #{e.note.inspect}, " \
        "#{e.extra.inspect}, #{e.after.inspect}],"
    end
    File.write(path, <<~RUBY)
      # The Unlocks screen's lists (zzzz_badge_unlocks.rb), made by tools/unlocks.rb from the guide sheets in
      # data/unlocks/ and the game's own files. Don't edit by hand: change the sheets' exports and run the tool again.
      # Each entry: [badges, kind, key, place, note, extra, after].
      [
      #{lines.join("\n")}
      ]
    RUBY
  end

  def run(argv)
    dir = argv[0] or abort 'usage: ruby tools/unlocks.rb "<Reborn folder>" [--out FILE]'
    out = argv.include?('--out') ? argv[argv.index('--out') + 1] : OUT
    builder = Builder.new(Game.new(dir)).build
    builder.notes.uniq.each { |n| puts "note: #{n}" }
    builder.problems.uniq.each { |p| puts "PROBLEM: #{p}" }
    counts = builder.entries.group_by(&:kind).transform_values(&:size)
    puts "unlocks: #{builder.entries.size} entries #{counts}"
    abort "unlocks: #{builder.problems.uniq.size} problem(s): nothing written" unless builder.problems.empty?
    write(builder.entries, out)
    puts "unlocks: wrote #{out}"
  end
end

Unlocks.run(ARGV) if $PROGRAM_NAME == __FILE__
