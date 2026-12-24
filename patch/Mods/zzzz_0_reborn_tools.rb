# Reborn Tools: what the pack's mods share. Keep this file; the others can each be deleted.
#
#  - RebornHook: the one way the pack wraps a method of the game, safe over an F12 soft reset.
#  - RebornTools: the optional updater. It looks for a newer release once as the game starts, says so once on the
#    overworld, and offers "Update Reborn Tools" on the title screen. Declining changes nothing.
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

module RebornTools
  # Both stamped by tools/build.rb. A build without them ('dev', from the repo) never offers an update.
  VERSION = 'dev' unless const_defined?(:VERSION, false)
  FILES = [].freeze unless const_defined?(:FILES, false)   # every file this release installed

  SOURCE = 'https://github.com/macbrack/pk-reborn-tools/releases/latest/download/reborn-tools.update'
  CACHE_FILE = 'reborn_tools_update.txt'     # the newest version seen, so the title screen knows at once
  CORE = 'patch/Mods/zzzz_0_reborn_tools.rb'
  SAFE_PATH = %r{\Apatch/(?:[A-Za-z0-9 _-][A-Za-z0-9 _.-]*/)*[A-Za-z0-9 _-][A-Za-z0-9 _.-]*\z}
  CA_FILE = 'cacert.pem'                     # Reborn ships it next to Game.exe
  CHECK_EVERY = 120                          # map frames between looks for a quiet moment
  RED = '\\c[2]'

  @latest = nil
  @told = false
  @frames = 0
  @menu = nil

  class << self
    attr_accessor :latest, :told, :thread, :menu_entry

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
        found = package_version(download(SOURCE))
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

    def package_version(text)
      m = text.to_s.b.match(/\Areborn-tools-update v1\nversion (\d+\.\d+\.\d+)\n/)
      m && m[1]
    end

    # A package (tools/build.rb, `package`): "reborn-tools-update v1", "version X", one "file <path> <size> <sha256>"
    # line per file, a blank line, then one base64 line per file in that order. [version, [[path, bytes], ...]], or
    # nil when anything doesn't match: it is installed whole or not at all.
    def unpack(text)
      require 'openssl'
      version = package_version(text)
      head, body = text.to_s.b.split("\n\n", 2)
      return nil if version.nil? || body.nil?
      want = head.force_encoding('utf-8').split("\n").drop(2).map do |line|
        line.match(/\Afile (.+) (\d+) ([0-9a-f]{64})\z/)&.captures
      end
      data = body.split("\n").map { |line| line.unpack1('m') }
      return nil if want.empty? || want.include?(nil) || want.length != data.length
      files = want.zip(data).map do |(path, size, sum), bytes|
        return nil unless path.match?(SAFE_PATH) && bytes.bytesize == size.to_i &&
                          OpenSSL::Digest::SHA256.hexdigest(bytes) == sum
        [path, bytes]
      end
      [version, files]
    end

    # What an update writes: every file, except a mod this install shipped with that the player has since deleted.
    def wanted(files)
      files.reject { |path, _| path != CORE && FILES.include?(path) && !File.exist?(path) }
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

    # The title screen's choice: asks, downloads while a message says so, installs and closes the game.
    def run
      version = available
      return if version.nil?
      return unless Kernel.pbConfirmMessage(_INTL("Update Reborn Tools to {1}? The game closes afterwards; start it " \
                                                  "again to play on the new version.", version))
      text = nil
      worker = Thread.new { text = download(SOURCE) }
      wait(worker, _INTL("Downloading Reborn Tools {1}...", version))
      return say(_INTL("The update couldn't be downloaded. Check your connection and try again.")) if text.nil?
      found, files = unpack(text)
      return say(_INTL("The update didn't check out, so nothing was changed.")) if files.nil? || !newer?(found)
      unless put(wanted(files))
        return say(_INTL("The update couldn't be written to the game folder, so nothing was changed."))
      end
      say(_INTL("Reborn Tools is now {1}. The game will close: start it again to play.", found))
      exit
    rescue StandardError => e
      echoln("Reborn Tools update failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      say(_INTL("The update failed, so nothing was changed."))
    end

    def say(text)
      Kernel.pbMessage(text)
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
end

# The title screen (Scripts/Load.rb). The entry goes just above "New Game" in a copy of the game's command list, and
# pbChoose answers in the game's own numbering, so the game's list is never changed. The draft connector's entry is
# added the same way and the two stack.
RebornHook.around('PokemonLoadScene', :pbStartScene, :update) do |game, commands, *rest|
  @reborn_tools_menu = nil
  version = RebornTools.available
  if version
    at = commands.index(_INTL("New Game")) || commands.length
    shown = commands.dup.insert(at, RebornTools.menu_entry = _INTL("Update Reborn Tools: {1}", version))
    @reborn_tools_menu = [commands, shown, at]
    commands = shown
  end
  game.call(commands, *rest)
end

RebornHook.around('PokemonLoadScene', :pbChoose, :update) do |game, commands, *rest|
  menu = @reborn_tools_menu
  next game.call(commands, *rest) unless menu && commands.equal?(menu[0])
  choice = nil
  loop do
    index = game.call(menu[1], *rest)
    break choice = (index > menu[2] ? index - 1 : index) unless index == menu[2]
    RebornTools.run
  end
  choice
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
