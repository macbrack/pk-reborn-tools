# Online Fix: Reborn's online battles (Scripts/Online/) hold together.
#
# The game plays an online battle in lockstep: the server only passes each player's choices and one shared random
# seed along, and each game works the whole battle out by itself. Nothing checks that the two agree, and a few things
# broke it:
#  - Network#listen kept only the first message of each read and dropped the rest, so two messages arriving together
#    (an <ACTI> ping with the turn's choices, the two <BAT new=> of a double battle) lost one and both games waited
#    forever. A server that closed the connection was never noticed either. Here every message is queued, and a
#    closed connection is a disconnect like any other.
#  - Waiting for the other player's replacement Pokémon or for the seed never looked for a disconnect, so a player
#    who left froze the other's game. Here those waits end the battle with the game's own messages, and Back while
#    waiting offers to forfeit, for when the other game has stopped answering.
#  - Each game used its own battle settings (AllGen's Battle Mode, its CustomAbility, noBaseCrits and Unlimited Megas
#    switches, Postgame for AnyGo's surges, the No Mega and No Z-Move passwords), so two different setups played two
#    different battles. Here both games use the challenger's (MacLeod, 2026-12-30), shown to the challenged player
#    before they accept, and each player's own come back when the battle ends, however it ends. In a random
#    matchup, where nobody challenged, the lower trainer ID's rules apply.
#  - The other player's team arrived without a forced gender or PP Ups, and Loaded Dice rolled outside the shared
#    seed. Here both travel and roll on the battle's own seed.
#  - Each turn both games send a short digest of the battle as they see it; if the two ever differ, both players are
#    told from which turn.
# All of it rides in extra fields after the game's own: an unpatched game reads only the fields it knows (its parsing
# splits the strings and takes fixed positions), so it can still battle a patched one, though without these fixes.
# Both players need the pack for the battle to be kept the same; the message queue and the disconnect handling help
# a patched player on their own. A dropped battle can't be resumed: only the Reborn team's server could do that.

require 'zlib'

module OnlineFix
  SETTING = :online_fix
  MARK = 'rto1'   # the pack's field: this version's layout. A later layout gets a new mark.
  # The switches that change an online battle, in the order the field sends them. Reborn's 407 and 790 are its
  # :No_Mega_Evolution and :No_Z_Move passwords; the rest are AllGen's (patch/Mods/AllGen Reborn.rb, Battle.rb,
  # Battler.rb, Battle_Move.rb). The Battle Mode is three switches, one per mode.
  RULES = [3002, 3003, 3004, 3028, 3031, 3083, 1305, 407, 790].freeze
  MODES = { 3003 => 'AllGen', 3004 => 'AnyGo' }.freeze   # any other: Reborn
  NAMES = { 3028 => 'Custom abilities', 3031 => 'No basic critical hits', 3083 => 'Unlimited Megas',
            1305 => 'Postgame field surges', 407 => 'No Mega Evolution', 790 => 'No Z-Moves' }.freeze
  CONNECTOR = 'patch/Mods/zzzz_draft_connector.rb'   # syncs the draft, never touches a battle

  # Ends an online battle from inside one of its waits. Not a StandardError: PBDebug.logonerr, around each phase of
  # the battle, swallows those.
  class Ended < Exception
    attr_reader :decision

    def initialize(decision, text = nil)
      super(text.to_s)
      @decision = decision
    end
  end

  @told ||= {}   # opponent's name => true: the warning about their game, once a session

  class << self
    attr_reader :peer

    def on?
      RebornSettings.on?(SETTING)
    end

    # Both games have the fix: the rules are the same, the digests and Loaded Dice are kept.
    def both?
      on? && !@peer.nil?
    end

    # --- What a game sends -----------------------------------------------------------------------------------

    def field
      "#{MARK}.#{rules_now}.#{fingerprint}"
    end

    def rules_now
      RULES.map { |id| $game_switches[id] ? '1' : '0' }.join
    end

    # The game's version and every script mod that isn't this pack's or the draft connector's: two games that differ
    # here can work a battle out differently.
    def fingerprint
      @fingerprint ||= begin
        ours = (RebornTools::FILES + [CONNECTOR]).map(&:downcase)
        files = Dir.glob('patch/Mods/*.rb').sort.reject { |f| ours.include?(f.downcase) }
        crc = Zlib.crc32("#{GAMETITLE}|#{GAMEVERSION}")
        files.each { |f| crc = Zlib.crc32(File.basename(f).downcase + File.binread(f), crc) }
        format('%08x', crc)
      end
    rescue StandardError
      '00000000'
    end

    # A trainer string ("/g/"-joined: name, ID, type, team, doubles) with the pack's field after the game's five. A
    # random matchup's has four: the fifth stays empty, as the game never reads it there.
    def with_field(trainer)
      parts = trainer.to_s.split('/g/', -1)
      parts << '' while parts.length < 5
      parts[5] = field
      parts.first(6).join('/g/')
    end

    # A Pokémon's extra fields after the game's 41 ("^%*"-joined): its forced gender ('-' when none) and each move's
    # PP Ups. The last is never empty, since an empty last field would vanish in the game's split.
    def mon_fields(pokemon)
      gender = pokemon.genderflag.nil? ? '-' : pokemon.genderflag.to_s
      ups = (0...4).map { |i| pokemon.moves[i] ? pokemon.moves[i].ppup.to_i : 0 }.join(',')
      [gender, ups]
    end

    # --- What a game receives --------------------------------------------------------------------------------

    # The other game's field, or nil from a game without the fix.
    def parse(text)
      mark, rules, print = text.to_s.split('.')
      return nil unless mark == MARK && rules.to_s.match?(/\A[01]{#{RULES.length}}\z/)
      { rules: rules, print: print.to_s }
    end

    # The other player's team, just built by the game from their trainer string (`data`: its parts, the team split).
    def take_team(data, trainer)
      @peer = parse(data[5])
      @peer_id = [data[1].to_i, data[0].to_s] if @peer
      return unless @peer
      Array(data[3]).each_with_index do |text, i|
        pokemon = trainer.party[i]
        fields = text.to_s.split('^%*')
        next if pokemon.nil? || fields.length < 43
        pokemon.setGender(fields[41].to_i) if fields[41] != '-'
        fields[42].split(',').each_with_index do |ups, m|
          pokemon.moves[m].ppup = ups.to_i if pokemon.moves[m]
        end
      end
    end

    # Forgets the last opponent, as a new challenge, wait or matchup begins.
    def reset(mode)
      @mode = mode
      @peer = nil
      @peer_id = nil
      @shown = false
    end

    # --- The rules -------------------------------------------------------------------------------------------

    # The rules this battle uses: the challenger's; in a random matchup, the lower trainer ID's (then name's).
    def rules_for_battle
      return nil unless both?
      theirs = case @mode
               when :host then true
               when :random then (@peer_id <=> [$Trainer.id.to_i, $Trainer.name.to_s]) < 0
               end
      theirs ? @peer[:rules] : nil
    end

    def apply(rules)
      @saved = RULES.map { |id| $game_switches[id] }
      RULES.each_with_index { |id, i| $game_switches[id] = rules[i] == '1' }
    end

    def restore
      return unless @saved
      RULES.each_with_index { |id, i| $game_switches[id] = @saved[i] }
      @saved = nil
    end

    # Where `rules` differ from this game's own, in words: "Battle Mode AnyGo, Unlimited Megas on".
    def differences(rules)
      mine = rules_now
      out = []
      out << _INTL("Battle Mode {1}", mode_name(rules)) if mode_name(rules) != mode_name(mine)
      RULES.each_with_index do |id, i|
        next unless NAMES[id] && rules[i] != mine[i]
        out << _INTL("{1} {2}", _INTL(NAMES[id]), rules[i] == '1' ? _INTL("on") : _INTL("off"))
      end
      out
    end

    def mode_name(rules)
      id = RULES.each_with_index.find { |rid, i| MODES[rid] && rules[i] == '1' }
      _INTL(id ? MODES[id[0]] : 'Reborn')
    end

    # Before the challenged player answers, or before a random matchup begins: whose rules apply, and whether the two
    # games differ. `rules` is the other player's, applied here.
    def tell(name, peer, applied:)
      unless peer
        return if @told[name]
        @told[name] = true
        Kernel.pbMessage(_INTL("{1} doesn't have Reborn Tools' Online Fix, so each game uses its own battle " \
                               "settings, and the battle can go out of step if they differ.", name))
        return
      end
      if applied && !(diff = differences(peer[:rules])).empty?
        Kernel.pbMessage(_INTL("This battle uses {1}'s battle rules: {2}. Yours come back afterwards.",
                               name, diff.join(', ')))
      end
      return if peer[:print] == fingerprint || @told[name]
      @told[name] = true
      Kernel.pbMessage(_INTL("{1}'s game has a different version or other mods, so the battle can go out of step.",
                             name))
    end

    def shown!
      @shown = true
    end

    def shown?
      @shown
    end

    # --- The battle ------------------------------------------------------------------------------------------

    # Back while waiting for the other player: forfeit, as the game's Run does. Before the battle's scene opens (the
    # wait for the seed) the question goes in a plain message box.
    def forfeit_check(battle)
      return unless Input.trigger?(Input::B)
      question = _INTL("Would you like to forfeit the match and quit now?")
      return unless battle ? battle.pbDisplayConfirm(question) : Kernel.pbConfirmMessage(question)
      said = _INTL("{1} forfeited the match!", $Trainer.name)
      battle ? battle.pbDisplay(said) : Kernel.pbMessage(said)
      @awaiting = false
      $network.send("<BAT dead>")
      raise Ended.new(3)
    end

    # One wait for the other game: the first match of `pattern` in what arrives. A disconnect, the other player
    # leaving or this one forfeiting (Back, once the battle is on screen) ends the battle instead (Ended).
    def wait(battle, pattern, idle: nil)
      loop do
        idle&.call
        Input.update
        raise Ended.new(0, _INTL("Disconnected from the server.")) unless $network.loggedin
        message = $network.listen
        case message
        when /<ACTI>/ then $network.send("<ACTI>")
        when pattern then return Regexp.last_match(1)
        when /<BAT dead>/ then raise Ended.new(1, _INTL("Other player disconnected."))
        when /\A<DSC/ then raise Ended.new(0, _INTL("Disconnected from the server."))
        end
        forfeit_check(battle)
      end
    end

    # The battle as one game sees it, at the start of a turn: "mine.theirs.shared", each part a CRC of plain values.
    # The other game's "mine" is this one's "theirs".
    def digest(battle)
      battlers = battle.battlers
      sides = [[0, 2], [1, 3]].map do |indices|
        indices.select { |i| i < 2 || battle.doublebattle }.map { |i| battler_facts(battlers[i]) }
      end
      parties = [battle.party1, battle.party2].map do |party|
        Array(party).map { |p| p && [p.species, p.hp, p.status, p.item] }
      end
      field = battle.field
      shared = [battle.turncount, battle.weather, battle.weatherduration, field&.effect, field&.counter,
                Marshal.dump(battle.instance_variable_get(:@battleRandom))]
      [crc([sides[0], parties[0]]), crc([sides[1], parties[1]]), crc(shared)].join('.')
    rescue StandardError
      nil
    end

    def battler_facts(b)
      return nil if b.nil?
      [b.species, b.hp, b.totalhp, b.status, b.statusCount, b.item, b.ability, b.type1, b.type2, b.gender,
       b.attack, b.defense, b.spatk, b.spdef, b.speed, plain(b.stages),
       Array(b.moves).map { |m| m && [m.move, m.pp] }]
    end

    # --- Each turn's check -----------------------------------------------------------------------------------

    def turn_started(battle)
      @mine = both? ? digest(battle) : nil
      @turn = battle.turncount
    end

    # The specials list the game sends with its choices ("mega,z,burst"), with this turn's digest after them.
    def sending_choices(message)
      @awaiting = true
      return message unless @mine && message.end_with?('>')
      message[0...-1] + ",#{@mine}>"
    end

    # Between sending this turn's choices and the other game's arriving: the game's own wait, where Back forfeits.
    def awaiting?
      @awaiting
    end

    def received_choices(specials)
      @awaiting = false
      theirs = specials.to_s.split(',')[3].to_s.split('.')
      mine = @mine.to_s.split('.')
      return if theirs.length != 3 || mine.length != 3 || @drifted
      @drifted = @turn unless theirs[0] == mine[1] && theirs[1] == mine[0] && theirs[2] == mine[2]
    end

    # Said once, at the turn the two games first disagree.
    def drift_notice(battle)
      return unless @drifted && !@drift_told
      @drift_told = true
      $network.log("Online Fix: the two games disagree from turn #{@drifted + 1}") rescue nil
      battle.pbDisplay(_INTL("From turn {1}, your game and {2}'s no longer agree on this battle, so each of you " \
                             "may see something different.", @drifted + 1, battle.opponent.name))
    end

    def battle_started
      battle_ended
      @drifted = nil
      @drift_told = false
    end

    # However a battle ends (the game's own wait seeing the other player leave included), nothing waits for choices:
    # Back in the menus afterwards must not offer to forfeit it.
    def battle_ended
      @awaiting = false
      @mine = nil
    end

    private

    def crc(value)
      format('%08x', Zlib.crc32(plain(value).inspect))
    end

    # Values only, never an object's address or its inspect: both games must write the same text.
    def plain(value)
      case value
      when Array then value.map { |v| plain(v) }
      when Hash then value.keys.sort_by(&:to_s).map { |k| [k.to_s, plain(value[k])] }
      when Integer, Float, String, Symbol, true, false, nil then value
      else value.class.name
      end
    end
  end
end

RebornSettings.add(OnlineFix::SETTING, "Online Fix",
                   "Online battles: no lost turns, clear messages when a player drops, the challenger's rules for both.")

# --- The connection (Scripts/Online/Network.rb) ----------------------------------------------------------------

# The game's listen, every message kept: what a read brings beyond the first waits in a queue for the next call. A
# read of nothing means the server closed the connection.
RebornHook.around('Network', :listen, :online_fix) do |game|
  next game.call unless OnlineFix.on?
  # The game's own wait for the other player's choices (its loop in pbStartBattle) reads the network every frame:
  # Back there offers to forfeit, as in the waits below.
  OnlineFix.forfeit_check($OnlineBattle) if $OnlineBattle && OnlineFix.awaiting?
  @reborn_queue ||= []
  unless @reborn_queue.empty?
    message = @reborn_queue.shift
    OnlineFix.received_choices(Regexp.last_match(1)) if message =~ /<BAT choices=.* special=(.*)>/
    next message
  end
  next "<DSC reason=missing network socket>" if @socket.nil?
  begin
    next "" if IO.select([@socket], nil, nil, 0.01).nil?
    data = @socket.recv(0xFFFF)
    raise EOFError, "the server closed the connection" if data.nil? || data.empty?
    lines = data.split("\n", -1)
    lines[0] = @previous_chunk + lines[0] if @previous_chunk
    @previous_chunk = nil
    last = lines.pop
    @previous_chunk = last if last && last != ''
    lines.each do |line|
      # A stray byte (a name typed in another encoding) would make every match below raise: drop it instead.
      line.force_encoding(Encoding::UTF_8).scrub!
      next if line == '' || line =~ /<PNG>/
      log("IN " + mask(line))
      @loggedin = false if line =~ /\A<DSC/
      @reborn_queue << line
    end
    message = @reborn_queue.shift || ""
    OnlineFix.received_choices(Regexp.last_match(1)) if message =~ /<BAT choices=.* special=(.*)>/
    message
  rescue SystemCallError, SocketError, IOError, EOFError => e   # every way a socket fails: the connection is gone
    @loggedin = false
    @socket.close rescue nil
    File.write(RTP.getSaveFolder + '/network.log', "#{e.class}\n#{e.message}\n", mode: 'a+') rescue nil
    "<DSC reason=#{e.message}>"
  end
end

# What the game sends, with the pack's additions: a challenge's trainer string gets the pack's field, and a turn's
# choices this turn's digest.
RebornHook.around('Network', :send, :online_fix) do |game, message|
  next game.call(message) unless OnlineFix.on? && message.is_a?(String)
  if message.start_with?('<BATCHAL ') && (m = message.match(/\A(<BATCHAL user=.* trainer=)(.*)( name=[^>]*>)\z/m))
    message = m[1] + OnlineFix.with_field(m[2]) + m[3]
  elsif message.start_with?('<BAT choices=') && $OnlineBattle
    message = OnlineFix.sending_choices(message)
  end
  game.call(message)
end

# --- Challenges, waits and matchups (Scripts/Online/Connect&Register&Login&New.rb) -------------------------------

{ battlechallenge: :challenger, battlehost: :host, randbat: :random }.each do |name, mode|
  RebornHook.around('Connect', name, :online_fix) do |game, *args|
    next game.call(*args) unless OnlineFix.on?
    OnlineFix.reset(mode)
    result = game.call(*args)
    # The host's and a matchup's own trainer string waits here until it is sent; the challenger's goes in Network#send.
    $onlineChallengee = OnlineFix.with_field($onlineChallengee) if mode != :challenger && $onlineChallengee
    result
  end
end

RebornHook.around('Connect', :trainer_to_string, :online_fix) do |game|
  text = game.call
  next text unless OnlineFix.on?
  text.split('/u/', -1).each_with_index.map do |mon, i|
    pokemon = $Trainer.party[i]
    pokemon ? ([mon] + OnlineFix.mon_fields(pokemon)).join('^%*') : mon
  end.join('/u/')
end

RebornHook.around('Connect', :get_opponent_team, :online_fix) do |game, data|
  trainer = game.call(data)
  OnlineFix.take_team(data, trainer) if OnlineFix.on?
  trainer
end

# The challenged player sees the challenger's rules, and any difference between the games, before they answer.
RebornHook.around('Connect', :choose_field, :online_fix) do |game, player, result, opponent, name|
  if OnlineFix.on? && result == 4
    OnlineFix.tell(name, OnlineFix.parse(opponent.to_s.split('/g/', -1)[5]), applied: true)
    OnlineFix.shown!
  end
  game.call(player, result, opponent, name)
end

# The challenger keeps their own rules; they hear only whether the two games differ.
RebornHook.around('Connect', :offer_field, :online_fix) do |game, opponent, field, name|
  if OnlineFix.on?
    OnlineFix.tell(name, OnlineFix.parse(opponent.to_s.split('/g/', -1)[5]), applied: false)
    OnlineFix.shown!
  end
  game.call(opponent, field, name)
end

# The battle runs on the rules chosen above; the player's own come back however it ends. A random matchup says
# whose rules apply here, as nobody was asked before.
RebornHook.around('Connect', :start_battle, :online_fix) do |game, opponent, *args|
  next game.call(opponent, *args) unless OnlineFix.on?
  rules = OnlineFix.rules_for_battle
  begin
    OnlineFix.tell(opponent.name, OnlineFix.peer, applied: !rules.nil?) unless OnlineFix.shown?
    OnlineFix.apply(rules) if rules
    game.call(opponent, *args)
  ensure
    OnlineFix.restore
  end
end

# --- The battle (Scripts/Online/Battle_Online.rb) --------------------------------------------------------------

RebornHook.around('PokeBattle_OnlineBattle', :pbStartBattle, :online_fix) do |game, *args|
  next game.call(*args) unless OnlineFix.on?
  OnlineFix.battle_started
  if (early = @reborn_ended)   # the wait for the seed ended before the battle could begin
    @decision = early.decision
    Kernel.pbMessage(early.message) unless early.message.empty?
    next @decision
  end
  begin
    game.call(*args)
  rescue OnlineFix::Ended => e
    @decision = e.decision
    pbDisplay(e.message) unless e.message.empty?
    pbEndOfBattle
    @decision
  ensure
    OnlineFix.battle_ended
  end
end

RebornHook.around('PokeBattle_OnlineBattle', :waitnewenemy, :online_fix) do |game|
  next game.call unless OnlineFix.on?
  pbDisplay(_INTL("Waiting..."))
  OnlineFix.wait(self, /<BAT new=(.*)>/, idle: -> { @scene.pbGraphicsUpdate }).to_i
end

# Asked while the battle is being made, before its scene opens: an ending here waits for pbStartBattle to say it.
RebornHook.around('PokeBattle_OnlineBattle', :receive_seed, :online_fix) do |game|
  next game.call unless OnlineFix.on?
  $network.send("<BAT seed turn=#{@turncount}>")
  begin
    seed = OnlineFix.wait(nil, /<BAT seed=(.*)>/, idle: -> { @scene.pbGraphicsUpdate })
    @tiebreak = @tiebreak ^ pbRandom(2)
    seed
  rescue OnlineFix::Ended => e
    @reborn_ended = e
    "0"
  end
end

RebornHook.around('PokeBattle_OnlineBattle', :pbCommandPhase, :online_fix) do |game, *args|
  OnlineFix.turn_started(self) if OnlineFix.on?
  game.call(*args)
end

RebornHook.around('PokeBattle_OnlineBattle', :pbAttackPhase, :online_fix) do |game, *args|
  OnlineFix.drift_notice(self) if OnlineFix.on?
  game.call(*args)
end

# Loaded Dice rolls with Kernel#rand (AllGen's Battle_MoveEffects.rb), which each game rolls differently. In an
# online battle between two patched games it rolls on the battle's shared seed, as every other roll does.
if defined?(PokeBattle_Move)
  class PokeBattle_Move
    def rand(*args)
      if args.length == 1 && args[0].is_a?(Integer) && args[0] > 0 && @battle.respond_to?(:isOnline?) &&
         @battle.isOnline? && OnlineFix.both?
        @battle.pbRandom(args[0])
      else
        Kernel.rand(*args)
      end
    end
  end
end
