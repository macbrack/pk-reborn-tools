# Unlocks: a Pokégear guide to what each badge opens up. Under each badge: the new areas, field moves, the level cap,
# TMs, move tutors and their moves, items worth knowing (evolution items, Mega Stones, Z-Crystals, held items, mints),
# shops, Department Store floors and mining spots, plus a search over all of it.
#
# Spoilers: only the badges the player has and the next one are shown or searched; the post-game once they have all
# eighteen. The lists are built ahead of time by tools/unlocks.rb into patch/Data/badge_unlocks.rb (read the first
# time the screen opens); what the player owns, the tutor moves they've unlocked, field moves and level caps come from
# their game.
module BadgeUnlocks
  LABEL = "Unlocks"
  FILE = "patch/Data/badge_unlocks.rb"
  ALL = 18
  # A field move's badge, by the game's own setting (Scripts/Reborn/Settings.rb).
  FIELD_MOVES = [[:CUT, :BADGEFORCUT], [:FLASH, :BADGEFORFLASH], [:ROCKSMASH, :BADGEFORROCKSMASH],
                 [:STRENGTH, :BADGEFORSTRENGTH], [:SURF, :BADGEFORSURF], [:DIVE, :BADGEFORDIVE],
                 [:WATERFALL, :BADGEFORWATERFALL], [:FLY, :BADGEFORFLY], [:ROCKCLIMB, :BADGEFORROCKCLIMB]].freeze
  KINDS = [[:area, "New areas"], [:field, "Field moves"], [:cap, "Level cap"], [:tm, "TMs"], [:tutor, "Move tutors"],
           [:item, "Items"], [:shop, "Shops"], [:floor, "Department Store"], [:mining, "Mining spots"]].freeze

  # One line of a list. `detail` is shown below the list for the line picked; `goods` opens as a list of its own;
  # `done` marks what the player already has (a TM or item in the bag, a tutor move unlocked; a tutor when every move
  # is); `next` the next badge; `tutor` where a tutor move is taught.
  Row = Struct.new(:text, :detail, :done, :goods, :open, :next, :tutor, keyword_init: true)
  Entry = Struct.new(:badges, :kind, :key, :place, :note, :extra, :after)

  class << self
    # The built lists, or nil when the file is missing (the screen says so).
    def data
      return @data if defined?(@data) && @data
      return nil unless File.exist?(FILE)
      raw = eval(File.read(FILE, encoding: "utf-8"), TOPLEVEL_BINDING, FILE)
      @data = { badges: raw[:badges], entries: raw[:entries].map { |fields| Entry.new(*fields) } }
    end

    def forget
      @data = nil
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

    def title(group)
      return _INTL("Post-game") if group == :post
      return _INTL("Before the first badge") if group == 0
      badge, leader = data[:badges][group - 1]
      _INTL("{1}: {2} Badge ({3})", group, badge, leader)
    end

    # The badge's name alone, for a screen's title beside its list's name (the full title runs into BACK).
    def short(group)
      return _INTL("Post-game") if group == :post
      return _INTL("Start") if group == 0
      data[:badges][group - 1][0]
    end

    def next_badge?(group)
      group.is_a?(Integer) && group == earned + 1
    end

    # [label, rows] for each kind the group has, in KINDS order.
    def categories(group)
      rows = Hash.new { |h, k| h[k] = [] }
      data[:entries].each do |entry|
        next unless group_of(entry) == group
        row = row_for(entry)
        rows[entry.kind] << row if row
      end
      rows[:tutor] = tutors(rows[:tutor])
      if group.is_a?(Integer)
        rows[:field].concat(field_moves(group))
        cap = level_cap(group)
        rows[:cap] << cap if cap
      end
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
                    goods: row.goods)
          end
        end
      end
    end

    def text_of(row)
      ([row.text] + row.detail + (row.goods || []).map(&:text)).join(" ")
    end

    private

    def row_for(entry)
      case entry.kind
      when :area
        Row.new(text: entry.key, detail: [after_line(entry)].compact)
      when :tm
        move = item(entry.key) && pbGetTM(entry.key)   # the game's own lookup, which follows a randomized game
        return nil unless move && $cache.moves[move]
        Row.new(text: "#{getItemName(entry.key)} #{getMoveName(move)}", detail: lines(entry), done: owned?(entry.key))
      when :tutor
        return nil unless $cache.moves[entry.key]
        known = $Trainer && $Trainer.tutorlist ? $Trainer.tutorlist.include?(entry.key) : false
        detail = [entry.note, after_line(entry), known ? _INTL("Already unlocked") : nil].compact
        Row.new(text: getMoveName(entry.key), detail: detail, done: known, tutor: entry.place)
      when :item
        return nil unless item(entry.key)
        Row.new(text: getItemName(entry.key), detail: lines(entry), done: owned?(entry.key))
      when :shop
        Row.new(text: entry.key, detail: lines(entry), goods: goods(entry.extra))
      when :floor
        Row.new(text: _INTL("Department Store {1}", entry.key), detail: lines(entry),
                goods: goods(entry.extra.map { |key| [key, nil] }))
      when :mining
        Row.new(text: entry.key, detail: [_INTL("Mining spots: {1}", entry.extra), after_line(entry)].compact)
      end
    end

    def lines(entry)
      [entry.place, entry.note, after_line(entry)].compact
    end

    # Move tutors as the player meets them: one line per tutor, which opens the moves it teaches.
    def tutors(moves)
      moves.group_by(&:tutor).map do |tutor, list|
        Row.new(text: tutor || _INTL("Move tutor"), detail: [_INTL("Teaches {1}", list.map(&:text).join(", "))], goods: list,
                done: list.all?(&:done))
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
        Row.new(text: price ? "#{name} - #{price}" : name, detail: [], done: key.is_a?(Symbol) && owned?(key))
      end
    end

    def item(key)
      $cache.items[key]
    end

    def owned?(key)
      $PokemonBag ? $PokemonBag.pbQuantity(key) > 0 : false
    end

    def field_moves(group)
      FIELD_MOVES.filter_map do |move, setting|
        next unless Object.const_defined?(setting) && Object.const_get(setting) == group && $cache.moves[move]
        Row.new(text: getMoveName(move), detail: [_INTL("Usable outside battle from this badge")])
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

  View = Struct.new(:title, :rows, :index, :top, :empty)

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
    elsif Input.repeat?(Input::DOWN) && view.rows.size > 1
      move(view, 1)
    elsif Input.repeat?(Input::UP) && view.rows.size > 1
      move(view, -1)
    end
  end

  private

  def badge_view
    data = BadgeUnlocks.data
    return View.new(_INTL("Unlocks"), [], 0, 0, _INTL("The Unlocks lists are missing: install the pack again.")) unless data
    rows = [BadgeUnlocks::Row.new(text: _INTL("Search"), detail: [_INTL("Find anything in the badges shown here")],
                                  open: -> { search_view })]
    BadgeUnlocks.groups.each do |group|
      detail = BadgeUnlocks.next_badge?(group) ? [_INTL("Your next badge")] : []
      rows << BadgeUnlocks::Row.new(text: BadgeUnlocks.title(group), detail: detail,
                                    next: BadgeUnlocks.next_badge?(group), open: -> { category_view(group) })
    end
    newest = BadgeUnlocks.groups.index([BadgeUnlocks.earned, BadgeUnlocks::ALL].min) || 0
    view = View.new(_INTL("Unlocks"), rows, newest + 1, 0)
    view.top = [view.index - Scene_BadgeUnlocks::LINES + 1, 0].max
    view
  end

  def category_view(group)
    rows = BadgeUnlocks.categories(group).map do |label, list|
      BadgeUnlocks::Row.new(text: _INTL("{1} ({2})", label, list.size), detail: [],
                            open: -> { View.new(_INTL("{1}: {2}", BadgeUnlocks.short(group), label), list, 0, 0) })
    end
    View.new(BadgeUnlocks.title(group), rows, 0, 0, _INTL("Nothing new with this badge."))
  end

  def search_view
    query = pbEnterText(_INTL("Search unlocks"), 0, 20)
    return nil if query.to_s.strip.empty?
    View.new(_INTL("Search: {1}", query.strip), BadgeUnlocks.search(query), 0, 0, _INTL("Nothing found."))
  end

  # The list a line opens: its own (badges, categories, search), or a shop's or floor's stock.
  def open(row)
    return row.open.call if row.open
    return View.new(row.text, row.goods, 0, 0, _INTL("Nothing listed.")) if row.goods
    nil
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
      return pbDrawTextPositions(bitmap, text)
    end
    small = []
    view.rows[view.top, LINES].each_with_index do |row, i|
      y = TOP + i * LINE
      picked = view.top + i == view.index
      bitmap.fill_rect(8, y + 2, Graphics.width - 16, LINE - 2, PICKED) if picked
      color = row.next ? GOLD : (row.done ? GREY : WHITE)
      fits = bitmap.text_size(row.text).width <= ROW_W
      (fits ? text : small) << [row.text, 20, fits ? y : y + 4, 0, color, SHADOW]   # long shop names: small font
      text << [">", Graphics.width - 20, y, 1, WHITE, SHADOW] if row.open || row.goods
    end
    pbDrawTextPositions(bitmap, text)
    pbSetSmallFont(bitmap)
    small << [_INTL("More below"), Graphics.width / 2, MORE_Y, 2, GOLD, SHADOW] if view.top + LINES < view.rows.size
    row = view.rows[view.index]
    lines = row.detail.dup
    if row.done && !row.detail.include?(_INTL("Already unlocked"))
      lines.unshift(row.goods ? _INTL("All unlocked") : _INTL("You have this"))
    end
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

RebornSettings.add(:unlocks, "Badge Unlocks", "An Unlocks button in the Pokégear: what each badge opens up.")
RebornPokegear.add(:unlocks, BadgeUnlocks::LABEL,
                   shown: -> { RebornSettings.on?(:unlocks) }, open: ->(index) { $scene = Scene_BadgeUnlocks.new(index) })
