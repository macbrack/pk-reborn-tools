require_relative 'support/game'
require 'tmpdir'
require_relative '../tools/unlocks'

# tools/unlocks.rb's own rules, on made-up sheet sections and a made-up walkthrough (the full build needs the game).
class UnlocksToolTest < Minitest::Test
  # Corey and Kiki give no badge, so their sections share a count with the leader after them.
  def test_sheet_sections_count_the_badges_before_them
    assert_equal [0, nil], Unlocks.section('001 - Julia')
    assert_equal [1, nil], Unlocks.section('002 - Florinia')
    assert_equal [2, nil], Unlocks.section('003 - Corey')
    assert_equal [2, 'after Corey'], Unlocks.section('004 - Shelly')
    assert_equal [3, nil], Unlocks.section('005 - Shade')
    assert_equal [4, nil], Unlocks.section('006 - Kiki')
    assert_equal [4, 'after Kiki'], Unlocks.section('007 - Aya')
    assert_equal [14, nil], Unlocks.section('015 - Titania')
    assert_equal [15, nil], Unlocks.section('016 - Amaria')
    assert_equal [17, nil], Unlocks.section('Saphira')
    assert_equal [18, nil], Unlocks.section('019 - Elite 4')
    assert_equal [18, 'post-game'], Unlocks.section('Post-game')
    assert_equal [0, nil], Unlocks.section('Starters')
    assert_nil Unlocks.section('N/A')
    assert_nil Unlocks.section('Eeveelutions')
    assert_equal Unlocks::LEADERS.size, Unlocks::BADGES.size
  end

  def test_names_match_whatever_their_accents_and_spacing
    assert_equal Unlocks.norm('Poké Phial'), Unlocks.norm('POKE PHIAL')
  end

  def test_prices_say_money_only_for_numbers
    assert_equal ['$500', '3 Red Shards', nil], [Unlocks.price(500), Unlocks.price('3 Red Shards'), Unlocks.price(nil)]
  end

  def walkthrough(files)
    Dir.mktmpdir do |root|
      File.write(File.join(root, 'LICENSE'), 'MIT Non-AI Amendment License')
      dir = File.join(root, 'src/_raw/reborn')
      FileUtils.mkdir_p(dir)
      names = (1..19).map { |n| format('main_ep_%02d.md', n) } + (1..9).map { |n| format('post_ep_%02d.md', n) }
      names.each { |n| File.write(File.join(dir, n), files[n] || '') }
      walk = Unlocks::Walkthrough.new(dir)
      assert_equal 'MIT Non-AI Amendment License', walk.license   # its notice goes in the built file
      yield walk
    end
  end

  def all_badges
    Unlocks::BADGES.map { |b| "You'll get the *#{b} Badge*.\n" }.join
  end

  def test_the_walkthrough_counts_a_badge_from_where_it_is_handed_over
    first = <<~MD
      # Episode 1
      ## Peridot Ward
      Grab the *Fire Stone*, *Leaf Stone* here.
      !shop("Default Mart (0 Badges)", ["Potion", ["Poke Ball", 200]])
      ## Volt Badge
      Talk to Julia for the *Battle Pass*.
      You'll get the *Volt Badge* and *TM57 Charge Beam*.
      ## Onyx Ward
      !tutor("OTS Move Tutor 1", [["Snore", 500]])
    MD
    rest = Unlocks::BADGES.drop(1).map { |b| "You'll get the *#{b} Badge*.\n" }.join
    walkthrough('main_ep_01.md' => first, 'main_ep_19.md' => rest, 'post_ep_01.md' => "## Aegir Cave\n*Red Orb*\n") do |w|
      got = w.finds.map { |f| [f.badges, f.place, f.text] }
      assert_includes got, [0, 'Peridot Ward', 'Fire Stone']
      assert_includes got, [0, 'Volt Badge', 'Battle Pass']
      assert_includes got, [1, 'Volt Badge', 'TM57 Charge Beam']
      assert_equal [[0, 'Peridot Ward', 'Default Mart (0 Badges)', [['Potion', nil], ['Poke Ball', 200]]]],
                   w.shops.map { |s| [s.badges, s.place, s.label, s.goods] }
      assert_equal [[1, 'OTS Move Tutor 1', [['Snore', 500]]]], w.tutors.map { |t| [t.badges, t.label, t.goods] }
      red = w.finds.find { |f| f.text == 'Red Orb' }
      assert_equal [18, 'post-game', 'Aegir Cave'], [red.badges, red.after, red.place]
    end
  end

  def test_italic_spans_are_read_one_by_one
    walkthrough('main_ep_01.md' => "## A\nGet *Fire Stone* and *Leaf Stone*, not **bold**.\n#{all_badges}") do |w|
      assert_equal ['Fire Stone', 'Leaf Stone'], w.finds.first(2).map(&:text)
      refute_includes w.finds.map(&:text), 'bold'
    end
  end

  def test_a_walkthrough_missing_a_badge_is_refused
    error = assert_raises(RuntimeError) { walkthrough('main_ep_01.md' => "*Volt Badge*\n") {} }
    assert_match(/1 of 18 badges/, error.message)
  end

  # A made-up game: map id => [name, parent id, mining spots]. The Builder reads the real data/unlocks/ files.
  class FakeGame
    MAPS = {
      1 => ['Citrine Mountain 1F', 0, 0], 2 => ['Beryl Ward', 0, 0], 3 => ['Beryl Cemetery', 0, 0],
      4 => ['Peridot Ward', 0, 0], 9 => ['Aventurine Region', 0, 0], 10 => ['Route 1', 9, 0], 5 => ['Route 2', 10, 0],
      6 => ['New World', 5, 0], 11 => ['Big Top', 0, 0], 12 => ['Glitch City', 11, 0], 13 => ['Mt Moon', 12, 0],
      7 => ['Tanzan Depths 1F', 0, 2], 8 => ['Tanzan Depths B1F', 0, 3]
    }.freeze
    def maps; MAPS.to_h { |id, (_, _, spots)| [id, (1..spots).map { |e| [e, ['pbMiningGame']] }] }; end
    def map_name(id); MAPS[id][0]; end
    def region?(_); false; end
    def item(name); name.to_s.upcase.gsub(/[^A-Z0-9]/, '').to_sym; end
    def names_up(id)
      names = []
      while id && MAPS[id]
        names << MAPS[id][0]
        id = MAPS[id][1]
      end
      names
    end
    def names_under(id); MAPS.select { |_, (_, parent)| parent == id }.flat_map { |child, _| [map_name(child)] + names_under(child) }; end
  end

  def builder
    walk = Struct.new(:finds, :shops, :tutors).new([], [], [])
    Unlocks::Builder.new(FakeGame.new, walk)
  end

  def test_location_cells_become_the_games_map_names
    b = builder
    assert_equal ['Citrine Mountain'], b.send(:cell_places, 'Citrine Mountain 1F, 3F')
    assert_equal ['Beryl Ward', 'Beryl Cemetery'], b.send(:cell_places, 'Beryl Ward/Cemetery')   # place_names.csv
    assert_equal ['Peridot Ward (renovated)'], b.send(:cell_places, 'Peridot Ward Renovated')
    assert_equal ['Peridot Ward (renovated)'], b.send(:cell_places, 'Neo Peridot Ward')
    assert_equal ['New World: Route 2'], b.send(:cell_places, 'New World - Route 2')
    assert_equal ['Glitch City: Mt Moon'], b.send(:cell_places, 'Glitch City - Mt Moon')
    assert_equal [], b.send(:cell_places, 'Eeveelutions')
    assert_empty b.problems
  end

  def test_a_place_that_is_no_map_fails_the_build
    b = builder
    assert_equal [], b.send(:cell_places, 'Nowhere Land')
    assert_equal [], b.send(:cell_places, 'New World - Rute 2')
    assert_equal [], b.send(:cell_places, 'New World - Aventurine Region')   # higher up than where it's reached from
    assert_equal [], b.send(:cell_places, 'Glitch City - Big Top')           # above Glitch City, not in it
    assert_equal 4, b.problems.size
    assert_match(/Nowhere Land is no map/, b.problems.first)
  end

  def test_mining_spots_add_up_per_place
    b = builder
    b.send(:mining)
    assert_equal [['Tanzan Depths', 5]], b.entries.map { |e| [e.key, e.extra] }
  end

  def test_a_place_spelt_two_ways_fails_the_build
    b = builder
    b.send(:add, 1, :tm, :TM01, 'Onyx Arcade', nil, nil, nil)
    b.send(:add, 2, :item, :X, 'Onyx arcade', nil, nil, nil)
    b.send(:add, 2, :item, :Y, "Onyx Trainer's School", nil, nil, nil)   # mended by place_names.csv
    b.send(:one_spelling)
    assert_equal ["Onyx Trainers' School"], [b.entries.last.place]
    assert_equal 1, b.problems.size
    assert_match(%r{Onyx Arcade / Onyx arcade}, b.problems.first)
  end
  # A made-up game whose map events teach: one tutor per event, as the walkthrough names and prices it.
  class TutorGame < FakeGame
    TUTORS = { 20 => ['Lapis Ward', [:WATERPLEDGE, :FIREPLEDGE]], 21 => ['Agate Circus', [:WATERPLEDGE, :FIREPLEDGE]],
               22 => ['Apophyll Academy', [:GASTROACID, :RECYCLE]], 23 => ['Agate Circus', [:FAKEOUT]],
               24 => ['Agate Circus', [:MACHPUNCH]] }.freeze
    def maps
      TUTORS.to_h do |id, (_, moves)|
        [id, [[1, moves.map { |m| "pbMoveTutorChoose(:#{m})" }]]]
      end
    end
    def map_name(id); TUTORS[id][0]; end
    def names_up(id); [map_name(id)]; end
    def moves_named(name); [name.upcase.gsub(/[^A-Z0-9]/, '').to_sym]; end
  end

  def test_each_tutor_is_its_own_line_and_opens_no_earlier_than_its_map
    stall = Unlocks::Walkthrough::Stall
    walk = Struct.new(:finds, :shops, :tutors).new([], [], [
      stall.new(9, nil, 'Agate', 'Agate Circus Pledge Move Tutor', [['Water Pledge', '3 Blue Shards'], ['Fire Pledge', nil]]),
      stall.new(2, nil, 'Lapis', 'Lapis Ward Move Tutor', [['Water Pledge', '3 Blue Shards'], ['Fire Pledge', nil]]),
      stall.new(3, nil, 'Academy', 'Apophyll Academy Move Tutor', [['Gastro Acid', '1 Blue Shard'], ['Recycle', nil]])
    ])
    b = Unlocks::Builder.new(TutorGame.new, walk)
    b.define_singleton_method(:sheet_tutors) { |_| {} }   # the real sheets name moves this made-up game lacks
    b.send(:tutors)
    lines = b.entries.group_by(&:place).transform_values { |list| [list.first.badges, list.first.extra, list.map(&:key)] }
    assert_equal [2, 'Lapis Ward', %i[WATERPLEDGE FIREPLEDGE]], lines['Lapis Ward Move Tutor']
    assert_equal [9, 'Agate Circus', %i[WATERPLEDGE FIREPLEDGE]], lines['Agate Circus Pledge Move Tutor']
    assert_equal 4, lines['Apophyll Academy Move Tutor'][0]   # the guide says 3; Apophyll opens with the fourth badge
    # Two the walkthrough doesn't name on one map stay apart.
    assert_equal [[:FAKEOUT], [:MACHPUNCH]], [lines['Agate Circus Move Tutor'][2], lines['Agate Circus Move Tutor 2'][2]]
    assert_equal '3 Blue Shards', b.entries.find { |e| e.place == 'Lapis Ward Move Tutor' }.note
  end

  # A made-up game whose map events trade: one line per trainer and swap, every event that makes it kept as a spot.
  class TradeGame < FakeGame
    EVENTS = {
      30 => ['Peridot Ward', { 1 => ['pbChoosePokemon(1,2, proc {|poke| poke.species==:BIBAREL })',
                                     'pbStartTrade(pbGet(1), :MUNNA, "Shimmer", "Greg", false, nil)'] }],
      31 => ['Lapis Ward', { 4 => ['pbChoosePokemon(1,2, proc {|poke| !poke.egg? })',
                                   "trainer=knownTrainer(\"Howard\")\npoke=PokeBattle_Pokemon.new(\n:ZORUA,5,trainer,true,1)\n" \
                                   'pbStartTrade(pbGet(1), poke, "Darkness", "Howard", false, nil)'],
                             5 => ['pbStartTrade(pbGet(1), :TOGEPI, "Egg", "Orlon", false, nil)',
                                   'pbStartTrade(pbGet(1), :AZURILL, "Egg", "Orlon", false, nil)'] }],
      32 => ['Agate Circus', { 7 => ['pbChoosePokemon(1,2, proc {|poke| poke.species==:BIBAREL })',
                                     'pbStartTrade(pbGet(1), :MUNNA, "Shimmer", "Greg", false, nil)'] }]
    }.freeze
    def maps; EVENTS.to_h { |id, (_, events)| [id, events.map { |eid, scripts| [eid, scripts, 1, 2] }] }; end
    def map_name(id); EVENTS[id][0]; end
    def names_up(id); [map_name(id)]; end
  end

  def test_each_trade_is_one_line_with_every_event_that_makes_it
    walk = Struct.new(:finds, :shops, :tutors).new([], [], [])
    b = Unlocks::Builder.new(TradeGame.new, walk)
    b.send(:trades)
    trades = b.entries.to_h { |e| [e.key, [e.badges, e.place, e.extra, e.spots]] }
    assert_equal [0, 'Peridot Ward', [[:BIBAREL], [:MUNNA], false], [[30, 1], [32, 7]]], trades['Greg']   # the earlier map
    assert_equal [[], [[:ZORUA, 1]], false], trades['Howard'][2]
    assert_equal [[], %i[TOGEPI AZURILL], true], trades['Orlon'][2]
    assert_empty b.problems
  end

  # A made-up game with people who serve a player's Pokémon, each known by the script it runs.
  class ServiceGame < FakeGame
    RELEARN = ['pbChoosePokemon(1,3,proc{|p| pbHasRelearnableMove?(p) },true)', 'pbRelearnMoveScreen(pbGetPokemon(1))',
               '$PokemonBag.pbDeleteItem(:HEARTSCALE)', 'pbGetPokemon(1).activateRelearner()', '$PokemonBag.pbDeleteItem(:HEARTSCALE,3)'].freeze
    ROTOM = ['pbChoosePokemon(1,2, proc {|poke| !poke.egg? and poke.species==:ROTOM })', "poke=pbGetPokemon(1)\npoke.form=1"].freeze
    EVENTS = {
      40 => ['Onyx Ward', 0, { 1 => RELEARN }],
      41 => ['Obsidia Ward', 0, { 2 => ['pbChooseNonEggPokemon(1,2)', "poke=pbGetPokemon(1)\npoke.changeHappiness(\"groom\")"],
                                  # Su checks friendship but hands over a Soothe Bell: a quest, not a service.
                                  3 => ["poke=pbGetPokemon(1)\n$game_variables[57] = poke.happiness", 'Kernel.pbReceiveItem(:SOOTHEBELL)'],
                                  4 => ["poke=pbGetPokemon(1)\npoke.form=2"] }],   # whose form? none named
      42 => ['Obsidia Daycare', 41, { 3 => ['pbDayCareDeposit(pbGet(1))'], 10 => ["$PokemonGlobal.daycareEgg=1"],
                                      11 => ["$PokemonGlobal.daycareEgg=1"] }],
      43 => ['Ametrine City', 0, { 20 => ROTOM, 21 => ROTOM }],
      44 => ['Department Store Penthouse', 0, { 7 => ["poke=pbGetPokemon(1)\npoke.changeHappiness(\"groom3\")"] }],
      45 => ['Neo Reborn City', 0, {}], 46 => ['Nightclub', 45, {}],
      47 => ['Nightclub Interior', 46, { 121 => ['pbChoosePokemon(1,3)', 'movesetRecorder(pbGetPokemon(1))'] }]
    }.freeze
    COSTS = { [41, 2] => [[:money, 1500]], [44, 7] => [[:money, 5000]], [40, 1] => [[:HEARTSCALE, 1], [:HEARTSCALE, 3]] }.freeze
    def maps; EVENTS.to_h { |id, (_, _, events)| [id, events.map { |eid, scripts| [eid, scripts, 1, 2] }] }; end
    def map_name(id); EVENTS[id][0]; end
    def names_up(id); id.zero? ? [] : [map_name(id)] + names_up(EVENTS[id][1]); end
    def costs(map, event); COSTS[[map, event]] || []; end
  end

  def test_services_are_read_from_what_their_events_run
    walk = Struct.new(:finds, :shops, :tutors).new([], [], [])
    b = Unlocks::Builder.new(ServiceGame.new, walk)
    b.send(:services)
    lines = b.entries.to_h { |e| [[e.key, e.place], [e.badges, e.extra, e.spots]] }
    assert_equal [[5, [[], [[:HEARTSCALE, 1], [:HEARTSCALE, 3]]], [[40, 1]]]], [lines[['Move Relearner', 'Onyx Ward']]]   # services.csv: locked house
    assert_equal [[], [[:money, 1500]]], lines[['Groomer', 'Obsidia Ward']][1]
    assert_equal [17, [[], [[:money, 5000]]], [[44, 7]]], lines[['Groomer', 'Department Store Penthouse']]   # its sticker
    assert_equal [[[], []], [[42, 3]]], lines[['Day Care', 'Obsidia Daycare']].drop(1)
    assert_equal [13, [[], []], [[42, 10], [42, 11]]], lines[['Incubator', 'Obsidia Daycare']]   # services.csv: donation
    assert_equal [11, [[:ROTOM], []], [[43, 20], [43, 21]]], lines[['Form changer', 'Ametrine City']]
    assert_equal [18, 'post-game'], [lines[['Moveset recorder', 'Nightclub Interior (renovated)']][0], b.entries.find { |e| e.key == 'Moveset recorder' }.after]
    assert_equal 7, lines.size   # no friendship checker (Su's is a quest), no form changer for no species
    assert_includes b.notes, 'form changer for no species: Obsidia Ward event 4'
    assert_includes b.notes, 'Friendship checker left out, as it also gives or battles: Obsidia Ward event 3'
    assert_empty b.problems
  end

  # What an event takes is read only from the pages that can run: the Psychologist's first page (1 Heart Scale, a
  # random nature) sits under a page with no conditions (2 Heart Scales, the nature chosen), so it never runs.
  def test_costs_come_from_the_pages_that_can_run
    Unlocks::RxStubs.define
    cond = ->(**valid) { Struct.new(:switch1_valid, :switch2_valid, :variable_valid, :self_switch_valid).new(*valid.values_at(:s1, :s2, :var, :self)) }
    cmd = ->(code, *params) { Struct.new(:code, :parameters).new(code, params) }
    page = ->(c, *list) { Struct.new(:condition, :list).new(c, list) }
    take = ->(n) { cmd.(355, "$PokemonBag.pbDeleteItem(:HEARTSCALE#{",#{n}" if n > 1})") }
    game = Unlocks::Game.allocate
    shadowed = Struct.new(:pages).new([page.(cond.()), take.(1)].then { |c, t| [page.(c, t), page.(cond.(), take.(2))] })
    assert_equal [[:HEARTSCALE, 2]], game.send(:costs_of, shadowed)
    gated = Struct.new(:pages).new([page.(cond.(), cmd.(125, 1, 0, 2000)), page.(cond.(var: true), cmd.(125, 1, 0, 1400), cmd.(125, 1, 1, 18))])
    assert_equal [[:money, 1400], [:money, 2000]], game.send(:costs_of, gated)   # a later page with conditions can run too; a sum held in a variable is no known cost
  end

  # A services.csv row the game no longer bears out fails the build, so a stale timing can't hide.
  class LostRelearnerGame < ServiceGame
    def maps; super.reject { |id, _| id == 40 }; end
  end

  def test_a_service_timing_the_game_lacks_fails_the_build
    b = Unlocks::Builder.new(LostRelearnerGame.new, Struct.new(:finds, :shops, :tutors).new([], [], []))
    b.send(:services)
    assert_equal ['services.csv: no Move Relearner at Onyx Ward in the game'], b.problems
  end

  # A made-up game whose story moves on by switches and a variable, as Reborn's does.
  class StoryGame < FakeGame
    S = Unlocks::Game::Setter
    # kind, id, value, map, event, trigger, hidden, person, speaker, needs, adds, range, gates, page
    SETTERS = [
      S.new(:switch, 30, 1, 4, 1, 3, false, true, 'Ame', nil, false, nil, [], 0),                   # a scene on arrival
      S.new(:switch, 31, 1, 4, 2, 0, false, true, 'Julia', nil, false, nil, [], 0),
      S.new(:variable, 56, 1, 2, 5, 0, false, true, 'Victoria', nil, false, nil, [31], 0),          # waits on switch 31
      S.new(:variable, 56, 2, 2, 6, 0, true, false, nil, nil, false, nil, [], 0),                   # something hidden
      S.new(:variable, 56, 2, 11, 9, 0, false, true, 'Victoria', [56, 3], false, [3, nil], [], 0),  # not live until 3
      S.new(:variable, 56, 5, 11, 7, 1, false, false, nil, [56, 2], false, [2, nil], [], 0),        # walk onto a spot
      S.new(:variable, 56, 5, 11, 8, 1, false, false, nil, [56, 2], false, [2, nil], [], 0),
      S.new(:variable, 56, 6, 11, 8, 0, false, false, nil, [56, 5], false, [5, nil], [], 0),        # a thing to examine
      # A count-up: two people each add 1 at 6 and up, then a set waits for 8 in a branch.
      S.new(:variable, 56, 1, 2, 20, 0, false, true, 'Cain', [56, 6], true, [6, nil], [], 0),
      S.new(:variable, 56, 1, 4, 21, 0, false, true, 'Anna', [56, 6], true, [6, nil], [], 0),
      S.new(:variable, 56, 9, 2, 22, 0, false, true, 'Ame', [56, 6], false, [8, nil], [], 0),
      # Monitors that add 1 with nothing saying when, after the last set; the game tests up to 11.
      S.new(:variable, 56, 1, 11, 30, 0, true, false, nil, nil, true, nil, [], 0),
      S.new(:variable, 56, 1, 11, 31, 0, true, false, nil, nil, true, nil, [], 0)
    ].freeze
    def setters; SETTERS; end
    def pages; { [11, 7] => [[[56, 2], false], [[56, 4], false]] }; end   # a blank page takes over at 4
    def tested(var); var == 56 ? [3, 11, 40] : []; end
    def turned_off; { 31 => [4] }; end
    def flag_name(kind, id)
      { [:switch, 30] => 'Intro Done', [:switch, 31] => 'Met', [:variable, 56] => 'E2 Story' }[[kind, id]]
    end
  end

  def story_builder(episodes = {})
    walk = Struct.new(:finds, :shops, :tutors, :episodes).new([], [], [], episodes)
    Unlocks::Builder.new(StoryGame.new, walk)
  end

  def test_the_story_steps_come_from_what_moves_each_tracker_on
    b = story_builder(1 => ['Episode 1', []], 2 => ['Episode 2', ['Beryl Ward & Cemetery', 'Big Top Trainers 2']])
    switch, variable = [b.send(:tracker, :switch, 30, 1), b.send(:tracker, :variable, 56, 2)]
    assert_equal [:switch, 30, 'Episode 1', 1, [[0, 'Head to Peridot Ward.', 'Peridot Ward', nil, [[4, 1]], true]]], switch
    assert_equal [:variable, 56, 'Episode 2', 11], variable.first(4)   # 9 is the last set; two monitors carry it to 11
    assert_equal [
      [0, 'Talk to Victoria in Beryl Ward.', 'Beryl Ward', 'Beryl Ward & Cemetery', [[2, 5]], false],
      [1, 'Search around Beryl Ward.', 'Beryl Ward', 'Beryl Ward & Cemetery', [[2, 6, true]], true],   # not Big Top's, live at 3
      [2, 'Head to Big Top.', 'Big Top', nil, [[11, 7], [11, 8]], false],
      [4, 'Head to Big Top.', 'Big Top', nil, [[11, 8]], false],                                # 11:7 is blank from 4
      [5, 'Examine something in Big Top.', 'Big Top', nil, [[11, 8]], false],
      [6, 'Talk to Cain and Anna.', 'Beryl Ward', 'Beryl Ward & Cemetery', [[2, 20], [4, 21]], false,
       '$game_variables[56]'],   # the count-up: the arrow skips whoever has added theirs
      [8, 'Talk to Ame in Beryl Ward.', 'Beryl Ward', 'Beryl Ward & Cemetery', [[2, 22]], false],
      [9, 'Search around Big Top.', 'Big Top', nil, [[11, 30, true], [11, 31, true]], true,
       '$game_variables[56]']   # no grinding heading; each monitor, with nothing to see, leads to its area
    ], variable[4]
    assert_empty b.problems
  end

  # A done value below the highest set ends the tracker there; Episode 16 runs an errand above its done value, so
  # with `beyond` the steps go on there.
  def test_a_done_value_below_an_errand_keeps_the_errand_steps
    b = story_builder
    assert_equal [6, [0, 1, 2, 4, 5]], b.send(:tracker, :variable, 56, 2, 6).values_at(3, 4).then { |d, st| [d, st.map(&:first)] }
    variable = b.send(:tracker, :variable, 56, 2, 6, true)
    assert_equal 6, variable[3]
    froms = variable[4].map(&:first)
    refute_includes froms, 6
    assert_includes froms, 9
    assert_match(/never reaches its done value 7/, b.tap { |x| x.send(:tracker, :variable, 56, 2, 7) }.problems.last)
  end

  def test_story_flags_that_cant_mark_progress_or_come_out_of_order_fail_the_build
    b = story_builder
    b.send(:tracker, :variable, 77, 3)
    assert_match(/nothing in the game sets variable 77/, b.problems.last)
    rows = ->(list) { ->(file) { file == 'story.csv' ? list : [] } }
    row = ->(kind, id, name) { { 'Episode' => '1', 'Kind' => kind, 'Id' => id, 'Name' => name } }
    Unlocks.stub(:rows, rows.call([row.call('variable', '56', 'E3 Story')])) { b.send(:story) }
    assert_match(/variable 56 is "E2 Story" in the game, not "E3 Story"/, b.problems.last)
    Unlocks.stub(:rows, rows.call([row.call('variable', '56', 'E2 Story')])) { b.send(:story) }
    assert_match(/variable 56 starts only once switch 31 is on: list it before/, b.problems.last)
    b.problems.clear
    Unlocks.stub(:rows, rows.call([row.call('switch', '31', 'Met'), row.call('variable', '56', 'E2 Story')])) { b.send(:story) }
    assert_equal ['story.csv: switch 31 is turned off again on map 4'], b.problems   # listed, so 56 may follow it
  end

  # Side quests come from quests.csv in its order, one quest per name, built as the story is but with no episode; a
  # Count quest is a tally of every event that adds one, with the needle the arrow skips used-up givers by.
  def test_side_quests_are_built_from_their_own_variables_and_a_tally_counts_gifts
    b = story_builder
    rows = [{ 'Quest' => 'Victoria quest', 'Kind' => 'variable', 'Id' => '56', 'Name' => 'E2 Story', 'Note' => 'Keep going.' },
            { 'Quest' => 'Stickers', 'Kind' => 'variable', 'Id' => '56', 'Name' => 'E2 Story', 'Done' => '4',
              'Count' => 'yes', 'Note' => ' ' }]
    quests = Unlocks.stub(:rows, ->(file) { file == 'quests.csv' ? rows : [] }) { b.send(:side_quests) }
    assert_equal ['Victoria quest', 'Stickers'], quests.map(&:first)
    assert quests.all? { |_, _, side| side }
    (kind, id, title, done, steps, note), = quests[0][1]
    assert_equal [:variable, 56, nil, 11, 'Keep going.'], [kind, id, title, done, note]
    assert_equal [0, 'Talk to Victoria in Beryl Ward.', 'Beryl Ward', nil, [[2, 5]], false], steps.first   # no heading
    assert_equal [[:variable, 56, nil, 4,
                   [[0, 'Talk to whoever still has one to give.', nil, nil, [[2, 20], [4, 21], [11, 30, true], [11, 31, true]], false,
                     '$game_variables[56]']], nil, true]], quests[1][1]
    assert_empty b.problems
    rows = [{ 'Quest' => 'Wrong', 'Kind' => 'variable', 'Id' => '56', 'Name' => 'Police Quest' },
            { 'Quest' => 'Nothing', 'Kind' => 'switch', 'Id' => '30', 'Name' => 'Intro Done', 'Count' => 'yes' }]
    assert_empty(Unlocks.stub(:rows, ->(file) { file == 'quests.csv' ? rows : [] }) { b.send(:side_quests) })
    assert_equal ['quests.csv: variable 56 is "E2 Story" in the game, not "Police Quest"',
                  'quests.csv: nothing in the game adds to switch 30'], b.problems
  end

  # A step put on other events (a scene the player can't walk to) says the row's note there.
  def test_at_moves_a_step_to_the_events_the_player_can_reach
    b = story_builder
    tracker = b.send(:tracker, :switch, 30, 1)
    assert b.send(:at, tracker, '7:1 7:2', 'Leave the Big Top.')
    assert_equal [[0, 'Leave the Big Top.', 'Tanzan Depths', nil, [[7, 1], [7, 2]], false]], tracker[4]
    refute b.send(:at, tracker, '', 'Anything')
    b.send(:at, tracker, '7:9', nil)
    assert_equal ['story.csv: 30: At needs a Note to say what to do there', 'story.csv: 30: no event 7:9'], b.problems
  end

  def test_a_heading_is_the_places_own_or_the_one_unambiguous_one
    b = story_builder
    headings = ['Grand Hall Trainers 6', 'Reshiram Route: Fiore Gym', 'Zekrom Route: Fiore Gym', 'Lapis Ward Orphanage',
                'Lapis Ward Orphanage Again', 'Route 3 & LCCC']
    assert_nil b.send(:heading, headings, 'Grand Hall')
    assert_nil b.send(:heading, headings, 'Fiore Gym')
    assert_nil b.send(:heading, headings, 'Lapis Ward')   # two hold it
    assert_nil b.send(:heading, headings, '???')
    assert_equal 'Route 3 & LCCC', b.send(:heading, headings, 'LCCC')
  end

  def test_the_walkthrough_keeps_each_episodes_title_and_headings
    walkthrough('main_ep_01.md' => "# Episode 1: Reborn\n## Grand Hall\n### A Puzzle\n#{all_badges}") do |walk|
      assert_equal ['Episode 1: Reborn', ['Grand Hall', 'A Puzzle']], walk.episodes[1]
      assert_equal [nil, []], walk.episodes[19]
    end
  end

  # An item is listed at every place it can be got, once a place, each under its own badge.
  class ItemGame < FakeGame
    GIVERS = { 40 => ['Grand Stairway B2F', 3], 41 => ['Calcenon City', 74], 42 => ['Victory Road Pokemon Center', 3],
               43 => ['Nightclub', 5], 44 => ['Spinel Town', 9], 45 => ['Teknite Ridge', 19] }.freeze
    INSIDE = { 42 => 'Labradorra City', 43 => 'Obsidia Ward' }.freeze
    def items; { FOCUSSASH: { battlehold: true }, POTION: {} }; end
    REGION = 99   # Reborn, which every map sits in
    def maps; GIVERS.to_h { |id, (_, eid)| [id, [[eid, ['Kernel.pbItemBall(:FOCUSSASH)'], 1, 1]]] }.merge(REGION => []); end
    def map_name(id); id == REGION ? 'Reborn' : GIVERS[id][0]; end
    def region?(id); id == REGION; end
    def names_up(id); [map_name(id), INSIDE[id], 'Reborn'].compact; end
    def item(name)
      key = super
      items.key?(key) ? key : nil
    end
  end

  def test_an_item_is_listed_at_every_place_it_can_be_got
    find = Unlocks::Walkthrough::Find
    stall = Unlocks::Walkthrough::Stall
    walk = Struct.new(:finds, :shops, :tutors).new(
      [find.new(2, nil, 'The Grand Stairway', 'Focus Sash'), find.new(14, nil, 'Greater Tourmaline Desert', 'Focus Sash'),
       find.new(15, nil, 'The Grand Stairway', 'Focus Sash'), find.new(3, nil, 'Somewhere', 'Potion'),
       find.new(18, nil, 'Victory over Victory Road', 'Focus Sash'), find.new(5, nil, 'A Shady Deal', 'Focus Sash'),
       find.new(4, nil, 'Reborn Restoration Project', 'Focus Sash'),
       find.new(5, 'after Aya', 'Spinel Town', 'Focus Sash'), find.new(16, nil, "Climbin' at Teknite Ridge", 'Focus Sash')],
      [stall.new(18, 'post-game', 'Nightclub', 'Nightclub BP Rewards', [['Focus Sash', '5 BP']])], [])
    b = Unlocks::Builder.new(ItemGame.new, walk)
    b.define_singleton_method(:worth?) { |key| key == :FOCUSSASH }
    sheets = Unlocks.method(:rows)
    key_items = [{ 'Item' => 'Focus Sash', 'Location' => 'Teknite Ridge', 'Before Gym' => '015 - Titania', 'Hidden Item?' => 'N' }]
    rows = { 'e19_key_items.csv' => key_items, 'allgen_items.csv' => [] }
    Unlocks.stub(:rows, ->(file) { rows.fetch(file) { sheets.call(file) } }) do
      b.send(:items)   # the walkthrough alone
    end
    # Each guide line claims the item ball it means, even under another name (Azer's reward is given in the Victory Road
    # Pokemon Center), and by name before any line guesses by badge (the Spinel Town ball isn't A Shady Deal's), and never by the region every map is in. A line
    # for a ball the sheet already has is that line again (Climbin' at Teknite Ridge). A shop claims no item ball, so
    # the Nightclub's own is listed; so is Calcenon City's, which no guide names.
    assert_equal [[14, 'Teknite Ridge', nil, [[45, 19]]], [2, 'The Grand Stairway', nil, [[40, 3]]],
                  [4, 'Reborn Restoration Project', nil, []], [5, 'A Shady Deal', nil, []],
                  [5, 'Spinel Town', nil, [[44, 9]]], [14, 'Greater Tourmaline Desert', nil, []],
                  [18, 'Victory over Victory Road', nil, [[42, 3]]], [18, 'Nightclub BP Rewards', '5 BP', []],
                  [10, 'Calcenon City', nil, [[41, 74]]], [1, 'Nightclub', nil, [[43, 5]]]],
                 b.entries.map { |e| [e.badges, e.place, e.note, e.spots] }
  end

  # The walkthrough spells some places and items its own way: Seventh Street is the 7th Street map, and "Ability
  # Capsules" the Ability Capsule.
  def test_a_walkthrough_spelling_finds_the_game_s_place_and_item
    b = builder
    assert_equal b.send(:plain, '7th Street'), b.send(:plain, 'Seventh Street')
    refute_equal b.send(:plain, '7th Street'), b.send(:plain, 'Seventeenth Street')
    game = Unlocks::Game.allocate
    game.instance_variable_set(:@aliases, {})
    game.instance_variable_set(:@items, {})
    game.instance_variable_set(:@item_by_name, { 'abilitycapsule' => [:ABILITYCAPSULE] })
    assert_equal :ABILITYCAPSULE, game.item('Ability Capsules')
    assert_nil game.item('Glass')
  end

  # A made-up game whose events hand items over: balls, gifts, shops, a Department Store floor and mining spots.
  class LocateGame < FakeGame
    EVENTS = {
      40 => ['Peridot Ward', { 1 => ['Kernel.pbItemBall(:FIRESTONE)'], 2 => ['Kernel.pbReceiveItem(:TM57)'],
                               3 => ["pbPokemonMart([:POTION,:REPEL,\n:FIRESTONE])"] }],
      41 => ['Lapis Ward', { 1 => ['Kernel.pbItemBall(:FIRESTONE)', 'Kernel.pbItemBall(:FIRESTONE)'],
                             2 => ['pbPokemonMart([:POTION])'] }],
      42 => ['Department Store 3F', { 5 => ['pbPokemonMart([:LEFTOVERS])'] }],
      43 => ['Tanzan Depths 1F', { 7 => ['pbMiningGame'], 8 => ['pbMiningGame'] }],
      44 => ['Tanzan Depths B1F', { 2 => ['pbMiningGame'] }],
      45 => ['Onyx Arcade', { 3 => ["poke=PokeBattle_Pokemon.new(\n:SNOVER,20,trainer)", 'pbAddPokemon(poke)',
                                    'poke=PokeBattle_Pokemon.new(:SLUGMA,20,trainer)'],
                              4 => ['poke=PokeBattle_Pokemon.new(:SNOVER,5,trainer)'] }]
    }.freeze
    def maps; EVENTS.to_h { |id, (_, events)| [id, events.map { |eid, scripts| [eid, scripts, 1, 2] }] }; end
    def map_name(id); EVENTS[id][0]; end
    def names_up(id); [map_name(id)]; end
    def items; { LEFTOVERS: true, POTION: true, REPEL: true, FIRESTONE: true }; end
  end

  def test_entries_carry_the_map_events_that_stand_for_them
    b = Unlocks::Builder.new(LocateGame.new, Struct.new(:finds, :shops, :tutors).new([], [], []))
    entry = ->(kind, key, extra = nil, spots = nil) { Unlocks::Entry.new(1, kind, key, 'X', nil, extra, nil, spots).tap { |e| b.entries << e } }
    stone = entry.(:item, :FIRESTONE)
    tm = entry.(:tm, :TM57)
    shop = entry.(:shop, 'Peridot Mart', [[:POTION, 300], [:REPEL, 350], ['Snover', '600 Coins']])
    small = entry.(:shop, 'Lapis Mart', [[:POTION, 300], [:LEFTOVERS, 1], [:REPEL, 1], [:TM57, 1], [:AWAKENING, 1]])
    tutor = entry.(:tutor, :SNORE, nil, [[9, 9]])
    prizes = entry.(:shop, 'Onyx Arcade Pokemon', [['Snover', '600 Coins'], ['Slugma', '1000 Coins'], ['Mantyke', '1800 Coins']])
    potions = entry.(:shop, 'Lapis Potions', [[:POTION, 300]]).tap { |e| e.place = 'Lapis Ward' }
    nowhere = entry.(:item, :ROOMSERVICE)
    b.send(:locate)
    assert_equal [[40, 1], [41, 1], [40, 3]], stone.spots   # each ball once, and the shop that sells it
    assert_equal [[40, 2]], tm.spots
    assert_equal [[40, 3]], shop.spots                      # the shop whose stock matches best
    assert_equal [], small.spots                            # no shop has half its goods
    assert_equal [[9, 9]], tutor.spots                      # already known: kept
    assert_equal [], nowhere.spots
    assert_equal [[45, 3]], prizes.spots                    # no mart sells Pokémon: the counter that hands most over
    assert_equal [[41, 2]], potions.spots                   # both marts sell Potions: the one at the shop's place
  end

  # A Department Store floor's stock and spots come from the same marts; a place's mining count and spots from the
  # same events.
  def test_floors_and_mining_spots_are_the_events_their_lines_count
    b = Unlocks::Builder.new(LocateGame.new, Struct.new(:finds, :shops, :tutors).new([], [], []))
    b.define_singleton_method(:map_section) { |_| [1, nil] }
    b.send(:floors)
    floor = b.entries.find { |e| e.kind == :floor && e.key == '3F' }
    assert_equal [[:LEFTOVERS], [[42, 5]]], [floor.extra, floor.spots]
    b.send(:mining)
    mining = b.entries.find { |e| e.kind == :mining }
    assert_equal ['Tanzan Depths', 3, [[43, 7], [43, 8], [44, 2]]], [mining.key, mining.extra, mining.spots]
  end
end
