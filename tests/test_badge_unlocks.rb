require_relative 'support/game'
require 'tmpdir'

# Stand-ins: the game's item and move data, names, the bag and the trainer.
ItemData = Struct.new(:name, :flags, :desc, :price)
MoveData = Struct.new(:name, :type, :category, :basedamage, :accuracy, :maxpp, :desc)
Cache = Struct.new(:items, :moves)
def getItemName(key); $cache.items[key].name; end
def getMoveName(key); $cache.moves[key].name; end
def pbGetTM(key); $cache.items[key].flags[:tm]; end
def getTypeName(type); type.to_s.capitalize; end
def getMonName(species, form = 0); form.zero? ? species.to_s.capitalize : "#{species.to_s.capitalize} (form #{form})"; end
class Bag; def initialize(have); @have = have; end; def pbQuantity(key); @have.include?(key) ? 1 : 0; end; end
class Trainer
  attr_accessor :numbadges, :tutorlist
  def initialize(badges, tutorlist = []); @numbadges = badges; @tutorlist = tutorlist; end
end
Color = Struct.new(:r, :g, :b, :a)
class Scene_Pokegear; def setup; @buttons = []; end; def checkChoice; end; end
module Graphics; def self.width; 512; end; def self.height; 384; end; end
Size = Struct.new(:width)
class TextBitmap   # 10 pixels a character in the big font, 7 in the small
  attr_accessor :small
  def clear; end
  def fill_rect(*); end
  def text_size(words); Size.new(words.size * (small ? 7 : 10)); end
end
$drawn = []
def pbSetSystemFont(bitmap); bitmap.small = false; end
def pbSetSmallFont(bitmap); bitmap.small = true; end
def pbDrawTextPositions(bitmap, text); text.each { |t| $drawn << [t[0], t[1], t[2], bitmap.small] }; end
BADGEFORCUT = 1
BADGEFORSURF = 3
LEVELCAPS = [20, 25, 35, 40, 45].freeze
def pbPlayDecisionSE; end
def pbUpdateSpriteHash(_sprites); end
# The buttons as the game reads them: the one pressed this frame.
module Input
  B = :b
  C = :c
  Y = :y
  UP = :up
  DOWN = :down
  class << self
    attr_accessor :pressed
    def trigger?(button) = button == pressed
    def repeat?(button) = button == pressed
  end
end

# The Guide arrow as the Guide sees it: started with a line's way, stopped, asked whether it's on.
module GuideArrow
  Target = Struct.new(:name, :spots)
  class << self
    attr_reader :target, :started

    def start(name, spots, **options)
      @target = Target.new(name, spots)
      @started = [name, spots, options]
    end

    def stop = @target = nil
    def active? = !@target.nil?
  end
end

load_core
load_mod('zzzz_badge_unlocks')

class BadgeUnlocksTest < Minitest::Test
  DATA = <<~RUBY
    {
      badges: [["Volt", "Julia"], ["Canopy", "Florinia"], ["Cocoon", "Shelly"], ["Omen", "Shade"]] + [["X", "Y"]] * 14,
      entries: [
        [0, :area, "Grand Hall", nil, nil, nil, nil],
        [1, :area, "Obsidia Ward", nil, nil, nil, nil],
        [1, :tm, :TM57, "Julia's gym", nil, nil, nil, [[38, 4]]],
        [1, :tutor, :SNORE, "OTS Move Tutor 1", "$500", "Onyx Trainers' School", nil],
        [1, :tutor, :BIND, "OTS Move Tutor 1", "$500", "Onyx Trainers' School", nil],
        [1, :item, :FIRESTONE, "The Magma Gang Route", nil, nil, "after Corey"],
        [1, :item, :ALLGENONLY, "Somewhere", nil, nil, nil],
        [1, :shop, "Onyx Arcade", "Onyx Ward", nil, [[:FIRESTONE, 2100], ["Snover", "600 Coins"], [:TM57, 3000]], nil],
        [1, :floor, "2F", "Grand Hall", "Sticker: shows the floor", [:LEFTOVERS], nil],
        [1, :mining, "Grand Stairway", nil, nil, 3, nil],
        [1, :trade, "Greg", "Peridot Ward", nil, [[:BIBAREL], [:MUNNA], false], nil, [[59, 1]]],
        [1, :trade, "Shawn", "Nature Center", nil, [[:TAUROS], [[:TAUROS, 1], [:TAUROS, 2]], true], nil, [[294, 33]]],
        [1, :trade, "Howard", "Calcenon City", nil, [[], [[:ZORUA, 1]], false], nil, [[413, 47], [413, 49]]],
        [1, :service, "Move Relearner", "Onyx Ward", "Teaches old moves", [[], [[:HEARTSCALE, 1], [:HEARTSCALE, 3]]], nil, [[116, 1]]],
        [1, :service, "Groomer", "Central Obsidia Salon", "Raises friendship", [[], [[:money, 1500]]], "after Corey", [[82, 5]]],
        [1, :service, "Form changer", "Glamazonia Salon", "Changes its form", [[:FURFROU, :KELDEO], []], nil, [[101, 8]]],
        [3, :item, :LEFTOVERS, "Neo Onyx Ward", nil, nil, nil],
        [2, :item, :FIRESTONE, "Onyx Arcade", "$2100", nil, nil],
        [18, :tm, :TM02, "Saphira's chest", nil, nil, nil],
        [18, :item, :REDORB, "Aegir Cave", nil, nil, "post-game"],
      ]
    }
  RUBY

  def setup
    @dir = Dir.mktmpdir
    @was = Dir.pwd
    Dir.chdir(@dir)
    FileUtils.mkdir_p('patch/Data')
    File.write(BadgeUnlocks::FILE, DATA)
    BadgeUnlocks.forget
    $cache = Cache.new(
      { TM57: ItemData.new("TM57", { tm: :CHARGEBEAM }), TM02: ItemData.new("TM02", { tm: :DRAGONCLAW }),
        FIRESTONE: ItemData.new("Fire Stone", {}, "Makes certain species of Pokémon evolve.", 2100), LEFTOVERS: ItemData.new("Leftovers", {}),
        REDORB: ItemData.new("Red Orb", {}), HEARTSCALE: ItemData.new("Heart Scale", {}) },
      { CHARGEBEAM: MoveData.new("Charge Beam", :ELECTRIC, :special, 50, 90, 10, "May raise Sp. Atk."), DRAGONCLAW: MoveData.new("Dragon Claw"), SNORE: MoveData.new("Snore"),
        BIND: MoveData.new("Bind"), CUT: MoveData.new("Cut"), SURF: MoveData.new("Surf") })
    $PokemonBag = Bag.new([:TM57])
    $Trainer = Trainer.new(1, [:BIND])
  end

  def teardown
    GuideArrow.stop
    Dir.chdir(@was)
    FileUtils.remove_entry(@dir)
  end

  def category(group, label)
    BadgeUnlocks.categories(group).to_h[label]
  end

  def test_the_badges_had_and_the_next_are_shown_and_the_post_game_only_with_all_eighteen
    assert_equal [0, 1, 2], BadgeUnlocks.groups
    $Trainer.numbadges = 17
    assert_equal (0..18).to_a, BadgeUnlocks.groups
    $Trainer.numbadges = 18
    assert_equal (0..18).to_a + [:post], BadgeUnlocks.groups
  end

  def test_titles_name_the_badge_and_its_leader
    assert_equal ["Before the first badge", "1: Volt Badge (Julia)", "Post-game"],
                 [0, 1, :post].map { |g| BadgeUnlocks.title(g) }
    assert BadgeUnlocks.next_badge?(2)
    refute BadgeUnlocks.next_badge?(1)
  end

  def test_a_badge_lists_its_categories_in_order_with_what_the_player_has
    assert_equal ["New areas", "Field moves", "Level cap", "TMs", "Move tutors", "Trades", "Services", "Items", "Shops",
                  "Department Store",
                  "Mining spots"], BadgeUnlocks.categories(1).map(&:first)
    tm = category(1, "TMs").first
    assert_equal ["TM57 Charge Beam", ["Julia's gym"], true], [tm.text, tm.detail, tm.done]
    tutor = category(1, "Move tutors").first
    assert_equal ["OTS Move Tutor 1", ["Onyx Trainers' School", "Teaches Snore, Bind"], false], [tutor.text, tutor.detail, tutor.done]
    assert_equal [["Snore", false, ["$500"]], ["Bind", true, ["$500", "Already unlocked"]]],
                 tutor.goods.map { |r| [r.text, r.done, r.detail] }
    $Trainer.tutorlist << :SNORE
    assert category(1, "Move tutors").first.done
    assert_equal ["Cut"], category(1, "Field moves").map(&:text)
    assert_equal ["Lv. 25"], category(1, "Level cap").map(&:text)
    assert_equal ["The Magma Gang Route", "Comes after Corey"], category(1, "Items").first.detail
    assert_equal ["Grand Stairway", ["Mining spots: 3"]], category(1, "Mining spots").map { |r| [r.text, r.detail] }.first
  end

  def test_shops_and_floors_open_their_stock_with_prices_as_the_guide_gives_them
    shop = category(1, "Shops").first
    assert_equal ["Fire Stone - 2100", "Snover - 600 Coins", "TM57 - 3000"], shop.goods.map(&:text)
    floor = category(1, "Department Store").first
    assert_equal ["Department Store 2F", ["Leftovers"]], [floor.text, floor.goods.map(&:text)]
  end

  # The lists are built with AllGen; a game without one of its items or moves just doesn't show that line.
  def test_what_the_game_lacks_is_left_out
    assert_equal ["Fire Stone"], category(1, "Items").map(&:text)
  end

  def test_search_finds_names_places_and_stock_only_in_the_badges_shown
    assert_equal ["Onyx Arcade"], BadgeUnlocks.search("snover").map(&:text)
    assert_equal ["OTS Move Tutor 1"], BadgeUnlocks.search("snore").map(&:text)   # a move: its tutor
    found = BadgeUnlocks.search("FIRE stone")
    assert_equal ["Fire Stone", "Onyx Arcade", "Fire Stone"], found.map(&:text)   # each place it's got
    assert_equal ["1: Volt Badge (Julia) · Items", "2: Canopy Badge (Florinia) · Items"],
                 [found.first.detail.first, found.last.detail.first]
    assert_equal ["Department Store 2F"], BadgeUnlocks.search("leftovers").map(&:text)   # not badge 3's Leftovers
    assert_empty BadgeUnlocks.search("Neo Onyx")       # badge 3: two ahead
    assert_empty BadgeUnlocks.search("red orb")        # post-game
    $Trainer.numbadges = 18
    assert_equal ["Red Orb"], BadgeUnlocks.search("red orb").map(&:text)
    assert_empty BadgeUnlocks.search("  ")
  end

  def test_without_the_lists_file_there_is_nothing_to_show
    File.delete(BadgeUnlocks::FILE)
    BadgeUnlocks.forget
    assert_nil BadgeUnlocks.data
  end

  def test_the_shipped_lists_load_and_cover_every_badge
    File.write(BadgeUnlocks::FILE, File.read(File.join(ROOT, BadgeUnlocks::FILE)))
    BadgeUnlocks.forget
    data = BadgeUnlocks.data
    assert_equal 18, data[:badges].size
    assert_equal (0..18).to_a, data[:entries].map(&:badges).uniq.sort
    kinds = BadgeUnlocks::KINDS.map(&:first)
    assert_empty data[:entries].reject { |e| kinds.include?(e.kind) }
    assert_includes data[:entries].map(&:after).uniq, "post-game"
    # Each place spelt one way, so reading and search don't split it.
    names = data[:entries].flat_map { |e| [e.place, (e.key if %i[area mining shop].include?(e.kind))] }.compact.uniq
    split = names.group_by { |n| n.downcase.gsub(/[^a-z0-9]/, "") }.values.select { |v| v.size > 1 }
    assert_empty split
    # One mining line per place and badge.
    mining = data[:entries].select { |e| e.kind == :mining }.map { |e| [e.key, e.badges, e.after] }
    assert_equal mining.uniq, mining
  end

  def test_the_pokegear_has_an_unlocks_button
    scene = Scene_Pokegear.new
    scene.setup
    assert_includes scene.instance_variable_get(:@buttons), "Guide"
  end

  # The screen's lists: Search, then each badge shown, the newest badge picked and the next one marked; a badge opens
  # its categories, a category its lines, a shop its stock.
  def test_the_screen_goes_from_badges_to_categories_to_lines
    scene = Scene_BadgeUnlocks.new(4)
    view = scene.send(:badge_view)
    assert_equal ["Search", "Quests (0)", "All current", "Before the first badge", "1: Volt Badge (Julia)",
                  "2: Canopy Badge (Florinia)"], view.rows.map(&:text)
    assert_equal [4, [false, false, false, false, false, true]], [view.index, view.rows.map { |r| !!r.next }]
    categories = scene.send(:open, view.rows[4])
    assert_equal "1: Volt Badge (Julia)", categories.title
    assert_equal "TMs (1)", categories.rows[3].text
    shops = scene.send(:open, categories.rows[8])   # after Services
    stock = scene.send(:open, shops.rows.first)
    assert_equal ["Onyx Arcade", 3], [stock.title, stock.rows.size]
    assert_equal "Fire Stone", scene.send(:open, stock.rows.first).title   # stock opens its item
    assert_nil scene.send(:open, stock.rows[1])                                 # "Snover": no item
    assert_equal "Charge Beam", scene.send(:open, stock.rows.last).title   # a TM on sale opens its move
  end

  def drawn_screen(view)
    scene = Scene_BadgeUnlocks.new
    scene.instance_variable_set(:@sprites, { "text" => Struct.new(:bitmap).new(TextBitmap.new) })
    scene.instance_variable_set(:@views, [view])
    $drawn = []
    scene.send(:refresh)
    $drawn
  end

  # Long shop names and titles drop to the small font; long details wrap; past eight lines it says there's more.
  def test_the_screen_draws_long_words_so_they_fit
    shop = "Sweet Scent Flowers (Middle) (0-12 Badges) Extra"
    rows = [BadgeUnlocks::Row.new(text: shop, detail: ["word " * 30], goods: [])] +
           (1..9).map { |i| BadgeUnlocks::Row.new(text: "Item #{i}", detail: []) }
    drawn = drawn_screen(Scene_BadgeUnlocks::View.new("A title long enough to reach the back badge", rows, 0, 0))
    assert_includes drawn, ["A title long enough to reach the back badge", 12, 6, true]
    assert_includes drawn, [shop, 20, 44, true]
    assert_includes drawn, ["Item 1", 20, 68, false]
    refute(drawn.any? { |t| t[0] == "Item 9" })
    assert(drawn.any? { |t| t[0] == "More below" })
    details = drawn.select { |t| t[0].start_with?("word") }
    assert_equal [284, 306, 328], details.map { |t| t[2] }
    assert(details.all? { |t| t[0].size * 7 <= 472 })
  end

  def test_the_screen_says_so_when_the_lists_are_missing
    File.delete(BadgeUnlocks::FILE)
    BadgeUnlocks.forget
    view = Scene_BadgeUnlocks.new.send(:badge_view)
    assert_empty view.rows
    assert_match(/missing/, view.empty)
  end

  def test_turned_off_in_the_settings_there_is_no_button
    with_setting(:unlocks, false) { refute_includes RebornPokegear.shown.map(&:first), "Guide" }
    assert_includes RebornPokegear.shown.map(&:first), "Guide"
  end

  # "All current": every badge the player has, together, never the next one; one level cap, the one in force.
  def test_all_current_puts_together_the_badges_the_player_has
    $Trainer = Trainer.new(3)
    current = BadgeUnlocks.categories(:current).to_h
    assert_includes current["New areas"].map(&:text), "Grand Hall"
    assert_includes current["New areas"].map(&:text), "Obsidia Ward"
    assert_equal ["Fire Stone", "Leftovers"], current["Items"].map(&:text)   # one line an item
    assert_equal "And 1 more place", current["Items"].first.detail.last
    assert_equal ["Cut", "Surf"], current["Field moves"].map(&:text)
    assert_equal ["Lv. 40"], current["Level cap"].map(&:text)
    refute current.key?("Post-game")
    $Trainer = Trainer.new(2)
    refute_includes BadgeUnlocks.categories(:current).to_h["Items"].map(&:text), "Leftovers"   # badge 3 is next
    $Trainer = Trainer.new(18)
    assert_includes BadgeUnlocks.categories(:current).to_h["Items"].map(&:text), "Red Orb"
  end

  # Any move opens its details from the game's own move data: TMs, tutor moves, field moves, search results.
  def test_a_move_opens_its_details
    scene = Scene_BadgeUnlocks.new
    tms = category(1, "TMs")
    details = scene.send(:open, tms.first)
    assert_equal "Charge Beam", details.title
    assert_equal ["Type: Electric", "Category: Special", "Power: 50", "Accuracy: 90", "PP: 10"], details.rows.map(&:text)
    assert_equal ["May raise Sp. Atk."], details.rows.first.detail
    tutor = category(1, "Move tutors").first
    assert_equal ["Onyx Trainers' School", "Teaches Snore, Bind"], tutor.detail
    snore = scene.send(:open, scene.send(:open, tutor).rows.first)
    assert_equal ["Snore", "Power: ---", "Category: ---"], [snore.title, snore.rows[2].text, snore.rows[1].text]
    assert_equal "Cut", scene.send(:open, category(1, "Field moves").first).title
    assert_equal "Charge Beam", scene.send(:open, BadgeUnlocks.search("charge").first).title
  end

  def test_a_switched_off_unlocks_setting_keeps_the_guide_off
    File.write(RebornSettings::FILE, "unlocks = off\n")
    RebornSettings.reload
    refute_includes RebornPokegear.shown.map(&:first), "Guide"
  ensure
    File.delete(RebornSettings::FILE) if File.exist?(RebornSettings::FILE)
    RebornSettings.reload
  end

  # Any item opens its description and price from the game's own item data, and how many the player has.
  def test_an_item_opens_its_details
    scene = Scene_BadgeUnlocks.new
    stone = scene.send(:open, category(1, "Items").first)
    assert_equal "Fire Stone", stone.title
    assert_equal ["In your bag: 0", "Price: $2100", "Volt: The Magma Gang Route", "Canopy: Onyx Arcade"],
                 stone.rows.map(&:text)   # every place to get it, in the badges shown
    assert_equal ["Onyx Arcade", "$2100"], stone.rows.last.detail
    assert stone.rows.last.next
    assert_equal ["Makes certain species of Pokémon evolve."], stone.rows.first.detail
    leftovers = scene.send(:open, scene.send(:open, category(1, "Department Store").first).rows.first)
    assert_equal ["Leftovers", ["In your bag: 0"], []], [leftovers.title, leftovers.rows.map(&:text), leftovers.rows.first.detail]
    # badge 3 is two ahead: its Leftovers isn't shown
    assert_equal "Fire Stone", scene.send(:open, BadgeUnlocks.search("fire stone").find { |r| r.text == "Fire Stone" }).title
    $Trainer = Trainer.new(3)
    assert_equal "Leftovers", scene.send(:open, BadgeUnlocks.categories(:current).to_h["Items"].last).title
    assert_equal "Charge Beam", scene.send(:open, category(1, "TMs").first).title   # a TM still opens its move
  end

  # In-game trades: who, what they want and give (an Egg says so; several given open as a list), and where.
  def test_trades_say_what_is_swapped
    trades = category(1, "Trades")
    assert_equal ["Greg: Bibarel for Munna", "Shawn: Tauros for one of 2 (Egg)", "Howard: any Pokémon for Zorua (form 1)"],
                 trades.map(&:text)
    assert_equal ["Peridot Ward", "Wants Bibarel", "Gives Munna"], trades.first.detail
    assert_nil trades.first.goods
    assert_equal ["Tauros (form 1)", "Tauros (form 2)"], trades[1].goods.map(&:text)
    assert_includes trades[1].detail, "Gives one of: Tauros (form 1), Tauros (form 2)"
    assert_equal ["Greg: Bibarel for Munna"], BadgeUnlocks.search("munna").map(&:text)
    assert_equal [[413, 47], [413, 49]], BadgeUnlocks.data[:entries].find { |e| e.key == "Howard" }.spots
  end

  # Services: what each does, what it costs (every way it can be paid for) and where; one only some species may use is
  # named for them. The registered-item button leads to its events.
  def test_services_say_what_they_do_and_cost
    services = category(1, "Services")
    assert_equal ["Move Relearner", "Groomer", "Form changer (Furfrou / Keldeo)"], services.map(&:text)
    assert_equal ["Onyx Ward", "Teaches old moves", "Costs 1 Heart Scale or 3 Heart Scales"], services[0].detail
    assert_equal ["Central Obsidia Salon", "Raises friendship", "Costs $1500", "Comes after Corey"], services[1].detail
    assert_equal ["Glamazonia Salon", "Changes its form"], services[2].detail   # nothing it takes is known
    assert_equal ["Move Relearner"], BadgeUnlocks.search("relearn").map(&:text)
    assert_equal ["Form changer (Furfrou / Keldeo)"], BadgeUnlocks.search("keldeo").map(&:text)
    assert_equal({ name: "Groomer", spots: [[82, 5]], needle: nil, item: nil }, services[1].way)
  end

  STORY = <<~RUBY
    {
      badges: [["Volt", "Julia"]] * 18,
      entries: [],
      quests: [
        ["Main story", [
          [:switch, 30, "Episode 1: Reborn", 1, [[0, "Head to Lower Peridot Ward.", "Lower Peridot Ward", nil, [[37, 1]], true]]],
          [:switch, 62, "Episode 1: Reborn", 1, [[0, "Talk to Julia in Peridot Gym.", "Peridot Gym", nil, [[351, 1]], false]]],
          [:variable, 56, "Episode 2: Reap", 22, [
            [0, "Talk to Victoria in Lower Peridot Ward.", "Lower Peridot Ward", nil, [[37, 100]], false],
            [4, "Head to Obsidia Slums.", "Obsidia Slums", "Obsidia Slums B1F", [[95, 28]], true],
            [12, "Talk to Amaria in Coral Ward.", "Coral Ward", nil, [[97, 10]], false]]]
        ]]
      ]
    }
  RUBY

  def story_line(switches: {}, variables: {}, data: STORY)
    File.write(BadgeUnlocks::FILE, data)
    BadgeUnlocks.forget
    $game_switches = Switches.new
    switches.each { |id, on| $game_switches[id] = on }
    $game_variables = Hash.new(0).merge(variables)
    BadgeUnlocks.story_row
  end

  # The story's line shows the step the save is on: the furthest tracker started, or the next one's first step once
  # that one is done.
  def test_the_story_line_follows_the_save
    assert_equal ["Main story: Lower Peridot Ward", ["Head to Lower Peridot Ward.", "Episode 1: Reborn"]],
                 [story_line.text, story_line.detail]
    assert_equal "Main story: Peridot Gym", story_line(switches: { 30 => true }).text
    assert_equal "Main story: Lower Peridot Ward", story_line(switches: { 30 => true, 62 => true }).text
    row = story_line(switches: { 30 => true, 62 => true }, variables: { 56 => 7 })
    assert_equal ["Main story: Obsidia Slums", ["Head to Obsidia Slums.", "Episode 2: Reap", "Walkthrough: Obsidia Slums B1F"]],
                 [row.text, row.detail]
    assert_equal({ name: "Head to Obsidia Slums", spots: [[95, 28]], needle: nil, near: true }, row.way.except(:done))
    refute row.way[:done].call   # the arrow it starts ends once the story moves past this step
    $game_variables[56] = 12
    assert row.way[:done].call
    assert_equal "Main story: Coral Ward", story_line(variables: { 56 => 12 }).text   # skipped flags don't hold it back
    done = story_line(variables: { 56 => 22 })
    assert_equal ["Main story: done", nil], [done.text, done.way]
    assert_equal "Main story: Peridot Gym", story_line(switches: { 30 => true }, variables: { 56 => "odd" }).text   # not a number: 0
  ensure
    $game_switches = $game_variables = nil
  end

  SIDE = STORY.sub("    ]]\n  ]\n", <<~QUESTS)
    ]],
    ["Police quest", [
      [:variable, 78, nil, 5, [
        [0, "Talk to Officer in Police Station.", "Police Station", nil, [[50, 1]], false],
        [1, "Search around Jasper Ward.", "Jasper Ward", nil, [[60, 2]], true]], "Ask around."]
    ], true],
    ["Department Store stickers", [
      [:variable, 175, nil, 11, [
        [0, "Talk to whoever still has one to give.", nil, nil, [[294, 25], [23, 13]], false, "$game_variables[175]"]],
       "Each opens a floor.", true]
    ], true]
  ]
  QUESTS

  # A side quest shows only while it's under way: not before it starts (so nothing is given away) and not once done.
  # A tally counts instead of naming a place, and its arrow skips givers by the needle.
  def test_side_quests_show_only_while_under_way_and_a_tally_counts
    rows = lambda do |variables|
      story_line(variables: variables, data: SIDE)
      BadgeUnlocks.side_rows
    end
    assert_empty rows.call({})
    police, stickers = rows.call(78 => 2, 175 => 3)
    assert_equal ["Police quest: Jasper Ward", ["Search around Jasper Ward.", "Ask around."]], [police.text, police.detail]
    assert_equal({ name: "Search around Jasper Ward", spots: [[60, 2]], needle: nil, near: true }, police.way.except(:done))
    assert_equal police.way.except(:done), BadgeUnlocks.quest_way("Police quest").except(:done)   # for the arrow's fallbacks
    assert_nil BadgeUnlocks.quest_way("Nothing like it")
    assert_equal ["Department Store stickers: 3 of 11", ["Talk to whoever still has one to give.", "Each opens a floor."]],
                 [stickers.text, stickers.detail]
    assert_equal({ name: "Department Store stickers", spots: [[294, 25], [23, 13]], needle: "$game_variables[175]", near: false },
                 stickers.way.except(:done))
    refute stickers.way[:done].call   # another sticker keeps the arrow going to the next giver
    $game_variables[175] = 4
    refute stickers.way[:done].call
    $game_variables[175] = 11
    assert stickers.way[:done].call   # the last one ends it
    assert_empty rows.call(78 => 5, 175 => 11)
    assert_nil BadgeUnlocks.quest_way("Police quest")   # done
  ensure
    $game_switches = $game_variables = nil
  end

  # Anything only on a Department Store floor the elevator won't go to yet leads to the Membership Card, then to the
  # stickers (even before the first one), as the elevator's menu grows: 2F at 0, one floor more for each sticker.
  # Once the floor is open, nothing: out of reach is then just no way there.
  def test_what_a_shut_floor_holds_leads_to_its_card_or_sticker
    real = File.read(File.join(ROOT, BadgeUnlocks::FILE))
    story_line(variables: {}, data: real)
    $cache.items[:MEMBERSHIPCARD] = ItemData.new("Membership Card", {}, "", 0)
    floors = BadgeUnlocks.data[:entries].select { |e| e.kind == :floor }
    assert_equal %w[2F 3F 4F 5F 6F 7F 8F 9F 10F 11F Penthouse], floors.map(&:key)
    second, sixth = floors[0], floors[4]
    way = BadgeUnlocks.send(:way, sixth, "6F")
    $PokemonBag = Bag.new([])
    card = way[:instead].call   # the elevator asks for the Membership Card before any sticker
    assert_equal ["Membership Card", :MEMBERSHIPCARD, ":MEMBERSHIPCARD"], [card[:name], card[:item], card[:needle]]
    $PokemonBag = Bag.new([:MEMBERSHIPCARD])
    assert_nil BadgeUnlocks.send(:way, second, "2F")[:instead].call   # 2F needs only the card
    sticker = way[:instead].call
    assert_equal BadgeUnlocks::STICKERS, sticker[:name]
    refute_empty sticker[:spots]
    assert_nil BadgeUnlocks.quest_way(BadgeUnlocks::STICKERS)   # not started: the Guide's own Quests keep it hidden
    $game_variables[175] = 3
    refute_nil way[:instead].call
    $game_variables[175] = 4
    assert_nil way[:instead].call   # 6F open
    $game_variables[175] = 0
    stock = BadgeUnlocks.data[:entries].find do |e|
      %i[item tm].include?(e.kind) && e.spots && floors[1..].any? { |f| (e.spots - f.spots).empty? }
    end
    refute_nil BadgeUnlocks.send(:way, stock, stock.key.to_s)[:instead].call   # what only a shut floor sells is shut with it
    refute BadgeUnlocks.send(:way, BadgeUnlocks.data[:entries].find { |e| e.key == :MEMBERSHIPCARD }, "Card").key?(:instead)
  ensure
    $game_switches = $game_variables = nil
  end

  # The shipped side quests: none shows on a fresh save; one started shows its step until it's done.
  def test_the_shipped_side_quests_follow_real_save_values
    real = File.read(File.join(ROOT, BadgeUnlocks::FILE))
    lines = lambda do |variables|
      story_line(variables: variables, data: real)
      BadgeUnlocks.side_rows.map(&:text)
    end
    assert_empty lines.call({})
    assert_equal ["Police quest: Jasper Ward"], lines.call(78 => 1)
    assert_equal ["Police quest: Beryl Library"], lines.call(78 => 5)   # the officers found, the Growlithe still to find
    assert_equal ["Police quest: Jasper Ward"], lines.call(78 => 2, 82 => 3)   # the Growlithe found early: officers first
    assert_equal ["Department Store stickers: 3 of 11"], lines.call(175 => 3)
    assert_equal ["Cresselia quest: New World: Vanhanen Castle"], lines.call(562 => 13)
    assert_empty lines.call(562 => 14)   # done
    sides = BadgeUnlocks.data[:quests].select { |_, _, side| side }
    assert_operator sides.size, :>=, 30
    sides.each { |name, trackers| trackers.each { |t| refute_empty t[4], name } }
  ensure
    $game_switches = $game_variables = nil
  end

  # Side quests have their own Quests list at the top; the main story's step heads the badge the player is working
  # towards (MacLeod: "put quests in their own section, main story can go in the current chapter").
  def test_quests_have_their_own_list_and_the_story_heads_the_next_badge
    story_line(variables: { 78 => 2 }, data: SIDE)
    scene = Scene_BadgeUnlocks.new
    view = scene.send(:badge_view)
    assert_equal ["Search", "Quests (1)", "All current"], view.rows.first(3).map(&:text)
    assert_equal "1: Volt Badge (Julia)", view.rows[view.index].text   # the newest badge stays picked
    quests = view.rows[1].open.call
    assert_equal ["Police quest: Jasper Ward"], quests.rows.map(&:text)
    next_badge = view.rows.find { |row| row.next }
    assert_includes next_badge.detail, "The main story's next step is here"
    chapter = scene.send(:category_view, BadgeUnlocks.story_group)
    assert_equal "Main story: Lower Peridot Ward", chapter.rows.first.text
    refute_equal "Main story: Lower Peridot Ward", scene.send(:category_view, 1).rows.first&.text   # only there
    story_line(data: SIDE)
    assert_equal "Quests (0)", Scene_BadgeUnlocks.new.send(:badge_view).rows[1].text
    assert_equal :post, (BadgeUnlocks.stub(:earned, 18) { BadgeUnlocks.story_group })
  ensure
    $game_switches = $game_variables = nil
  end

  def test_the_shipped_story_covers_every_episode_with_a_place_for_every_step
    File.write(BadgeUnlocks::FILE, File.read(File.join(ROOT, BadgeUnlocks::FILE)))
    BadgeUnlocks.forget
    name, trackers = BadgeUnlocks.data[:quests].first
    assert_equal "Main story", name
    assert_equal (1..19).map { |n| "Episode #{n}:" }, trackers.map { |t| t[2][/\AEpisode \d+:/] }.uniq
    steps = trackers.flat_map { |t| t[4] }
    assert_empty steps.reject { |from, todo, place, _, spots, near| from.is_a?(Integer) && todo.end_with?(".") && place.match?(/[A-Za-z]/) && !spots.empty? && [true, false].include?(near) }
    trackers.each { |t| assert_equal 0, t[4].first[0], t.first(2).inspect }   # a tracker's first step starts at 0
    # Real saves at points the game moves on by counting up, or by a badge between episodes.
    e1 = [30, 31, 33, 36, 37, 46, 47, 48, 49, 55, 58, 59, 61, 62]
    all_e1 = e1.to_h { |id| [id, true] }
    at = ->(switches, variables) { story_line(switches: switches, variables: variables, data: File.read(File.join(ROOT, BadgeUnlocks::FILE))).detail.first }
    assert_equal "Head to Grand Hall.", at.call({ 30 => true, 31 => true }, {})   # the starter scene's switch goes off again
    assert_equal "Search around Yureyu Power Plant.", at.call(all_e1.merge(134 => true), 56 => 22, 77 => 18, 92 => 19, 104 => 28)
    assert_equal "Talk to Shade in Yureyu Power Plant.", at.call(all_e1.merge(134 => true), 104 => 32)
    assert_equal "Talk to the people around Ametrine City.", at.call(all_e1, 193 => 2)
    assert_equal "Talk to Adrienn, Arc and Victoria.", at.call(all_e1.merge(479 => true), 339 => 1)
    assert_match(/\ATalk to people in several places/, at.call(all_e1.merge(479 => true), 339 => 50))   # the errand
    assert_equal "Talk to Adrienn in Coral Gym (renovated).", at.call(all_e1.merge(479 => true), 339 => 55)
    after16 = story_line(switches: all_e1.merge(479 => true), variables: { 339 => 48 }, data: File.read(File.join(ROOT, BadgeUnlocks::FILE)))
    assert_equal "Head to Once Upon a Somewhere.", after16.detail.first   # 48 ends Episode 16; the desert before the castle
    assert_match(/\ATake the desert train from Lower Peridot Ward/, after16.detail[1])
    assert_equal "Leave the Big Top.", at.call(all_e1, 276 => 40)   # Episode 15 ends in a scene played on the way out
    assert_equal "Head to Charous Hall.", at.call(all_e1.merge(658 => true), 475 => 145)   # the Elite Four after Victory Road
    assert_equal "Main story: done", story_line(switches: all_e1.merge(1305 => true), variables: { 552 => 0 },
                                                data: File.read(File.join(ROOT, BadgeUnlocks::FILE))).text   # a rematch
  ensure
    $game_switches = $game_variables = nil
  end

  def guide_scene(*views)
    scene = Scene_BadgeUnlocks.new
    scene.instance_variable_set(:@sprites, { "text" => Struct.new(:bitmap).new(TextBitmap.new) })
    scene.instance_variable_set(:@views, views)
    scene
  end

  def press(scene, button)
    Input.pressed = button
    scene.update
  ensure
    Input.pressed = nil
  end

  # The registered-item button, as the player has it bound, shows the way to the line picked; the lists themselves
  # carry no arrow lines, and opening a line opens only what it always did.
  def test_the_registered_item_button_shows_the_way_from_the_line
    tm = category(1, "TMs").first
    assert_equal({ name: "TM57", spots: [[38, 4]], needle: ":TM57", item: :TM57 }, tm.way)
    assert_nil category(1, "Items").first.way   # no places known: nothing to show
    tms = Scene_BadgeUnlocks::View.new("TMs", category(1, "TMs"), 0, 0)
    scene = guide_scene(Scene_BadgeUnlocks.new.send(:badge_view), tms)
    $drawn = []
    scene.send(:refresh)
    assert_includes $drawn.map(&:first), "Your registered-item button shows the way here."
    press(scene, Input::Y)
    assert_equal ["TM57", [[38, 4]], { needle: ":TM57", item: :TM57, near: false, done: nil, instead: nil }], GuideArrow.started
    assert_equal ["Type: Electric", "Category: Special"], scene.send(:open, tm).rows.first(2).map(&:text)
    shop = category(1, "Shops").first
    assert_equal ["Fire Stone - 2100", "Snover - 600 Coins", "TM57 - 3000"], scene.send(:open, shop).rows.map(&:text)
  end

  # While the arrow runs, the button stops it from any line, so it can be stopped the moment the Guide opens, and
  # every line says so first.
  def test_the_button_stops_the_arrow_from_anywhere_in_the_guide
    GuideArrow.start("Fire Stone", [[7, 2]])
    badges = Scene_BadgeUnlocks.new.send(:badge_view)
    refute_includes badges.rows.map(&:text), "Stop showing the way"
    scene = guide_scene(badges)
    $drawn = []
    scene.send(:refresh)
    details = $drawn.select { |t| t[2] >= Scene_BadgeUnlocks::DETAIL_Y }.map(&:first)
    assert_equal "Showing the way to Fire Stone: your registered-item button stops it.", details.first(2).join(" ")
    press(scene, Input::Y)   # on a badge line, which has no way of its own
    refute GuideArrow.active?
    press(scene, Input::Y)   # stopped, and the badge line has nothing to show
    refute GuideArrow.active?
  end

  # What a line opens shows that line's way from any of its own lines, the hint coming first however long the
  # details run, so the button still works where the "Show the way" line used to be.
  def test_the_button_shows_the_way_from_what_a_line_opens
    tm = category(1, "TMs").first
    tm.detail = ["A long line about where this TM is found that goes on and on " * 4]
    scene = guide_scene(Scene_BadgeUnlocks.new.send(:badge_view))
    details = scene.send(:open, tm)
    scene.instance_variable_get(:@views) << details
    details.index = 2
    $drawn = []
    scene.send(:refresh)
    assert_equal "Your registered-item button shows the way here.",
                 $drawn.find { |t| t[2] == Scene_BadgeUnlocks::DETAIL_Y }.first
    press(scene, Input::Y)
    assert_equal "TM57", GuideArrow.started.first
    GuideArrow.stop
    shop = category(1, "Shops").first
    shop.way = { name: "Onyx Arcade", spots: [[38, 9]] }
    scene = guide_scene(Scene_BadgeUnlocks.new.send(:badge_view))
    stock = scene.send(:open, shop)
    scene.instance_variable_get(:@views) << stock
    item = scene.send(:open, stock.rows.first)
    assert_equal shop.way, item.way   # an item opened from a shop's stock still leads to the shop
  end
end
