# Reborn Tools: what the pack's mods share. Keep this file; the others can each be deleted.
#
#  - RebornHook: the one way the pack wraps a method of the game, safe over an F12 soft reset.
#  - RebornDraft: the draft connector's roster, for mods that favour or mark drafted Pokémon, and its draft's limits on
#    the pack's settings.
#  - RebornPokegear: the buttons the pack's mods add to the Pokégear, and the two columns every button sits in.
#  - RebornSettings: each mod's on/off switch and values, set on the title screen and kept for every save.
#  - RebornTools: the optional updater. It looks for a newer release once as the game starts, says so once on the
#    overworld, and offers "Update Reborn Tools" on the title screen. Declining changes nothing. It installs only a
#    release signed by this repository's release workflow, and only ever writes the pack's own files.
#
# The name sorts before the pack's other files, which need it.

# RebornHook.around('Scene_Pokegear', :setup, :healer) { |game, *args| game.call(*args) }
#
# The block runs as the method (self is the game's object) and gets the game's own method as `game`.
#
# Why not prepend: mkxp-z's F12 reset runs every script again in the same Ruby, where a prepended module is still in
# place. A script that then wraps the same method by alias finds the prepended one, whose super is that new wrapper:
# endless recursion. An alias wrapper survives a later alias, an earlier one and a reset. Where another mod has
# already prepended the method, the hook is prepended too, or wrapping by alias would loop the same way.
# Ported from the draft connector's core/hook.rb.
module RebornHook
  @made ||= {}  # [class, method name] => { wrapper's name => tag }: every wrapper put on, kept over a reset
  @prepended ||= {}

  class << self
    # `owner` names the class or module (one the game lacks is skipped); `singleton: true` wraps a module function.
    def around(owner_name, name, tag, singleton: false, &body)
      return unless Object.const_defined?(owner_name)
      owner = Object.const_get(owner_name)
      owner = owner.singleton_class if singleton
      return unless owner.method_defined?(name) || owner.private_method_defined?(name)
      holder = Module.new
      holder.send(:define_method, :run, &body)   # a method's semantics, bound to the game's object at each call
      body = holder.instance_method(:run)
      if owner.ancestors.take_while { |a| a != owner }.include?(owner.instance_method(name).owner)
        prepend_layer(owner, name, tag, body)
      elsif !chain(owner, name).include?(tag)
        alias_layer(owner, name, tag, body)
      end
    end

    private

    def inner(name, tag)
      :"reborn_tools_#{tag}_game_#{name}"
    end

    # The pack's wrappers on the method now, outermost first, so none is put on twice.
    def chain(owner, name)
      made = @made[[owner, name]] || {}
      found = []
      method = owner.instance_method(name)
      while method.owner == owner && (tag = made[method.original_name]) && !found.include?(tag)
        found << tag
        method = owner.instance_method(inner(name, tag))
      end
      found
    end

    def alias_layer(owner, name, tag, body)
      game = owner.instance_method(name)
      hook = :"reborn_tools_#{tag}_#{name}"
      visibility = owner.private_method_defined?(name) ? :private : :public
      owner.send(:define_method, hook) do |*args, **kw, &blk|
        body.bind_call(self, ->(*a, **k, &b) { game.bind_call(self, *a, **k, &(b || blk)) }, *args, **kw, &blk)
      end
      owner.send(:alias_method, inner(name, tag), name)
      owner.send(:alias_method, name, hook)
      owner.send(:private, inner(name, tag), hook)
      owner.send(visibility, name)
      (@made[[owner, name]] ||= {})[hook] = tag
    end

    def prepend_layer(owner, name, tag, body)
      mod = (@prepended[[owner, tag]] ||= Module.new)
      mod.send(:define_method, name) do |*args, **kw, &blk|
        body.bind_call(self, ->(*a, **k, &b) { super(*a, **k, &(b || blk)) }, *args, **kw, &blk)
      end
      mod.send(:private, name) if owner.private_method_defined?(name)
      owner.prepend(mod) unless owner.ancestors.include?(mod)
    end
  end
end

# The draft connector's roster (macbrack/pk-draft-connector, DraftRoster), for the mods that favour or mark drafted
# Pokémon. The connector is optional and loads after the pack, so it is looked up at each call; without it, or while
# its draft isn't in force (no link, an empty roster, playing as someone else), in_force? is false.
module RebornDraft
  class << self
    def in_force?
      !!(defined?(DraftRoster) && DraftRoster.respond_to?(:in_force?) && DraftRoster.respond_to?(:drafted?) &&
         DraftRoster.in_force?)
    end

    # A screen showing drafted marks opened: have the connector read its roster now, as it does for the party and PC.
    def soon
      DraftRoster.soon if defined?(DraftRoster) && DraftRoster.respond_to?(:soon)
    end

    # Whether a species in this form is drafted: a pick is a whole family, and a regional form drafted on its own is
    # told apart from the base form (DraftRoster.drafted?). Ask only while in_force?.
    def drafted?(species, form)
      data = $cache.pkmn[species, form] || $cache.pkmn[species]
      !!(data && DraftRoster.drafted?(data.dexnum, form))
    end

    # The draft's limits on the pack's settings (the bot's /fairplay tools, which the connector reads beside the
    # roster: DraftLimits): {setting's name => false (kept off) or the most it may be}, while the save being played is
    # linked to the draft. Empty without the connector, a link or any limit.
    def limits
      return {} unless defined?(DraftLimits) && DraftLimits.respond_to?(:for)
      found = DraftLimits.for(PACK)
      found.is_a?(Hash) ? found : {}
    rescue StandardError
      {}
    end
  end

  PACK = 'reborn-tools'   # the pack's name to the bot (its dataset's signed_patches) and so to the connector
end

# The pack's Pokégear buttons. A mod adds one with RebornPokegear.add; the core owns the hooks on the game's Pokégear
# (Scripts/Pokegear.rb, replaced by AllGen's patch/Mods/RebornPokegear.rb), so every button goes in one way. The core
# also lays every button, the game's and the pack's, out in two columns: one column of the game's buttons stops
# fitting on screen at nine. Down and Up run down a column and on into the next, as the game's menu moves; Left and
# Right cross between the columns.
module RebornPokegear
  BUTTON_HEIGHT = 52   # one half of Graphics/Pictures/Pokegear/pokegearButton
  WIDTH = 240          # a button in a column: the game's 276-wide art with some of its plain middle cut out
  CAP = 16             # kept whole at the art's right end: its cut corner (the cut sits right of the longest label)
  GAP = 8              # between the columns
  STEP = 60            # the most room a row takes; less when there are many rows

  @apps ||= {}       # tag => [label, shown, open], in load order; a mod loaded again replaces its own
  @count = 0         # buttons on the Pokégear being opened

  class << self
    attr_accessor :count

    # `shown` says whether the button appears now; `open` gets the button's index (to come back to it).
    def add(tag, label, shown:, open:)
      @apps[tag] = [label, shown, open]
    end

    def shown
      @apps.values.select { |_, shown, _| shown.call }
    end

    def rows
      [(@count + 1) / 2, 1].max
    end

    # Button `index`'s [x, y]: the left column fills first, both columns centred on screen.
    def place(index)
      column, row = index.divmod(rows)
      room = Graphics.height - BUTTON_HEIGHT
      step = rows > 1 ? [room / (rows - 1), STEP].min : 0
      left = (Graphics.width - 2 * WIDTH - GAP) / 2
      [left + column * (WIDTH + GAP), (room - step * (rows - 1)) / 2 + row * step]
    end

    # The button beside `index` (`side` -1 left, 1 right), or nil. The right column's last row can be empty: Right
    # from beside it goes to the right column's last button.
    def across(index, side)
      to = index + side * rows
      to = @count - 1 if side > 0 && to >= @count && index < rows && @count > rows
      to if to >= 0 && to < @count && to != index
    end

    # The narrow art for a button whose full-width art the game has just drawn (text and icon sit left of the cut).
    def narrow(full, into)
      into ||= Bitmap.new(WIDTH, full.height)
      into.clear
      into.blt(0, 0, full, Rect.new(0, 0, WIDTH - CAP, full.height))
      into.blt(WIDTH - CAP, 0, full, Rect.new(full.width - CAP, 0, CAP, full.height))
      into
    end
  end
end

RebornHook.around('Scene_Pokegear', :setup, :pokegear) do |game|
  game.call
  @reborn_pokegear = {}
  RebornPokegear.shown.each do |label, _, open|
    @reborn_pokegear[@buttons.length] = open
    @buttons << _INTL(label)
  end
  RebornPokegear.count = @buttons.length
end

RebornHook.around('Scene_Pokegear', :checkChoice, :pokegear) do |game|
  index = @sprites["command_window"].index
  open = @reborn_pokegear && @reborn_pokegear[index]
  next game.call unless open
  pbPlayDecisionSE()
  open.call(index)
end

RebornHook.around('Scene_Pokegear', :update_command, :pokegear) do |game|
  window = @sprites["command_window"]
  side = if Input.trigger?(Input::RIGHT) then 1
         elsif Input.trigger?(Input::LEFT) then -1
         end
  to = side && RebornPokegear.across(window.index, side)
  next game.call unless to
  pbPlayCursorSE()
  window.index = to
end

RebornHook.around('PokegearButton', :initialize, :pokegear) do |game, _x, _y, name = "", index = 0, *rest|
  game.call(*RebornPokegear.place(index), name, index, *rest)
end

# The game draws on its full-width bitmap (@contents) as ever; the sprite shows the narrow copy.
RebornHook.around('PokegearButton', :refresh, :pokegear) do |game|
  self.bitmap = @contents
  game.call
  @reborn_narrow = RebornPokegear.narrow(@contents, @reborn_narrow)
  self.bitmap = @reborn_narrow
end

RebornHook.around('PokegearButton', :dispose, :pokegear) do |game|
  @reborn_narrow&.dispose
  game.call
end

# Each mod's settings: an on/off switch, or a list of values where "off" is one of them. A mod registers its own with
# RebornSettings.add and asks RebornSettings.on? or .value where it acts; a setting nobody changed keeps the mod as it
# has always been. They are set on the title screen's "Reborn Tools Settings" (a screen like the game's Options) and
# kept in one file next to Game.exe, so every save plays with the same ones and the title screen, where no save is
# loaded yet, can show them. The file holds only what the player chose: a mod deleted and put back keeps its choice.
#
# A draft can limit them (MacLeod, 2026-12-27: the league's admins set it with the bot's /fairplay tools): a setting
# kept off, or an amount kept at most so much. The limits hold only while the draft's linked save is played
# (RebornDraft.limits) and only in what the mods read (`value`, `on?`): the player's own choices stay in the file and
# come back in every other save. The connector reports the values in force, so the bot sees a game that doesn't keep
# to them (an older pack, an edited one).
module RebornSettings
  FILE = 'reborn_tools_settings.txt'
  TITLE = 'Reborn Tools Settings'
  # `off`: what an amount setting turned off is worth to a limit (the Candy Multiplier's 1x, the Power items' 32).
  # `worths`: for a setting whose values aren't amounts, what each is worth to a limit, in the order of `values`, so a
  # limit's number is the most a value may be worth (Candy Sell Value: Off 2, Scaled 1, Zero 0, so a draft can require
  # Scaled or Zero). The bot's dataset gives the same numbers (signed_patches: reborn-tools: settings: levels).
  Setting = Struct.new(:tag, :name, :values, :labels, :default, :description, :off, :worths)

  @settings ||= {}   # tag => Setting, in load order; a mod loaded again replaces its own
  @chosen = nil      # tag name => the value the player chose, read from FILE when first asked

  class << self
    # `values` are what the mod reads back, `false` being off; `labels` are what the screen shows for them.
    # `off`, for an amount: what off is worth; `worths`, for other values: what each is worth (see Setting).
    def add(tag, name, description, values: [false, true], labels: nil, default: true, off: 0, worths: nil)
      labels ||= values.map { |v| label(v) }
      @settings[tag] = Setting.new(tag, name, values, labels, default, description, off, worths)
    end

    def list
      @settings.values
    end

    def any?
      !@settings.empty?
    end

    # What the mod acts on: the player's choice (`own`), kept within the draft's limit while its save is played.
    def value(tag)
      setting = @settings[tag]
      setting && within(setting, own(tag))
    end

    # The value in force as the draft connector reports it to the bot (watch.tools): a value with worths as its worth,
    # off as false, since the report carries only on, off and numbers (Candy Sell Value: Scaled 1, Zero 0).
    def reported(tag)
      setting = @settings[tag]
      v = setting && value(tag)
      setting&.worths && v != false ? worth(setting, v) : v
    end

    # The player's own choice, or the default: what the title screen shows and the file keeps.
    def own(tag)
      setting = @settings[tag]
      return nil if setting.nil?
      v = chosen[tag.to_s]
      setting.values.include?(v) ? v : setting.default
    end

    # The draft's limit on this setting while its save is played: false (kept off), the most a value may be worth, or
    # nil.
    def limit(tag)
      setting = @settings[tag]
      return nil if setting.nil?
      lim = RebornDraft.limits[tag.to_s]
      lim == false || (lim.is_a?(Integer) && numbered?(setting)) ? lim : nil
    end

    # The values a mod may offer the player now (the Power items' Bag menu): those within the limit.
    def allowed(tag)
      setting = @settings[tag]
      return [] if setting.nil?
      setting.values.select { |v| within(setting, v) == v }
    end

    # The settings the draft holds below the player's own choice now: [[setting, the value in force]...].
    def held
      list.map { |s| [s, value(s.tag)] }.reject { |s, v| v == own(s.tag) }
    end

    def on?(tag)
      value(tag) != false
    end

    # Whether the player has chosen this one, as opposed to it being at its default.
    def chosen?(tag)
      setting = @settings[tag]
      !setting.nil? && setting.values.include?(chosen[tag.to_s])
    end

    # Keeps a choice for this session; `save` writes the file. Setting what is already chosen records nothing.
    def set(tag, v)
      setting = @settings[tag]
      return if setting.nil? || !setting.values.include?(v) || v == own(tag)
      chosen[tag.to_s] = v
    end

    # Writes every choice. Never raises: in a read-only folder the choices still last until the game closes.
    def save
      lines = ["# Reborn Tools settings. Change them on the title screen: #{TITLE}."]
      chosen.each { |name, v| lines << "#{name} = #{v == true ? 'on' : v == false ? 'off' : v}" }
      File.write(FILE, lines.join("\n") + "\n")
      true
    rescue StandardError => e
      echoln("Reborn Tools settings not saved: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      false
    end

    # Forgets what was read, so the file is read again when next asked.
    def reload
      @chosen = nil
    end

    # Once per map frame: when the draft holds any of the player's choices lower in this save, says which once, on a
    # quiet overworld, and again whenever that changes (a rule changed, another save loaded).
    def tick
      @frames = (@frames || 0) + 1
      return if @frames < RebornTools::CHECK_EVERY
      @frames = 0
      now = held.map { |s, v| "#{_INTL(s.name)}: #{s.labels[s.values.index(v) || 0]}" }
      return if now == (@told || []) || !RebornTools.quiet?
      @told = now
      return if now.empty?
      Kernel.pbMessage(_INTL("Your draft limits Reborn Tools in this save: {1}. Your own choices stay as they are " \
                             "in your other saves.", now.join(", ")))
    rescue StandardError => e
      @frames = -1_000_000   # a fault must never stop the game: no more notices this session
      echoln("Reborn Tools limits notice switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # The title screen's entry: a screen laid out like the game's Options, one line per setting.
    def open
      return unless defined?(RebornSettingsScene)
      pbFadeOutIn(99999) { PokemonOption.new(RebornSettingsScene.new).pbStartScreen }
      save
    end

    private

    def label(v)
      v == true ? _INTL("On") : v == false ? _INTL("Off") : v.to_s
    end

    # Whether a number can limit the setting: an amount, or values with worths.
    def numbered?(setting)
      setting.worths || setting.values.any? { |v| v.is_a?(Integer) }
    end

    # What a value is worth to a limit: its worth where the setting gives them, else an amount's number, off's `off`.
    def worth(setting, v)
      return setting.worths[setting.values.index(v) || 0].to_i if setting.worths
      v == false ? setting.off.to_i : v.to_i
    end

    # `v` kept within the setting's limit: off when the draft keeps it off; an amount over the most it allows comes
    # down to the largest value within it (off, if no other is).
    def within(setting, v)
      lim = limit(setting.tag)
      return v if lim.nil?
      return false if lim == false
      return v if worth(setting, v) <= lim
      setting.values.select { |x| worth(setting, x) <= lim }.max_by { |x| worth(setting, x) } || false
    end

    def chosen
      @chosen ||= read
    end

    # "name = on|off|number" lines; anything else, and a value its mod doesn't offer, counts as not chosen.
    def read
      return {} unless File.exist?(FILE)
      File.readlines(FILE).each_with_object({}) do |line, found|
        m = line.match(/\A\s*([a-z0-9_]+)\s*=\s*(\S+)\s*\z/)
        next unless m
        found[m[1]] = case m[2]
                      when 'on' then true
                      when 'off' then false
                      when /\A\d+\z/ then m[2].to_i
                      else m[2]
                      end
      end
    rescue StandardError
      {}
    end
  end

  # One line of the settings screen. The game's Window_PokemonOption draws an option that is neither an EnumOption nor
  # a NumberOption as its current label alone, which Left and Right step through: the room a row has never runs out.
  class Option
    def initialize(setting)
      @setting = setting
    end

    def name
      _INTL(@setting.name)
    end

    def values
      @setting.labels
    end

    def get
      @setting.values.index(RebornSettings.own(@setting.tag)) || 0
    end

    def set(index)
      RebornSettings.set(@setting.tag, @setting.values[index])
    end

    def description
      text = _INTL(@setting.description)
      lim = RebornSettings.limit(@setting.tag)
      return text if lim.nil?
      held = @setting.labels[@setting.values.index(RebornSettings.value(@setting.tag)) || 0]
      text + " " + _INTL("Your draft keeps it at {1} in its save.", held)
    end

    def next(index)
      read_out([index + 1, values.length - 1].min)
    end

    def prev(index)
      read_out([index - 1, 0].max)
    end

    def current(index)
      read_out(index)
    end

    private

    def read_out(index)
      tts(values[index]) if respond_to?(:tts, true)   # the game's screen reader
      index
    end
  end
end

# The game's Options screen (Scripts/Options.rb) with the pack's settings in place of the game's. Its own Confirm and
# Cancel also save the game's settings, unchanged, as they do from the game's Options.
if defined?(PokemonOptionScene) && defined?(PokemonOption)
  class RebornSettingsScene < PokemonOptionScene
    def initialize
      @title = RebornSettings::TITLE
    end

    def initOptions
      RebornSettings.list.map { |setting| RebornSettings::Option.new(setting) }
    end
  end
end

module RebornTools
  # Both stamped by tools/build.rb. A build without them ('dev', from the repo) never offers an update.
  VERSION = 'dev' unless const_defined?(:VERSION, false)
  FILES = [].freeze unless const_defined?(:FILES, false)   # every file this release installed

  # The signed package (tools/build.rb, `package`). The repository's releases are public and come over HTTPS, but
  # only a package signed by the release workflow's key is installed, so a release put up by anyone else (a leaked
  # GitHub token, say) changes nothing. 1.0.x installs, from before signing, read reborn-tools.update instead.
  SOURCE = 'https://github.com/macbrack/pk-reborn-tools/releases/latest/download/reborn-tools-signed.update'
  MAGIC = 'reborn-tools-update v2'
  # The release workflow's signing key (UPDATE_SIGNING_KEY's public half): RSA, PKCS#1 v1.5 with SHA-256. Keep the
  # %w[...].join.hex form: tools/build.rb reads it from this text to check the secret before a release.
  KEY_N = %w[
    ADCF5DBE6A1FEDAB7675671E7DD54A2A021E48D34DA9E05257FC0FA151D1E9AF02C2B66AF40C40E1619BBF354165E5AD
    85C78AD09D88CA9A584184AC129D0CDD43243D68DC423181BE3B6525CC30C0606F8B2EA4034954616EC9D6EB708DA0EF
    4C9B7EC6488DB9F1FE54CB2D16925A68F031FF721BC27A8EFCC30DBB5C410DB5BCC7408C7EA2E8C3A9A89D21DC12BC08
    A06B405C6139F0E7192BAABED3363030131B4C238BBC16F3B78DE6B6A5DDD2228C42AB13C55C392FF0D48768877EB0A3
    9407780A8AE940881B39CC4C986604DDBE88D0E55C90B40F6FC932C40AA81A57ACCB22709303CECD263708EA22E2E2C5
    7E431562BAEA440DA2A475913E02BB7DF126F28F34C8DD2B2FF9BACB4E8BF8635A6D1C7FD71644971B0F33D04764C8E1
    B389BA032618629DA052035B6497CE05D91AF87FA63DA2014EDD93D8AC6224D41FE0C6645C9CA76E3D3A2FC68415D9B4
    3F992B9655E688759552CC36E23F74871A06762CA01814E1C4AD2AF4260F3AA76ADFA8106DC6634416CE52E4F0020D31
  ].join.hex
  KEY_E = 65_537
  DIGEST_INFO = ['3031300d060960864801650304020105000420'].pack('H*')   # SHA-256's, RFC 8017 section 9.2
  CACHE_FILE = 'reborn_tools_update.txt'     # the newest version seen, so the title screen knows at once
  CORE = 'patch/Mods/zzzz_0_reborn_tools.rb'
  SAFE_PATH = %r{\Apatch/(?:[A-Za-z0-9 _-][A-Za-z0-9 _.-]*/)*[A-Za-z0-9 _-][A-Za-z0-9 _.-]*\z}
  NEVER = /draft_connector/i                 # the draft connector's files: fair play would never see them change
  CA_FILE = 'cacert.pem'                     # Reborn ships it next to Game.exe
  CHECK_EVERY = 120                          # map frames between looks for a quiet moment
  RED = '\\c[2]'

  @latest = nil
  @told = false
  @frames = 0
  @menu = nil

  class << self
    attr_accessor :latest, :told, :thread, :menu_entry, :installed

    def version_of(text)
      m = text.to_s.match(/\A(\d+)\.(\d+)\.(\d+)\z/)
      m && m.captures.map(&:to_i)
    end

    def newer?(version)
      have = version_of(VERSION)
      want = version_of(version)
      !have.nil? && !want.nil? && (have <=> want) == -1
    end

    # The newer version to offer, nil when there's none.
    def available
      return nil if @installed   # written already: the game restarts on it, so no second offer meanwhile
      version = @latest || cached
      newer?(version) ? version : nil
    end

    def cached
      File.exist?(CACHE_FILE) ? File.read(CACHE_FILE).strip : nil
    rescue StandardError
      nil
    end

    # Once as the game starts, on a background thread. Never raises: an exception that escapes a thread stops the game.
    def look
      return if version_of(VERSION).nil?
      @thread = Thread.new do
        found = unpack(download(SOURCE))&.first   # only a signed release is offered
        if found
          @latest = found
          File.write(CACHE_FILE, "#{found}\n")
        end
      rescue StandardError, ScriptError
        nil   # offline, or a read-only folder
      end
    end

    # The body at `url`, following GitHub's redirects to the file; nil on any failure.
    def download(url, hops = 5)
      require 'net/http'
      require 'openssl'
      uri = URI(url)
      return nil unless uri.scheme == 'https'
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.ca_file = CA_FILE if File.exist?(CA_FILE)
      http.open_timeout = http.read_timeout = 10
      res = http.start { |h| h.get(uri.request_uri) }
      case res
      when Net::HTTPSuccess then res.body
      when Net::HTTPRedirection then hops > 0 ? download(res['location'], hops - 1) : nil
      end
    rescue StandardError, ScriptError
      nil
    end

    # A package (tools/build.rb, `package`): its header (MAGIC, "version X", one "file <path> <size> <sha256>" line
    # per file), "signature <base64>" (KEY's signature of the header), then "data <base64>" per file in the header's
    # order. [version, [[path, bytes], ...]], or nil when anything doesn't check out: it is installed whole or not at
    # all.
    def unpack(text)
      m = text.to_s.b.match(/^signature ([A-Za-z0-9+\/=]+)\n/)
      return nil if m.nil? || !verify(m.pre_match, m[1].unpack1('m'))
      lines = m.pre_match.force_encoding('utf-8').split("\n")
      return nil unless lines.shift == MAGIC
      version = lines.shift.to_s[/\Aversion (\d+\.\d+\.\d+)\z/, 1]
      want = lines.map { |line| line.match(/\Afile (.+) (\d+) ([0-9a-f]{64})\z/)&.captures }
      data = m.post_match.split("\n").map { |line| line.start_with?('data ') ? line[5..].unpack1('m') : nil }
      return nil if version.nil? || want.empty? || want.include?(nil) || data.include?(nil) || want.length != data.length
      files = want.zip(data).map do |(path, size, sum), bytes|
        return nil unless path.match?(SAFE_PATH) && bytes.bytesize == size.to_i &&
                          OpenSSL::Digest::SHA256.hexdigest(bytes) == sum
        [path, bytes]
      end
      [version, files]
    end

    # Whether `sig` is KEY's RSA signature of `data` (PKCS#1 v1.5, SHA-256), worked out from the key's numbers as the
    # draft connector checks its packages, so no OpenSSL key API (which differs between Ruby versions) is needed.
    def verify(data, sig)
      require 'openssl'
      k = (KEY_N.bit_length + 7) / 8
      return false if KEY_N.zero? || sig.bytesize != k
      s = sig.unpack1('H*').to_i(16)
      return false if s >= KEY_N
      t = DIGEST_INFO + OpenSSL::Digest::SHA256.digest(data)
      s.pow(KEY_E, KEY_N).to_s(16).rjust(k * 2, '0') == "0001#{'ff' * (k - t.bytesize - 3)}00#{t.unpack1('H*')}"
    end

    # What an update writes: every file, except a mod this install shipped with that the player has since deleted.
    def wanted(files)
      files.reject { |path, _| path != CORE && FILES.include?(path) && !File.exist?(path) }
    end

    # A file the update would write that isn't the pack's own: the draft connector's, or one already in the game
    # folder that this install didn't put there (another mod's, or the game's). nil when there's none. An update
    # only ever replaces its own files and adds new ones.
    def foreign(files)
      files.map(&:first).find { |path| path.match?(NEVER) || (File.exist?(path) && !FILES.include?(path)) }
    end

    # The new files are written beside their places, the old ones moved aside, then the new ones moved in. A failure
    # at any step puts every old file back, so the game is never left half updated.
    def put(files)
      moved = []
      files.each do |path, bytes|
        make_dirs(File.dirname(path))
        File.binwrite("#{path}.rtnew", bytes)
      end
      files.each do |path, _|
        File.rename(path, "#{path}.rtold") if File.exist?(path)
        moved << path
        File.rename("#{path}.rtnew", path)
      end
      files.each { |path, _| discard("#{path}.rtold") }
      true
    rescue StandardError
      moved.each do |path|
        if File.exist?("#{path}.rtold")
          discard(path)
          File.rename("#{path}.rtold", path)
        elsif !File.exist?("#{path}.rtnew")
          discard(path)   # new in this version
        end
      rescue StandardError
        nil
      end
      files.each { |path, _| discard("#{path}.rtnew") }
      false
    end

    def discard(path)
      File.delete(path) if File.exist?(path)
    rescue StandardError
      nil
    end

    def make_dirs(dir)
      return if dir == '.' || File.directory?(dir)
      make_dirs(File.dirname(dir))
      Dir.mkdir(dir)
    end

    # The title screen's choice: asks, downloads while a message says so, installs and starts the game again. From
    # the title screen's own entry (`offer_connector`), the draft connector's update waiting is offered next, so the
    # two share one restart; the connector's own entry runs this without it and does the restart itself.
    def run(offer_connector: false)
      version = available
      return if version.nil?
      return unless Kernel.pbConfirmMessage(question(version))
      text = nil
      worker = Thread.new { text = download(SOURCE) }
      wait(worker, _INTL("Downloading Reborn Tools {1}...", version))
      return say(_INTL("The update couldn't be downloaded. Check your connection and try again.")) if text.nil?
      found, files = unpack(text)
      return say(_INTL("The update didn't check out, so nothing was changed.")) if files.nil? || !newer?(found)
      files = wanted(files)
      if (other = foreign(files))
        return say(_INTL("The update would replace {1}, which Reborn Tools didn't install, so nothing was changed.",
                         other))
      end
      unless put(files)
        return say(_INTL("The update couldn't be written to the game folder, so nothing was changed."))
      end
      @installed = true
      connector_update if offer_connector
      if relaunchable?
        say(_INTL("Reborn Tools is now {1}. The game will restart by itself.", found))
        exit if relaunch
      end
      say(_INTL("Reborn Tools is now {1}. The game will close: start it again to play.", found))
      exit
    rescue StandardError => e
      echoln("Reborn Tools update failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      say(_INTL("The update failed, so nothing was changed."))
    end

    def question(version)
      return _INTL("Update Reborn Tools to {1}? The game restarts afterwards.", version) if relaunchable?
      _INTL("Update Reborn Tools to {1}? The game closes afterwards; start it again to play on the new version.", version)
    end

    def say(text)
      Kernel.pbMessage(text)
    end

    # The draft connector's own update, when it has one waiting: it asks its own question and, once installed, restarts
    # the game (SystemExit, with $game_restarting set); declined or failed, the restart is this one's.
    def connector_update
      return unless defined?(DraftInstall) && DraftInstall.respond_to?(:available) && DraftInstall.available
      DraftInstall.run
    rescue StandardError => e
      echoln("Reborn Tools: the connector's update failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # Whether the game can start itself again: the Windows engine (Wine and Proton included), not JoiPlay.
    def relaunchable?
      !$joiplay && RUBY_PLATFORM.match?(/mingw|mswin/) && !game_exe.nil?
    end

    # Starts another copy of the game, in debug mode when this one is; whether it started. `$game_restarting` tells the
    # draft connector's updater, which shares the title screen, that this is done, so only one copy starts.
    def relaunch
      exe = game_exe
      return false if exe.nil?
      Process.detach(Process.spawn([exe, exe], *($DEBUG ? ['debug'] : [])))
      $game_restarting = true
    rescue StandardError => e
      echoln("Reborn Tools restart failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      false
    end

    # The running game's exe: Windows names it; Game.exe is the fallback when it's the only one in the folder.
    def game_exe
      buffer = "\0" * 520
      length = Win32API.new('kernel32', 'GetModuleFileNameA', 'lpl', 'l').call(0, buffer, buffer.length)
      path = buffer[0, length].to_s
      return path if length > 0 && File.basename(path).downcase.end_with?('.exe') && File.file?(path)
      exes = Dir.glob('*.exe')
      File.expand_path(exes.first) if exes == ['Game.exe']
    rescue StandardError
      nil
    end

    # The engine's message box kept drawing while `worker` runs, so the game doesn't freeze.
    def wait(worker, text)
      window = Kernel.pbCreateMessageWindow
      Kernel.pbMessageDisplay(window, "#{text}\\wtnp[0]")
      while worker.alive?
        Graphics.update
        Input.update
        window.update
      end
    ensure
      Kernel.pbDisposeMessageWindow(window) if window
    end

    # Once per map frame: tells the player once each time the game starts, when nothing else is on screen.
    def tick
      return if @told
      @frames += 1
      return if @frames < CHECK_EVERY
      @frames = 0
      version = available
      return unless version && quiet?
      @told = true
      say(RED + _INTL("Reborn Tools {1} is out. To update, save, restart the game and choose Update Reborn Tools on " \
                      "the title screen. You can keep playing without it.", version))
    rescue StandardError => e
      @told = true   # a fault must never stop the game
      echoln("Reborn Tools notice switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # The overworld with nothing going on: no event running, no message up, the player standing still.
    def quiet?
      return false if $game_temp.nil? || $game_player.nil?
      return false if $game_temp.respond_to?(:message_window_showing) && $game_temp.message_window_showing
      return false if $game_player.respond_to?(:moving?) && $game_player.moving?
      interpreter = $game_system.respond_to?(:map_interpreter) ? $game_system.map_interpreter : nil
      !(interpreter.respond_to?(:running?) && interpreter.running?)
    end
  end
end

RebornHook.around('Scene_Map', :update, :update) do |game|
  game.call
  RebornTools.tick
  RebornSettings.tick
end

# The title screen (Scripts/Load.rb). The pack's entries go into a copy of the game's command list: "Update Reborn
# Tools" just above "New Game" when there is one, and "Reborn Tools Settings" just below "Options". pbChoose answers in
# the game's own numbering, so the game's list is never changed. The draft connector adds its entry the same way and
# the two stack.
module RebornTitle
  # [the list shown, what each shown line is: the game's index, or the pack's action].
  def self.menu(commands)
    extra = []
    if (version = RebornTools.available)
      label = RebornTools.menu_entry = _INTL("Update Reborn Tools: {1}", version)
      extra << [commands.index(_INTL("New Game")) || commands.length, label, -> { RebornTools.run(offer_connector: true) }]
    end
    if RebornSettings.any?
      options = commands.index(_INTL("Options"))
      extra << [options ? options + 1 : commands.length, _INTL(RebornSettings::TITLE), -> { RebornSettings.open }]
    end
    return nil if extra.empty?
    shown = []
    meaning = []
    (0..commands.length).each do |i|
      extra.each { |at, label, action| (shown << label; meaning << action) if at == i }
      (shown << commands[i]; meaning << i) if i < commands.length
    end
    [shown, meaning]
  end
end

RebornHook.around('PokemonLoadScene', :pbStartScene, :update) do |game, commands, *rest|
  menu = RebornTitle.menu(commands)
  @reborn_tools_menu = menu && [commands, *menu]
  game.call(menu ? menu[0] : commands, *rest)
end

RebornHook.around('PokemonLoadScene', :pbChoose, :update) do |game, commands, *rest|
  menu = @reborn_tools_menu
  next game.call(commands, *rest) unless menu && commands.equal?(menu[0])
  loop do
    meaning = menu[2][game.call(menu[1], *rest)]
    break meaning if meaning.is_a?(Integer)
    meaning.call
  end
end

# The entry's panel, its title in the red of the game's own "Major update".
RebornHook.around('PokemonLoadPanel', :refresh, :update) do |game|
  entry = RebornTools.menu_entry
  next game.call unless entry && @title == entry
  redraw = @refreshBitmap && !@refreshing
  result = game.call
  if redraw && @bgbitmap && self.bitmap && !self.bitmap.disposed?
    self.bitmap.clear
    self.bitmap.blt(0, 0, @bgbitmap.bitmap, Rect.new(0, 111 * 2 * 2 + (@selected ? 23 * 2 : 0), @bgbitmap.width, 23 * 2))
    pbDrawTextPositions(self.bitmap, [[@title, 16 * 2, 4 * 2, 0, Color.new(240, 72, 88), Color.new(100, 40, 40)]])
  end
  result
end

RebornTools.look
