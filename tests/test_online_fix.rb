require_relative 'support/game'
require 'socket'
require 'tmpdir'

# Stand-ins modelled on Reborn 19.5's Scripts/Online/: Network.rb (listen and send as the game has them), the parts of
# Connect&Register&Login&New.rb that build and read trainer strings, and the waits of Battle_Online.rb. The network
# tests talk to a fake server on 127.0.0.1, never to the game's.
SAVE = Dir.mktmpdir
module RTP; def self.getSaveFolder; SAVE; end; end
GAMETITLE = 'AllGen Reborn 0.9.9'
GAMEVERSION = '19.5.43'

def mask(message); message; end

class Network
  attr_accessor :loggedin, :socket, :username, :sent

  def initialize; @loggedin = true; @username = 'me'; @sent = []; end

  # The game's listen: the first message of a read, the rest of that read dropped.
  def listen
    return "<DSC reason=missing network socket>" if @socket.nil?
    begin
      return "" if IO.select([@socket], nil, nil, 0.01).nil?
      buffer = @socket.recv(0xFFFF)
      buffer = buffer.split("\n", -1)
      if @previous_chunk != nil
        buffer[0] = @previous_chunk + buffer[0]
        @previous_chunk = nil
      end
      last_chunk = buffer.pop
      @previous_chunk = last_chunk if last_chunk != ''
      buffer.each { |message| next if message =~ /<PNG>/; return message }
    rescue Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EPIPE, IOError => e
      @loggedin = false
      return "<DSC reason=#{e.class} #{e}>"
    end
  end

  def send(message); @sent << message; end
  def log(message); end
end

module Input
  B = :b
  @pressed = []
  class << self
    attr_accessor :pressed
    def update; end
    def trigger?(key); @pressed.delete(key) ? true : false; end
  end
end

module Kernel
  def self.pbMessage(text, *) = ($said << text; 0)
  def self.pbConfirmMessage(text) = ($said << text; $confirm)
end

class Trainer
  attr_accessor :name, :id, :party
  def initialize(name, id, party = []); @name = name; @id = id; @party = party; end
end

class PBMove
  attr_accessor :move, :pp, :ppup
  def initialize(move, pp = 10); @move = move; @pp = pp; @ppup = 0; end
end

class PokeBattle_Pokemon
  attr_accessor :species, :genderflag, :moves, :name
  def initialize(species); @species = species; @moves = [PBMove.new(:TACKLE), PBMove.new(:GROWL)]; @name = species.to_s; end
  def setGender(value); @genderflag = value; end
end

class Connect
  # trainer_to_string's shape: 41 "^%*"-joined fields a Pokémon, "/u/" between them.
  def trainer_to_string
    $Trainer.party.map { |p| ([p.species] + (1..40).map { |i| i == 16 ? '' : i }).join('^%*') }.join('/u/')
  end

  def battlechallenge
    trainer = [$Trainer.name, $Trainer.id, :PKMNTRAINER, trainer_to_string, 0].join('/g/')
    $network.send("<BATCHAL user=you trainer=#{trainer} name=#{$network.username}>")
  end

  def battlehost
    $onlineChallengee = [$Trainer.name, $Trainer.id, :PKMNTRAINER, trainer_to_string, 2].join('/g/')
  end

  def randbat
    $onlineChallengee = [$Trainer.name, $Trainer.id, :PKMNTRAINER, trainer_to_string].join('/g/')
  end

  # get_opponent_team's reading: fixed positions of the split strings.
  def get_opponent_team(data)
    party = data[3].map do |text|
      fields = text.split('^%*')
      p = PokeBattle_Pokemon.new(fields[0].to_sym)
      p.name = fields[17]
      p
    end
    Trainer.new(data[0], data[1]).tap { |t| t.party = party }
  end

  def choose_field(player, result, opponent, name)
    unpacked = opponent.split('/g/')
    @doubles = unpacked[4].to_i
    unpacked[3] = unpacked[3].split('/u/')
    $onlineChallenger = get_opponent_team(unpacked)
  end

  def offer_field(opponent, field, name)
    unpacked = opponent.split('/g/')
    unpacked[3] = unpacked[3].split('/u/')
    $onlineChallenger = get_opponent_team(unpacked)
  end

  def start_battle(opponent, tiebreak)
    $during = OnlineFix::RULES.map { |id| $game_switches[id] }
    raise 'crash' if $crash
    :done
  end
end

class Battler
  attr_accessor :species, :hp, :totalhp, :status, :statusCount, :item, :ability, :type1, :type2, :gender, :attack,
                :defense, :spatk, :spdef, :speed, :stages, :moves
  def initialize(species, hp)
    @species = species; @hp = hp; @totalhp = 100; @stages = { attack: 0 }; @moves = [PBMove.new(:TACKLE)]
  end
end

Field = Struct.new(:effect, :counter)

class PokeBattle_Battle
  attr_accessor :battlers, :doublebattle, :party1, :party2, :field, :weather, :weatherduration, :opponent
  attr_reader :turncount
  def pbRandom(x) = @battleRandom.rand(x)
  def pbCommandPhase; :commands; end
  def pbAttackPhase; :attacks; end
  def pbDisplay(text) = ($said << text)
  def pbDisplayConfirm(text) = ($said << text; $confirm)
  def pbEndOfBattle(*) = ($ended = @decision)
  def isOnline? = false
end

class Scene; def pbGraphicsUpdate; end; end

class PokeBattle_OnlineBattle < PokeBattle_Battle
  attr_accessor :decision
  def initialize(mine, theirs, seed: 7)
    @battlers = [mine, theirs]; @doublebattle = false; @party1 = []; @party2 = []; @turncount = 0
    @field = Field.new(:INDOOR, 0); @battleRandom = Random.new(seed); @decision = 0; @tiebreak = 0
    @opponent = Trainer.new('Rival', 2); @scene = Scene.new
  end
  def isOnline? = true
  def pbStartBattle(*) = waitnewenemy
  def waitnewenemy = :game_wait
  def receive_seed = :game_seed
end

class PokeBattle_Move
  def initialize(battle) = (@battle = battle)
  def loaded_dice = 5 - rand(2)
end

load_core
load_mod('zzzz_online_fix')

class OnlineFixTest < Minitest::Test
  def setup
    $game_switches = Switches.new
    $Trainer = Trainer.new('Ann', 100, [PokeBattle_Pokemon.new(:PIKACHU)])
    $network = Network.new
    $said = []
    $OnlineBattle = nil
    $crash = false
    Input.pressed = []
    OnlineFix.reset(nil)
    OnlineFix.instance_variable_set(:@told, {})
  end

  def teardown
    RebornSettings.reload
  end

  # A fake server: the block gets the connection to the game's socket.
  def connected
    server = TCPServer.new('127.0.0.1', 0)
    $network.socket = TCPSocket.new('127.0.0.1', server.addr[1])
    peer = server.accept
    yield peer
  ensure
    [peer, $network.socket, server].each { |s| s&.close rescue nil }
  end

  def read_all(times = 20)
    (1..times).map { $network.listen }.reject(&:empty?)
  end

  def test_two_messages_in_one_read_both_arrive
    connected do |server|
      server.write("<ACTI>\n<BAT choices=a rseed=b special=-1,-1,-1>\n")
      sleep 0.05
      assert_equal ['<ACTI>', '<BAT choices=a rseed=b special=-1,-1,-1>'], read_all
    end
  end

  def test_the_game_alone_drops_the_second
    with_setting(OnlineFix::SETTING, false) do
      connected do |server|
        server.write("<BAT new=1>\n<BAT new=2>\n")
        sleep 0.05
        assert_equal ['<BAT new=1>'], read_all
      end
    end
  end

  def test_a_message_split_across_reads_is_put_together
    connected do |server|
      server.write("<BAT ne")
      sleep 0.05
      assert_empty read_all(3)
      server.write("w=3>\n<PNG>\n")
      sleep 0.05
      assert_equal ['<BAT new=3>'], read_all
    end
  end

  def test_a_closed_connection_is_a_disconnect
    connected do |server|
      server.close
      sleep 0.05
      message = read_all(3).first
      assert_match(/\A<DSC reason=the server closed the connection>/, message)
      refute $network.loggedin
    end
  end

  def test_a_server_disconnect_message_logs_out
    connected do |server|
      server.write("<DSC>\n")
      sleep 0.05
      assert_equal ['<DSC>'], read_all
      refute $network.loggedin
    end
  end

  def test_a_stray_byte_is_dropped_not_raised
    connected do |server|
      server.write("<BAT new=5>\xff\n<ACTI>\n".b)
      sleep 0.05
      assert_equal ["<BAT new=5>\uFFFD", '<ACTI>'], read_all
      assert $network.loggedin
    end
  end

  def test_any_socket_failure_is_a_disconnect
    connected do |server|
      server.write("<ACTI>\n")
      sleep 0.05
      def ($network.socket).recv(*) = raise(Errno::EHOSTUNREACH)
      assert_match(/\A<DSC reason=/, read_all(3).first)
      refute $network.loggedin
    end
  end

  # What an unpatched game reads from a patched game's strings: the same fields at the same places.
  def test_trainer_strings_keep_the_games_fields
    connect = Connect.new
    connect.battlechallenge
    sent = $network.sent.last
    trainer = sent[/trainer=(.*) name=me>\z/, 1]
    parts = trainer.split('/g/')
    assert_equal ['Ann', '100', 'PKMNTRAINER'], parts[0, 3]
    assert_equal 0, parts[4].to_i                                  # singles, as choose_field reads it
    assert_equal OnlineFix.field, parts[5]
    mon = parts[3].split('/u/').first.split('^%*')
    assert_equal 43, mon.length
    assert_equal 'PIKACHU', mon[0]
    assert_equal '', mon[16]                                       # an empty inner field stays in place
    assert_equal '17', mon[17]

    connect.battlehost
    assert_equal [2, OnlineFix.field], [$onlineChallengee.split('/g/')[4].to_i, $onlineChallengee.split('/g/')[5]]
    connect.randbat
    assert_equal 6, $onlineChallengee.split('/g/', -1).length
    connect.battlehost
    connect.battlehost   # a second wait never stacks a second field
    assert_equal 6, $onlineChallengee.split('/g/', -1).length
  end

  def test_turn_specials_keep_the_games_three
    OnlineFix.instance_variable_set(:@mine, 'aaaa0000.bbbb1111.cccc2222')
    $OnlineBattle = :battle
    $network.send('<BAT choices=x rseed= special=0,-1,-1>')
    special = $network.sent.last[/special=(.*)>/, 1]
    assert_equal [0, -1, -1], special.split(',').map(&:to_i).first(3)   # the game's own reading
    assert_equal 'aaaa0000.bbbb1111.cccc2222', special.split(',')[3]
  end

  def test_gender_and_pp_ups_travel
    $Trainer.party[0].genderflag = 1
    $Trainer.party[0].moves[1].ppup = 3
    connect = Connect.new
    connect.battlehost
    data = $onlineChallengee.split('/g/')
    data[3] = data[3].split('/u/')
    team = connect.get_opponent_team(data)
    assert_equal 1, team.party[0].genderflag
    assert_equal [0, 3], team.party[0].moves.map(&:ppup)
    assert OnlineFix.peer
  end

  def test_a_game_without_the_fix_changes_nothing
    connect = Connect.new
    with_setting(OnlineFix::SETTING, false) { connect.battlehost }
    plain = $onlineChallengee
    assert_equal 5, plain.split('/g/').length
    $game_switches[3004] = true
    connect.choose_field('me', 4, plain, 'Old')
    assert_nil OnlineFix.peer
    assert_equal [plain.split('/g/')[3].split('/u/').length], [1]
    assert_match(/doesn't have Reborn Tools' Online Fix/, $said.join)
    OnlineFix.reset(:host)
    connect.start_battle($onlineChallenger, 1)
    assert $during[2]   # their rules are unknown: own kept
  end

  def challenge_from(rules_on)
    challenger = OnlineFix.with_field('Bo/g/5/g/T/g/' + Connect.new.trainer_to_string + '/g/0')
    challenger.sub!(/rto1\.[01]+/) { "rto1.#{rules_on}" }
    challenger
  end

  def test_the_challenged_player_plays_the_challengers_rules_and_gets_theirs_back
    $game_switches[3003] = true   # this player: AllGen
    connect = Connect.new
    connect.battlehost
    challenger = challenge_from('001001000')   # AnyGo, Unlimited Megas
    connect.choose_field('me', 4, challenger, 'Bo')
    assert_match(/Bo's battle rules: Battle Mode AnyGo, Unlimited Megas on/, $said.join)
    assert_equal :done, connect.start_battle($onlineChallenger, 1)
    assert_equal [false, false, true, false, false, true, false, false, false], $during
    assert_equal [false, true, false], [3002, 3003, 3004].map { |id| $game_switches[id] }
    refute $game_switches[3083]
  end

  def test_own_rules_come_back_when_the_battle_crashes
    $game_switches[3028] = true
    connect = Connect.new
    connect.battlehost
    connect.choose_field('me', 4, challenge_from('000000000'), 'Bo')
    $crash = true
    assert_raises(RuntimeError) { connect.start_battle($onlineChallenger, 1) }
    refute $during[3]
    assert $game_switches[3028]
  end

  def test_the_challenger_keeps_their_own
    $game_switches[3031] = true
    connect = Connect.new
    connect.battlechallenge
    host = OnlineFix.with_field('Bo/g/5/g/T/g/' + connect.trainer_to_string + '/g/2').sub(/rto1\.[01]+/, 'rto1.000000000')
    connect.offer_field(host, :INDOOR, 'Bo')
    connect.start_battle($onlineChallenger, 0)
    assert $during[4]
    assert_empty $said
  end

  def test_a_random_matchup_takes_the_lower_trainer_ids_rules
    connect = Connect.new
    connect.randbat
    lower = OnlineFix.with_field("Bo/g/5/g/T/g/#{connect.trainer_to_string}").sub(/rto1\.[01]+/, 'rto1.000100000')
    data = lower.split('/g/', -1)
    data[3] = data[3].split('/u/')
    connect.start_battle(connect.get_opponent_team(data), 0)
    assert $during[3]
    assert_match(/This battle uses Bo's battle rules: Custom abilities on/, $said.join)

    OnlineFix.reset(:random)
    higher = lower.sub('Bo/g/5/', 'Cy/g/999/')
    data = higher.split('/g/', -1)
    data[3] = data[3].split('/u/')
    connect.start_battle(connect.get_opponent_team(data), 0)
    refute $during[3]
  end

  def test_different_mods_are_told_once
    connect = Connect.new
    other = challenge_from('000000000').sub(/rto1\.0+\.\h+/, 'rto1.000000000.12345678')
    2.times { connect.choose_field('me', 4, other, 'Bo') }
    assert_equal 1, $said.count { |s| s.include?('different version or other mods') }
  end

  def battle
    OnlineFix.instance_variable_set(:@peer, { rules: '0' * 9, print: '' })
    PokeBattle_OnlineBattle.new(Battler.new(:PIKACHU, 50), Battler.new(:EEVEE, 60))
  end

  def test_waiting_for_a_replacement_ends_when_the_other_player_leaves
    b = battle
    connected do |server|
      server.write("<ACTI>\n<BAT dead>\n")
      sleep 0.05
      assert_equal 1, b.pbStartBattle
      assert_equal 1, $ended
      assert_includes $said, 'Other player disconnected.'
      assert_includes $network.sent, '<ACTI>'
    end
  end

  def test_waiting_for_a_replacement_returns_it
    b = battle
    connected do |server|
      server.write("<BAT new=4>\n")
      sleep 0.05
      assert_equal 4, b.waitnewenemy
    end
  end

  def test_a_disconnect_while_waiting_ends_the_battle
    b = battle
    $network.loggedin = false
    assert_equal 0, b.pbStartBattle
    assert_includes $said, 'Disconnected from the server.'
  end

  def test_back_while_waiting_forfeits
    b = battle
    $OnlineBattle = b
    $confirm = true
    Input.pressed = [:b]
    connected do |_server|
      assert_equal 3, b.pbStartBattle
      assert_includes $network.sent, '<BAT dead>'
      assert_includes $said, 'Ann forfeited the match!'
    end
  end

  # The other player leaves while this game waits for their choices: once the battle is over, Back in the menus
  # offers no forfeit.
  def test_nothing_waits_for_choices_once_a_battle_ends
    b = battle
    def (b.instance_variable_get(:@scene)).pbGraphicsUpdate = OnlineFix.sending_choices('<BAT choices=a rseed=b special=-1,-1,-1>')
    connected do |server|
      server.write("<BAT new=1>\n")
      sleep 0.05
      assert_equal 1, b.pbStartBattle
    end
    refute OnlineFix.awaiting?
  end

  def test_the_seed_wait_ending_closes_the_battle_before_it_opens
    b = battle
    connected do |server|
      server.write("<BAT dead>\n")
      sleep 0.05
      assert_equal '0', b.receive_seed
      assert_equal 1, b.pbStartBattle
      assert_includes $said, 'Other player disconnected.'
    end
  end

  # Each game sees itself as "mine": the same battle seen from both sides gives mirrored digests.
  def test_digests_agree_from_both_sides_and_catch_a_difference
    OnlineFix.instance_variable_set(:@peer, { rules: '0' * 9, print: '' })
    here = PokeBattle_OnlineBattle.new(Battler.new(:PIKACHU, 50), Battler.new(:EEVEE, 60))
    there = PokeBattle_OnlineBattle.new(Battler.new(:EEVEE, 60), Battler.new(:PIKACHU, 50))
    OnlineFix.battle_started
    OnlineFix.turn_started(there)
    theirs = OnlineFix.instance_variable_get(:@mine)
    OnlineFix.turn_started(here)
    OnlineFix.received_choices("0,-1,-1,#{theirs}")
    $said.clear
    OnlineFix.drift_notice(here)
    assert_empty $said

    there.battlers[0].hp = 59
    OnlineFix.turn_started(there)
    theirs = OnlineFix.instance_variable_get(:@mine)
    OnlineFix.turn_started(here)
    OnlineFix.received_choices("0,-1,-1,#{theirs}")
    OnlineFix.drift_notice(here)
    OnlineFix.drift_notice(here)
    assert_equal 1, $said.count { |s| s.include?("From turn 1, your game and Rival's no longer agree") }
  end

  def test_digest_follows_the_shared_seed
    OnlineFix.instance_variable_set(:@peer, { rules: '0' * 9, print: '' })
    a = PokeBattle_OnlineBattle.new(Battler.new(:PIKACHU, 50), Battler.new(:EEVEE, 60))
    b = PokeBattle_OnlineBattle.new(Battler.new(:PIKACHU, 50), Battler.new(:EEVEE, 60))
    assert_equal OnlineFix.digest(a), OnlineFix.digest(b)
    b.pbRandom(10)
    refute_equal OnlineFix.digest(a).split('.')[2], OnlineFix.digest(b).split('.')[2]
  end

  def test_loaded_dice_rolls_on_the_shared_seed_between_patched_games
    a = battle
    b = PokeBattle_OnlineBattle.new(Battler.new(:EEVEE, 60), Battler.new(:PIKACHU, 50))
    rolls = 20.times.map { [PokeBattle_Move.new(a).loaded_dice, PokeBattle_Move.new(b).loaded_dice] }
    assert(rolls.all? { |x, y| x == y })
    OnlineFix.reset(nil)   # against an unpatched game it rolls as the game does, leaving the seed alone
    before = Marshal.dump(a.instance_variable_get(:@battleRandom))
    PokeBattle_Move.new(a).loaded_dice
    assert_equal before, Marshal.dump(a.instance_variable_get(:@battleRandom))
  end

  def test_off_leaves_the_battle_to_the_game
    with_setting(OnlineFix::SETTING, false) do
      b = battle
      assert_equal :game_wait, b.pbStartBattle
      assert_equal :game_seed, b.receive_seed
    end
  end
end
