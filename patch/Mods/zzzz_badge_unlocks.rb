# Guide: a Pokégear guide to what each badge opens up. Under each badge: the new areas, field moves, the level cap,
# TMs, move tutors and their moves, in-game trades, services (Move Relearners, nature changers, the Day Care...), items worth knowing (evolution items, Mega Stones, Z-Crystals, held items, mints),
# shops, Department Store floors and mining spots; "All current" puts together everything the badges the player has
# open; a search covers all of it, and any move or item opens its details from the game's own data (AllGen's changes
# included).
#
# Spoilers: only the badges the player has and the next one are shown or searched; the post-game once they have all
# eighteen. The main story's line, at the top of the badge being worked towards, shows only the step the save is on
# now: what to do and where; side quests have their own Quests list. The lists are built ahead of time by
# tools/unlocks.rb into patch/Data/badge_unlocks.rb (read the first time the screen opens); what the player owns, the tutor moves they've unlocked, field moves and level caps come from
# their game. The file, setting and code keep the name Unlocks it first had, so a player's setting carries over.
module BadgeUnlocks
  LABEL = "Guide"
  FILE = "patch/Data/badge_unlocks.rb"
  ALL = 18
  STICKERS = "Department Store stickers"   # the quest (data/unlocks/quests.csv) whose stickers open the floors
  # A field move's badge, by the game's own setting (Scripts/Reborn/Settings.rb).
  FIELD_MOVES = [[:CUT, :BADGEFORCUT], [:FLASH, :BADGEFORFLASH], [:ROCKSMASH, :BADGEFORROCKSMASH],
                 [:STRENGTH, :BADGEFORSTRENGTH], [:SURF, :BADGEFORSURF], [:DIVE, :BADGEFORDIVE],
                 [:WATERFALL, :BADGEFORWATERFALL], [:FLY, :BADGEFORFLY], [:ROCKCLIMB, :BADGEFORROCKCLIMB]].freeze
  KINDS = [[:area, "New areas"], [:field, "Field moves"], [:cap, "Level cap"], [:tm, "TMs"], [:tutor, "Move tutors"],
           [:trade, "Trades"], [:service, "Services"], [:item, "Items"], [:shop, "Shops"], [:floor, "Department Store"], [:mining, "Mining spots"]].freeze

  # One line of a list. `detail` is shown below the list for the line picked; `goods` opens as a list of its own;
  # `done` marks what the player already has (a TM or item in the bag, a tutor move unlocked; a tutor when every move
  # is); `next` the next badge; `tutor` the tutor who teaches a move, `at` where they stand; `move` a move and `item`
  # an item whose details the line opens (a TM opens its move); `way` what the Guide arrow needs to lead there
  # (GuideArrow.start's arguments: name, spots, and needle, item, near, done as it wants them), started from the
  # line by the registered-item button.
  Row = Struct.new(:text, :detail, :done, :goods, :open, :next, :tutor, :at, :move, :item, :way, keyword_init: true)
  # `spots`: [map id, event id] of each event the entry stands for.
  Entry = Struct.new(:badges, :kind, :key, :place, :note, :extra, :after, :spots)

  class << self
    # The built lists, or nil when the file is missing (the screen says so).
    def data
      return @data if defined?(@data) && @data
      return nil unless File.exist?(FILE)
      raw = eval(File.read(FILE, encoding: "utf-8"), TOPLEVEL_BINDING, FILE)
      @data = { badges: raw[:badges], entries: raw[:entries].map { |fields| Entry.new(*fields) },
                quests: raw[:quests] || [] }
    end

    # The step a quest's trackers say the save is on, as [episode, step, note], or nil once it's done. The quest is at its
    # furthest tracker the save has started (a switch on, a variable above 0); when that one is done, at the next one's
    # first step. A tracker is done at its done value, or past it unless it has steps there (an errand the game runs
    # above it first). A step is [from value, what to do, place, walkthrough heading, spots, near, arrow needle].
    # A side quest's trackers go in order instead: it's at the first one not done (the police quest's officers before
    # its Growlithe, which the game lets the player start early).
    def quest_step(trackers, side = false)
      index = if side then trackers.index { |tracker| !tracker_done?(tracker) } || trackers.size - 1
              else trackers.rindex { |tracker| flag(tracker) > 0 } || 0
              end
      tracker = trackers[index]
      value = flag(tracker)
      if tracker_done?(tracker)
        tracker = trackers[index + 1]
        return nil unless tracker
        value = 0
      end
      steps = tracker[4]
      [tracker[2], steps.reverse.find { |step| step[0] <= value } || steps.first, tracker[5]]
    end

    # A quest's line: what to do and where; a tally (the Department Store stickers) says how many of how many instead.
    # Nil for a side quest not under way, unless `unstarted` (asked for by name, as a locked floor asks for its
    # stickers, which the floor's own line has already named). The way's name is the step without its full stop, as the arrow's top line
    # adds its own words after it.
    def quest_row(name, trackers, side, unstarted: false)
      episode, step, note = quest_step(trackers, side)
      return nil if side && (step.nil? || (!unstarted && trackers.all? { |tracker| flag(tracker) <= 0 }))
      return Row.new(text: _INTL("{1}: done", name), detail: [_INTL("You've seen it through to the end.")]) unless step
      _from, todo, place, heading, spots, near, needle = step
      tally = trackers.find { |tracker| tracker[6] }
      text = tally ? _INTL("{1}: {2} of {3}", name, flag(tally), tally[3]) : _INTL("{1}: {2}", name, place)
      detail = [todo, note, episode, heading ? _INTL("Walkthrough: {1}", heading) : nil].compact
      Row.new(text: text, detail: detail, next: true,
              way: { name: tally ? name : todo.chomp("."), spots: spots, needle: needle, near: near,
                     done: -> { quest_step(trackers, side) != [episode, step, note] } })
    end

    def tracker_done?(tracker)
      value = flag(tracker)
      value == tracker[3] || (value > tracker[3] && tracker[4].last[0] < tracker[3])
    end

    # The main story's line, which heads the list of the badge the player is working towards: what to do now and
    # where, with the arrow's way there.
    def story_row
      name, trackers = data[:quests].find { |_, _, side| !side }
      name && quest_row(name, trackers, false)
    end

    # The badge group the story's line goes in: the next badge's, or the post-game once all are won.
    def story_group
      earned >= ALL ? :post : earned + 1
    end

    # The lines of the Guide's Quests: each side quest once it's started and until it's done, so none is given away.
    def side_rows
      data[:quests].filter_map { |name, trackers, side| quest_row(name, trackers, true) if side }
    end

    # The way the arrow takes to the quest's current step (a Guide line's `way`), or nil while it isn't under way
    # (`unstarted`: or its first step): how another part of the pack leads to a quest (a Department Store floor to the
    # sticker it wants).
    def quest_way(name, unstarted: false)
      found = data && data[:quests].find { |quest, _, _| quest == name }
      row = found && quest_row(*found, unstarted: unstarted)
      row && row.way
    end

    def forget
      @data = @floors = nil
    end

    def earned
      $Trainer ? $Trainer.numbadges : 0
    end

    # The groups the player may look at, in order: 0 (before the first badge) up to the next badge, then :post.
    def groups
      last = [earned + 1, ALL].min
      list = (0..last).to_a
      list << :post if earned >= ALL
      list
    end

    def group_of(entry)
      entry.after == "post-game" ? :post : entry.badges
    end

    # Whether a list for `group` holds what's under `other`: its own, or for :current every badge the player has.
    def holds?(group, other)
      return other == group unless group == :current
      other == :post ? earned >= ALL : other <= earned
    end

    def title(group)
      return _INTL("All current") if group == :current
      return _INTL("Post-game") if group == :post
      return _INTL("Before the first badge") if group == 0
      badge, leader = data[:badges][group - 1]
      _INTL("{1}: {2} Badge ({3})", group, badge, leader)
    end

    # The badge's name alone, for a screen's title beside its list's name (the full title runs into BACK).
    def short(group)
      return _INTL("All current") if group == :current
      return _INTL("Post-game") if group == :post
      return _INTL("Start") if group == 0
      data[:badges][group - 1][0]
    end

    def next_badge?(group)
      group.is_a?(Integer) && group == earned + 1
    end

    # [label, rows] for each kind the group has, in KINDS order. :current is every badge the player has, together.
    def categories(group)
      rows = Hash.new { |h, k| h[k] = [] }
      data[:entries].each do |entry|
        next unless holds?(group, group_of(entry))
        row = row_for(entry)
        rows[entry.kind] << row if row
      end
      rows[:tutor] = tutors(rows[:tutor])
      rows[:item] = one_line_each(rows[:item]) if group == :current
      badges = group == :current ? (1..[earned, ALL].min).to_a : [group].grep(Integer)
      badges.each { |badge| rows[:field].concat(field_moves(badge)) }
      cap = level_cap(group == :current ? earned : group) if group.is_a?(Integer) || group == :current
      rows[:cap] << cap if cap
      KINDS.filter_map { |kind, label| [_INTL(label), rows[kind]] unless rows[kind].empty? }
    end

    # Every row of the groups the player may look at whose words hold `query` (any case), with the badge it's under.
    def search(query)
      words = query.to_s.strip.downcase
      return [] if words.empty?
      groups.flat_map do |group|
        categories(group).flat_map do |label, rows|
          rows.select { |row| text_of(row).downcase.include?(words) }.map do |row|
            Row.new(text: row.text, detail: ["#{title(group)} · #{label}"] + row.detail, done: row.done,
                    goods: row.goods, move: row.move, item: row.item, way: row.way)
          end
        end
      end
    end

    def text_of(row)
      ([row.text] + row.detail + (row.goods || []).map(&:text)).join(" ")
    end

    # A move's details as the running game has them: [label, value] lines, then its description.
    def move_info(move)
      data = $cache.moves[move]
      return [[], nil] unless data
      power = field(data, :basedamage).to_i
      accuracy = field(data, :accuracy).to_i
      category = field(data, :category)
      lines = [[_INTL("Type"), type_name(field(data, :type))],
               [_INTL("Category"), category ? _INTL(category.to_s.capitalize) : "---"],
               [_INTL("Power"), power > 1 ? power.to_s : power == 1 ? "???" : "---"],
               [_INTL("Accuracy"), accuracy > 0 ? accuracy.to_s : "---"],
               [_INTL("PP"), field(data, :maxpp) ? field(data, :maxpp).to_s : "---"]]
      [lines, field(data, :desc)]
    end

    # An item's details as the running game has them: [label, value] lines (how many the player has, its price), its
    # description, then every place it can be got among the badges shown, as [badge, entry].
    def item_info(key)
      data = item(key)
      return [[], nil, []] unless data
      price = field(data, :price).to_i
      lines = [[_INTL("In your bag"), $PokemonBag ? $PokemonBag.pbQuantity(key).to_s : "0"]]
      lines << [_INTL("Price"), "$#{price}"] if price > 0
      desc = respond_to?(:getItemDescription, true) ? getItemDescription(key) : field(data, :desc)
      shown = groups
      places = self.data[:entries].filter_map do |entry|
        group = group_of(entry)
        [group, entry] if entry.kind == :item && entry.key == key && shown.include?(group)
      end
      [lines, desc, places]
    end

    # "3: Cocoon: Onyx Arcade", a place an item can be got, for its page.
    def place_line(group, entry)
      Row.new(text: "#{short(group)}: #{entry.place}", detail: lines(entry), next: next_badge?(group))
    end

    private

    # A tracker's value in the save: a switch counts 1 once on.
    def flag(tracker)
      kind, id = tracker
      return ($game_switches && $game_switches[id]) ? 1 : 0 if kind == :switch
      value = $game_variables ? $game_variables[id] : 0
      value.is_a?(Integer) ? value : 0
    end

    def row_for(entry)
      case entry.kind
      when :area
        Row.new(text: entry.key, detail: [after_line(entry)].compact)
      when :tm
        move = item(entry.key) && pbGetTM(entry.key)   # the game's own lookup, which follows a randomized game
        return nil unless move && $cache.moves[move]
        Row.new(text: "#{getItemName(entry.key)} #{getMoveName(move)}", detail: lines(entry), done: owned?(entry.key),
                move: move, way: way(entry, getItemName(entry.key), needle: ":#{entry.key}", item: entry.key))
      when :tutor
        return nil unless $cache.moves[entry.key]
        known = $Trainer && $Trainer.tutorlist ? $Trainer.tutorlist.include?(entry.key) : false
        detail = [entry.note, after_line(entry), known ? _INTL("Already unlocked") : nil].compact
        Row.new(text: getMoveName(entry.key), detail: detail, done: known, tutor: entry.place, at: entry.extra,
                move: entry.key, way: way(entry, entry.place || getMoveName(entry.key)))
      when :item
        return nil unless item(entry.key)
        Row.new(text: getItemName(entry.key), detail: lines(entry), done: owned?(entry.key), item: entry.key,
                way: way(entry, getItemName(entry.key), needle: ":#{entry.key}", item: entry.key))
      when :trade
        trade_row(entry)
      when :service
        service_row(entry)
      when :shop
        Row.new(text: entry.key, detail: lines(entry), goods: goods(entry.extra), way: way(entry, entry.key))
      when :floor
        name = _INTL("Department Store {1}", entry.key)
        Row.new(text: name, detail: lines(entry), goods: goods(entry.extra.map { |key| [key, nil] }),
                way: way(entry, name))
      when :mining
        Row.new(text: entry.key, detail: [_INTL("Mining spots: {1}", entry.extra), after_line(entry)].compact,
                way: way(entry, _INTL("Mining spot"), needle: "pbMiningGame"))
      end
    end

    def lines(entry)
      [entry.place, entry.note, after_line(entry)].compact
    end

    # What the arrow needs to lead to an entry's map events, or nil when it has none or the arrow isn't installed.
    # `needle` is what a page that hands it over holds, so a used-up one is passed by.
    # Anything found only on a Department Store floor (the floor itself, or what its counters sell) is led to the
    # key that opens that floor when the elevator won't go there yet.
    def way(entry, name, needle: nil, item: nil)
      return nil unless defined?(GuideArrow) && entry.spots && !entry.spots.empty?
      found = { name: name, spots: entry.spots, needle: needle, item: item }
      level = floor_of(entry.spots)
      found[:instead] = -> { floor_key(level) } if level
      found
    end

    # The lowest Department Store floor whose counters hold every one of these spots, counted from 2F as 0: the
    # elevator's menu offers a floor once the sticker count reaches it (checked on the game's maps).
    def floor_of(spots)
      @floors ||= data[:entries].select { |entry| entry.kind == :floor && entry.spots }
      @floors.index { |floor| (spots - floor.spots).empty? }
    end

    # What opens that floor while it's shut: the Membership Card, which the elevator asks for first, then the
    # stickers; nil once it's open, so a floor that's open but out of reach still says there's no way.
    def floor_key(level)
      unless owned?(:MEMBERSHIPCARD)
        card = data[:entries].find { |entry| entry.kind == :item && entry.key == :MEMBERSHIPCARD }
        return card && card.spots && { name: getItemName(:MEMBERSHIPCARD), spots: card.spots, needle: ":MEMBERSHIPCARD",
                         item: :MEMBERSHIPCARD }
      end
      _, trackers = data[:quests].find { |quest, _, _| quest == STICKERS }
      tally = trackers && trackers.find { |tracker| tracker[6] }
      return nil if tally.nil? || flag(tally) >= level
      quest_way(STICKERS, unstarted: true)
    end

    # "Greg: Bibarel for Munna", where and what's swapped below; several given (the game picks one) open as a list.
    def trade_row(entry)
      wants, gives, egg = entry.extra
      wanted = wants.empty? ? _INTL("any Pokémon") : wants.map { |species| mon_name(species) }.join(" / ")
      given = gives.map { |mon| mon_name(*mon) }
      got = given.size == 1 ? given.first : _INTL("one of {1}", given.size)
      got = _INTL("{1} (Egg)", got) if egg
      detail = [entry.place, _INTL("Wants {1}", wanted),
                given.size == 1 ? _INTL("Gives {1}", got) : _INTL("Gives one of: {1}", given.join(", ")),
                after_line(entry)].compact
      Row.new(text: _INTL("{1}: {2} for {3}", entry.key, wanted, got), detail: detail,
              goods: given.size > 1 ? given.map { |name| Row.new(text: name, detail: []) } : nil,
              way: way(entry, entry.key, needle: "pbStartTrade"))
    end

    # "Move Relearner", or "Form changer (Rotom)" where only some species may use it; what it does, what it costs and
    # where below.
    def service_row(entry)
      species, costs = entry.extra
      name = species.empty? ? entry.key : _INTL("{1} ({2})", entry.key, species.map { |s| mon_name(s) }.join(" / "))
      paid = costs.map do |key, count|
        next "$#{count}" if key == :money
        thing = item(key) ? getItemName(key) : key.to_s.capitalize
        count == 1 ? "1 #{thing}" : "#{count} #{thing.end_with?('s') ? thing : "#{thing}s"}"
      end
      cost = paid.empty? ? nil : _INTL("Costs {1}", paid.join(_INTL(" or ")))
      Row.new(text: name, detail: [entry.place, entry.note, cost, after_line(entry)].compact, way: way(entry, name))
    end

    def mon_name(species, form = 0)
      name = respond_to?(:getMonName, true) ? getMonName(species, form) : nil
      name.to_s.empty? ? species.to_s.capitalize : name
    end

    # All current's items: one line per item, the first place it's got, with how many more there are (its page lists
    # them all).
    def one_line_each(rows)
      rows.group_by(&:item).map do |_, same|
        first = same.first
        next first if same.size == 1
        more = same.size == 2 ? _INTL("And 1 more place") : _INTL("And {1} more places", same.size - 1)
        Row.new(text: first.text, detail: first.detail + [more], done: first.done, item: first.item)
      end
    end

    # Move tutors as the player meets them: one line per tutor, which opens the moves it teaches.
    def tutors(moves)
      moves.group_by(&:tutor).map do |tutor, list|
        detail = [list.first.at, _INTL("Teaches {1}", list.map(&:text).join(", "))].compact
        Row.new(text: tutor || _INTL("Move tutor"), detail: detail, goods: list, done: list.all?(&:done),
                way: list.first.way)
      end
    end

    def after_line(entry)
      return nil unless entry.after && entry.after != "post-game"
      _INTL("Comes {1}", entry.after)
    end

    # A shop's or floor's stock: items by their name in the game, anything else (coins, Pokémon) as the guide wrote it.
    def goods(list)
      list.filter_map do |key, price|
        name = key.is_a?(Symbol) ? (item(key) ? getItemName(key) : nil) : key
        next unless name
        Row.new(text: price ? "#{name} - #{price}" : name, detail: [], done: key.is_a?(Symbol) && owned?(key),
                move: key.is_a?(Symbol) ? tm_move(key, name) : nil, item: key.is_a?(Symbol) ? key : nil)
      end
    end

    def item(key)
      $cache.items[key]
    end

    # The move a TM or HM in a shop teaches (Reborn's are named "TM94", "TMX1"), or nil for any other item.
    def tm_move(key, name)
      return nil unless name.match?(/\ATMX?\d/)
      move = pbGetTM(key)
      move if move && $cache.moves[move]
    end

    # A move's value by name; nil when this game's move data has no such field.
    def field(data, name)
      return data.send(name) if data.respond_to?(name)
      data.respond_to?(:get) ? data.get(name) : nil
    end

    def type_name(type)
      return "---" unless type
      name = respond_to?(:getTypeName, true) ? getTypeName(type) : nil
      name.to_s.empty? ? type.to_s.capitalize : name
    end

    def owned?(key)
      $PokemonBag ? $PokemonBag.pbQuantity(key) > 0 : false
    end

    def field_moves(group)
      FIELD_MOVES.filter_map do |move, setting|
        next unless Object.const_defined?(setting) && Object.const_get(setting) == group && $cache.moves[move]
        Row.new(text: getMoveName(move), detail: [_INTL("Usable outside battle from this badge")], move: move)
      end
    end

    def level_cap(group)
      return nil unless defined?(LEVELCAPS) && LEVELCAPS[group]
      Row.new(text: _INTL("Lv. {1}", LEVELCAPS[group]), detail: [_INTL("The highest level that obeys and gains experience")])
    end
  end
end

# The screen: a list at a time (badges, a badge's categories, a category's lines, a shop's stock), the picked line's
# details below. Up/Down move, A opens, B goes back (to the Pokégear from the badge list).
class Scene_BadgeUnlocks
  TOP = 40          # the first line's y, under the title
  LINE = 28
  LINES = 8
  TITLE_W = 380     # the BACK badge fills the top right corner
  ROW_W = 450       # a line's room, left of its ">"
  MORE_Y = 266      # "More below", under the last line
  DETAIL_Y = 284    # the details' first line
  DETAIL_LINES = 4
  WHITE = Color.new(248, 248, 248)
  SHADOW = Color.new(40, 40, 40)
  GOLD = Color.new(248, 208, 80)
  GREY = Color.new(160, 160, 168)
  PICKED = Color.new(255, 255, 255, 48)

  View = Struct.new(:title, :rows, :index, :top, :empty, :way)   # way: the opening line's, shown from any line in it

  def initialize(return_index = 0)
    @return_index = return_index
  end

  def main
    @viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    @viewport.z = 99999
    @sprites = {}
    @sprites["background"] = IconSprite.new(0, 0, @viewport)
    @sprites["background"].setBitmap("Graphics/Pictures/Pokegear/pokegearbg")
    @sprites["text"] = BitmapSprite.new(Graphics.width, Graphics.height, @viewport)
    @views = [badge_view]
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
    view = @views.last
    if Input.trigger?(Input::B)
      pbPlayCancelSE()
      @views.pop
      return $scene = Scene_Pokegear.new(@return_index) if @views.empty?
      refresh
    elsif Input.trigger?(Input::C)
      row = view.rows[view.index]
      opened = row && open(row)
      return unless opened
      pbPlayDecisionSE()
      @views << opened
      refresh
    elsif Input.trigger?(Input::Y) && defined?(GuideArrow)   # the registered-item button, as the player has it bound
      way = picked_way(view)
      return unless GuideArrow.active? || way
      pbPlayDecisionSE()
      way_button(way)
      refresh
    elsif Input.repeat?(Input::DOWN) && view.rows.size > 1
      move(view, 1)
    elsif Input.repeat?(Input::UP) && view.rows.size > 1
      move(view, -1)
    end
  end

  private

  # Stops the arrow, whatever line is picked, so it can be stopped the moment the Guide opens; otherwise shows the
  # way to the line's places.
  def way_button(way)
    return GuideArrow.stop if GuideArrow.active?
    GuideArrow.start(way[:name], way[:spots], needle: way[:needle], item: way[:item], near: way[:near] || false,
                     done: way[:done], instead: way[:instead])
  end

  # The way the button shows from here: the picked line's own, else that of the line this list was opened from (a
  # TM's details, a shop's stock, an item opened from that stock).
  def picked_way(view)
    row = view.rows[view.index]
    (row && row.way) || view.way
  end

  # The first line under the list, so it's never cut off: what the arrow is showing and how to stop it, or that the
  # button can show the way from here.
  def way_hint(view)
    return nil unless defined?(GuideArrow)
    return _INTL("Showing the way to {1}: your registered-item button stops it.", GuideArrow.target.name) if GuideArrow.active?
    _INTL("Your registered-item button shows the way here.") if picked_way(view)
  end

  def badge_view
    data = BadgeUnlocks.data
    return View.new(_INTL("Guide"), [], 0, 0, _INTL("The guide's lists are missing: install the pack again.")) unless data
    rows = []
    rows << BadgeUnlocks::Row.new(text: _INTL("Search"), detail: [_INTL("Find anything in the badges shown here")],
                                  open: -> { search_view })
    quests = BadgeUnlocks.side_rows
    rows << BadgeUnlocks::Row.new(text: _INTL("Quests ({1})", quests.size),
                                  detail: [_INTL("Side quests you've started, and the Department Store stickers")],
                                  open: lambda {
                                    View.new(_INTL("Quests"), BadgeUnlocks.side_rows, 0, 0,
                                             _INTL("No side quest under way. One shows here once you start it."))
                                  })
    rows << BadgeUnlocks::Row.new(text: BadgeUnlocks.title(:current),
                                  detail: [_INTL("Everything the badges you have open up, together")],
                                  open: -> { category_view(:current) })
    before = rows.size
    BadgeUnlocks.groups.each do |group|
      detail = BadgeUnlocks.next_badge?(group) ? [_INTL("Your next badge")] : []
      detail << _INTL("The main story's next step is here") if group == BadgeUnlocks.story_group
      rows << BadgeUnlocks::Row.new(text: BadgeUnlocks.title(group), detail: detail,
                                    next: BadgeUnlocks.next_badge?(group), open: -> { category_view(group) })
    end
    newest = BadgeUnlocks.groups.index([BadgeUnlocks.earned, BadgeUnlocks::ALL].min) || 0
    view = View.new(_INTL("Guide"), rows, newest + before, 0)
    view.top = [view.index - Scene_BadgeUnlocks::LINES + 1, 0].max
    view
  end

  # A badge's lists by kind; the badge the player is working towards starts with the main story's step.
  def category_view(group)
    rows = BadgeUnlocks.categories(group).map do |label, list|
      BadgeUnlocks::Row.new(text: _INTL("{1} ({2})", label, list.size), detail: [],
                            open: -> { View.new(_INTL("{1}: {2}", BadgeUnlocks.short(group), label), list, 0, 0) })
    end
    story = group == BadgeUnlocks.story_group && BadgeUnlocks.story_row
    rows.unshift(story) if story
    View.new(BadgeUnlocks.title(group), rows, 0, 0, _INTL("Nothing new with this badge."))
  end

  def search_view
    query = pbEnterText(_INTL("Search the guide"), 0, 20)
    return nil if query.to_s.strip.empty?
    View.new(_INTL("Search: {1}", query.strip), BadgeUnlocks.search(query), 0, 0, _INTL("Nothing found."))
  end

  # The list a line opens: its own (badges, categories, search), a shop's or floor's stock, or a move's details.
  def open(row)
    view = opened_view(row)
    view.way ||= row.way || @views&.last&.way if view   # an item in a shop's stock: still the shop
    view
  end

  def opened_view(row)
    return row.open.call if row.open
    return View.new(row.text, row.goods, 0, 0, _INTL("Nothing listed.")) if row.goods
    return move_view(row.move) if row.move
    return item_view(row.item) if row.item
    nil
  end

  # An item's count in the bag and price, its description below, then every place to get it in the badges shown.
  def item_view(key)
    lines, desc, places = BadgeUnlocks.item_info(key)
    rows = lines.map { |label, value| BadgeUnlocks::Row.new(text: "#{label}: #{value}", detail: [desc].compact) }
    rows.concat(places.map { |group, entry| BadgeUnlocks.place_line(group, entry) })
    View.new(getItemName(key), rows, 0, 0, _INTL("This game has no such item."))
  end

  # A move's type, category, power, accuracy and PP, one a line, its description below whichever is picked.
  def move_view(move)
    lines, desc = BadgeUnlocks.move_info(move)
    rows = lines.map { |label, value| BadgeUnlocks::Row.new(text: "#{label}: #{value}", detail: [desc].compact) }
    View.new(getMoveName(move), rows, 0, 0, _INTL("This game has no such move."))
  end

  def move(view, by)
    pbPlayCursorSE()
    view.index = (view.index + by) % view.rows.size
    view.top = view.index if view.index < view.top
    view.top = view.index - LINES + 1 if view.index >= view.top + LINES
    refresh
  end

  def refresh
    view = @views.last
    bitmap = @sprites["text"].bitmap
    bitmap.clear
    title(bitmap, view.title)
    pbSetSystemFont(bitmap)
    text = []
    if view.rows.empty?
      text << [view.empty || "", Graphics.width / 2, Graphics.height / 2 - 16, 2, WHITE, SHADOW]
      pbDrawTextPositions(bitmap, text)
      return details(bitmap, [way_hint(view)].compact, [])
    end
    small = []
    view.rows[view.top, LINES].each_with_index do |row, i|
      y = TOP + i * LINE
      picked = view.top + i == view.index
      bitmap.fill_rect(8, y + 2, Graphics.width - 16, LINE - 2, PICKED) if picked
      color = row.next ? GOLD : (row.done ? GREY : WHITE)
      fits = bitmap.text_size(row.text).width <= ROW_W
      (fits ? text : small) << [row.text, 20, fits ? y : y + 4, 0, color, SHADOW]   # long shop names: small font
      text << [">", Graphics.width - 20, y, 1, WHITE, SHADOW] if row.open || row.goods || row.move || row.item
    end
    pbDrawTextPositions(bitmap, text)
    small << [_INTL("More below"), Graphics.width / 2, MORE_Y, 2, GOLD, SHADOW] if view.top + LINES < view.rows.size
    row = view.rows[view.index]
    lines = row.detail.dup
    if row.done && !row.detail.include?(_INTL("Already unlocked"))
      lines.unshift(row.goods ? _INTL("All unlocked") : _INTL("You have this"))
    end
    details(bitmap, [way_hint(view)].compact + lines, small)
  end

  def details(bitmap, lines, small)
    pbSetSmallFont(bitmap)
    wrapped = lines.flat_map { |line| wrap(bitmap, line, Graphics.width - 40) }
    wrapped.first(DETAIL_LINES).each_with_index { |line, i| small << [line, 20, DETAIL_Y + i * 22, 0, WHITE, SHADOW] }
    pbDrawTextPositions(bitmap, small)
  end

  # The title, in the small font when the big one would run into the background's BACK badge (long shop names).
  def title(bitmap, words)
    pbSetSystemFont(bitmap)
    pbSetSmallFont(bitmap) if bitmap.text_size(words).width > TITLE_W
    pbDrawTextPositions(bitmap, [[words, 12, 6, 0, WHITE, SHADOW]])
  end

  # A detail line broken into lines that fit `width` in the bitmap's font (the guides' locations can run long).
  def wrap(bitmap, line, width)
    lines = [""]
    line.split(" ").each do |word|
      fits = lines.last.empty? ? word : "#{lines.last} #{word}"
      if lines.last.empty? || bitmap.text_size(fits).width <= width
        lines[-1] = fits
      else
        lines << word
      end
    end
    lines
  end
end

RebornSettings.add(:unlocks, "Guide", "A Guide button in the Pokégear: what each badge opens up, with search.")
RebornPokegear.add(:unlocks, BadgeUnlocks::LABEL,
                   shown: -> { RebornSettings.on?(:unlocks) }, open: ->(index) { $scene = Scene_BadgeUnlocks.new(index) })
