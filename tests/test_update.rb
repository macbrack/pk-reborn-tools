# The updater: what it offers, the package it accepts, what it writes, and its title screen entry and notice.
require_relative 'support/game'
require_relative 'support/updater_1_0'
require_relative '../tools/build'
require 'tmpdir'
require 'minitest/mock'

$said = []
module Kernel
  def self.pbMessage(text, *); $said << text; end
  def self.pbConfirmMessage(text); $said << text; $confirm; end
  def self.pbCreateMessageWindow; Object.new.tap { |w| def w.update; end }; end
  def self.pbMessageDisplay(*); end
  def self.pbDisposeMessageWindow(*); end
end
module Graphics; def self.update; end; end
module Input; def self.update; end; end

# The load screen, and another mod's entry (the draft connector's) wrapped around ours by alias.
class PokemonLoadScene
  attr_reader :shown
  attr_accessor :picks
  def pbStartScene(commands, *); @shown = commands.dup; end
  def pbChoose(commands); @picks.shift.tap { |i| raise 'out of range' if i >= commands.length }; end
end

class Scene_Map; def update; end; end

load_core

class PokemonLoadScene
  alias_method :connector_start, :pbStartScene
  def pbStartScene(commands, *rest)
    @theirs = [commands, commands.dup.insert(commands.index("New Game"), "Update Draft Connector")]
    connector_start(@theirs[1], *rest)
  end
  alias_method :connector_choose, :pbChoose
  def pbChoose(commands)
    return connector_choose(commands) unless commands.equal?(@theirs[0])
    index = connector_choose(@theirs[1])
    at = @theirs[1].index("Update Draft Connector")
    index > at ? index - 1 : index
  end
end

class UpdateTest < Minitest::Test
  FILE = "patch/Mods/zzzz_candy_multiplier.rb"
  CORE = RebornTools::CORE
  KEY = OpenSSL::PKey::RSA.new(2048)      # the release workflow's, in these tests
  OTHER = OpenSSL::PKey::RSA.new(2048)

  def setup
    @home = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    set_version('1.0.0', [])
    RebornTools.send(:remove_const, :KEY_N)
    RebornTools.const_set(:KEY_N, KEY.n.to_i)
    RebornTools.latest = nil
    RebornTools.installed = nil
    RebornTools.told = false
    $said.clear
    $confirm = true
    $game_temp = Object.new
    $game_player = Object.new
    $game_system = Object.new
  end

  def teardown
    Dir.chdir(@home)
    FileUtils.rm_rf(@dir)
  end

  def set_version(version, files)
    RebornTools.send(:remove_const, :VERSION)
    RebornTools.const_set(:VERSION, version)
    RebornTools.send(:remove_const, :FILES)
    RebornTools.const_set(:FILES, files)
  end

  def release(version, key = KEY)
    out = File.join(@dir, 'release')
    Build.stage(out, version)
    Build.package(out, version, key)
  end

  def serve(text, &block)
    RebornTools.stub(:download, ->(*) { text }, &block)
  end

  def test_package_round_trip_is_the_built_pack
    version, files = RebornTools.unpack(release('1.2.3'))
    assert_equal '1.2.3', version
    assert_equal Build.files, files.map(&:first)
    core = files.to_h[CORE].force_encoding('utf-8')
    assert_includes core, 'VERSION = "1.2.3" unless'
    assert_includes core, "FILES = #{Build.files.inspect}.freeze unless"
    assert_equal File.binread(File.join(ROOT, FILE)), files.to_h[FILE]
  end

  def test_damaged_cut_unsigned_or_escaping_packages_are_refused
    good = release('1.2.3')
    assert_nil RebornTools.unpack(good.sub(/^data .{8}/) { |m| "data AAAAAAAA" }), 'a file changed'
    assert_nil RebornTools.unpack(good.sub('version 1.2.3', 'version 9.2.3')), 'the header changed'
    assert_nil RebornTools.unpack(good[0, good.length - 200]), 'cut short'
    assert_nil RebornTools.unpack(release('1.2.3', OTHER)), 'signed by another key'
    assert_nil RebornTools.unpack("<html>Not Found</html>")
    out = File.join(@dir, 'release')
    assert_nil RebornTools.unpack(Build.legacy_package(out, '1.2.3')), 'the unsigned package of 1.0.x'
    ['../x.rb', 'patch/../x.rb', 'Scripts/x.rb', '/patch/x.rb', 'patch/.x/y'].each do |path|
      head = "reborn-tools-update v2\nversion 9.0.0\nfile #{path} 1 #{Digest::SHA256.hexdigest('a')}\n"
      text = "#{head}signature #{[KEY.sign(OpenSSL::Digest::SHA256.new, head)].pack('m0')}\ndata YQ==\n"
      assert_nil RebornTools.unpack(text), path
    end
  end

  def test_no_key_installs_nothing
    good = release('1.2.3')
    RebornTools.send(:remove_const, :KEY_N)
    RebornTools.const_set(:KEY_N, 0)
    assert_nil RebornTools.unpack(good)
  end

  # 1.0.x installs read only reborn-tools.update, unsigned, with the updater as released: the release still gives
  # them one, holding the signed updater, so they reach the signed path in one update.
  def test_installs_from_before_signing_still_update_to_the_signed_updater
    out = File.join(@dir, 'release')
    Build.stage(out, '1.1.0')
    version, files = Updater10.unpack(Build.legacy_package(out, '1.1.0'))
    assert_equal '1.1.0', version
    assert_equal Build.files, files.map(&:first)
    assert_includes files.to_h[CORE].force_encoding('utf-8'), "MAGIC = 'reborn-tools-update v2'"
  end

  def test_an_update_never_writes_the_connector_or_a_file_it_did_not_install
    set_version('1.0.0', [CORE, FILE])
    FileUtils.mkdir_p('patch/Mods')
    File.write(FILE, 'old candy')
    assert_nil RebornTools.foreign([[CORE, 'x'], [FILE, 'y'], ['patch/Mods/zzzz_new_tool.rb', 'z']]),
               'its own files, and one new to the game folder'
    File.write('patch/Mods/zzzz_other_mod.rb', 'theirs')
    assert_equal 'patch/Mods/zzzz_other_mod.rb', RebornTools.foreign([[FILE, 'y'], ['patch/Mods/zzzz_other_mod.rb', 'z']])
    assert_equal 'patch/Mods/zzzz_draft_connector.rb', RebornTools.foreign([['patch/Mods/zzzz_draft_connector.rb', 'z']]),
                 'never the connector, even where it is not installed'
  end

  def test_an_update_that_would_replace_another_mods_file_changes_nothing
    FileUtils.mkdir_p('patch/Mods')
    File.write('patch/Mods/zzzz_incubator_utilities.rb', 'another mod of the same name')
    set_version('1.0.0', [CORE, FILE])
    RebornTools.latest = '1.1.0'
    serve(release('1.1.0')) { RebornTools.run }
    assert_includes $said.last, "patch/Mods/zzzz_incubator_utilities.rb, which Reborn Tools didn't install"
    assert_equal 'another mod of the same name', File.read('patch/Mods/zzzz_incubator_utilities.rb')
    refute File.exist?(CORE)
  end

  def test_offers_only_newer_versions_and_never_from_a_dev_build
    RebornTools.latest = '1.0.0'
    assert_nil RebornTools.available
    RebornTools.latest = '1.0.1'
    assert_equal '1.0.1', RebornTools.available
    set_version('dev', [])
    assert_nil RebornTools.available
    assert_nil RebornTools.look
  end

  def test_look_remembers_the_newer_version_and_survives_being_offline
    serve(release('2.0.0', OTHER)) { RebornTools.look.join }
    assert_nil RebornTools.available, 'only a signed release is offered'
    serve(release('2.0.0')) { RebornTools.look.join }
    assert_equal '2.0.0', File.read(RebornTools::CACHE_FILE).strip
    RebornTools.latest = nil
    assert_equal '2.0.0', RebornTools.available
    File.delete(RebornTools::CACHE_FILE)
    serve(nil) { RebornTools.look.join }
    assert_nil RebornTools.available
  end

  def test_update_overwrites_old_separate_installs_and_leaves_deleted_mods_deleted
    FileUtils.mkdir_p('patch/Mods')
    File.write(FILE, 'old candy')
    set_version('1.0.0', [CORE, FILE, 'patch/Mods/zzzz_pokegear_healer.rb'])   # installed separately before
    _, files = RebornTools.unpack(release('1.1.0'))
    assert RebornTools.put(RebornTools.wanted(files))
    assert_equal File.binread(File.join(ROOT, FILE)), File.binread(FILE)
    assert File.exist?(CORE), 'the core is always written'
    refute File.exist?('patch/Mods/zzzz_pokegear_healer.rb'), 'deleted by the player'
    assert File.exist?('patch/Mods/zzzz_incubator_utilities.rb'), 'new to this install'
    assert_empty Dir.glob('patch/**/*.rt{new,old}')
  end

  def test_a_failed_write_puts_the_old_files_back
    FileUtils.mkdir_p('patch/Mods')
    File.write('patch/Mods/a.rb', 'old')
    FileUtils.mkdir_p('patch/Mods/b.rb.rtold/full')   # moving b aside fails
    File.write('patch/Mods/b.rb', 'old b')
    refute RebornTools.put([['patch/Mods/a.rb', 'new'], ['patch/Mods/b.rb', 'new b']])
    assert_equal ['old', 'old b'], [File.read('patch/Mods/a.rb'), File.read('patch/Mods/b.rb')]
    assert_empty Dir.glob('patch/**/*.rtnew')
  end

  def test_title_entry_sits_with_the_connectors_and_answers_in_the_games_numbering
    RebornTools.latest = '1.1.0'
    scene = PokemonLoadScene.new
    commands = ["Continue", "New Game", "Options"]
    scene.pbStartScene(commands, true)
    assert_equal ["Continue", "Update Draft Connector", "Update Reborn Tools: 1.1.0", "New Game", "Options"],
                 scene.shown
    assert_equal ["Continue", "New Game", "Options"], commands, "the game's list is left alone"
    { 0 => 0, 3 => 1, 4 => 2 }.each do |shown, game|
      scene.picks = [shown]
      assert_equal game, scene.pbChoose(commands)
    end
  end

  def test_with_settings_too_all_three_entries_answer_in_the_games_numbering
    RebornSettings.add(:test_switch, "A Switch", "On or off.")
    RebornTools.latest = '1.1.0'
    scene = PokemonLoadScene.new
    commands = ["Continue", "New Game", "Options", "Controls"]
    scene.pbStartScene(commands, true)
    assert_equal ["Continue", "Update Draft Connector", "Update Reborn Tools: 1.1.0", "New Game", "Options",
                  "Reborn Tools Settings", "Controls"], scene.shown
    { 0 => 0, 3 => 1, 4 => 2, 6 => 3 }.each do |shown, game|
      scene.picks = [shown]
      assert_equal game, scene.pbChoose(commands)
    end
  ensure
    RebornSettings.instance_variable_get(:@settings).delete(:test_switch)
  end

  def test_declining_the_update_stays_on_the_title_screen
    RebornTools.latest = '1.1.0'
    scene = PokemonLoadScene.new
    commands = ["Continue", "New Game"]
    scene.pbStartScene(commands, true)
    $confirm = false
    scene.picks = [2, 0]   # our entry, decline, then Continue
    assert_equal 0, scene.pbChoose(commands)
    assert_equal 1, $said.length
    assert_empty Dir.glob('patch/**/*')
  end

  def test_no_entry_when_up_to_date
    scene = PokemonLoadScene.new
    scene.pbStartScene(["Continue", "New Game"], true)
    refute scene.shown.any? { |c| c.start_with?("Update Reborn Tools") }
  end

  def install(offer = false, relaunch: true, restartable: true)
    FileUtils.rm_rf('patch')
    set_version('1.0.0', [])
    RebornTools.latest = '1.1.0'
    RebornTools.installed = nil
    $game_restarting = nil
    RebornTools.stub(:relaunchable?, restartable) do
      RebornTools.stub(:relaunch, -> { relaunch && ($game_restarting = true) }) do
        serve(release('1.1.0')) { assert_raises(SystemExit) { RebornTools.run(offer_connector: offer) } }
      end
    end
  end

  def test_accepting_installs_and_restarts_the_game
    install
    assert_includes File.read(CORE), 'VERSION = "1.1.0"'
    assert $game_restarting
    assert_includes $said.last, 'restart by itself'
    assert_includes $said.first, 'restarts afterwards'
  end

  def test_when_the_game_cannot_be_restarted_it_closes_and_says_so
    install(relaunch: false)
    assert_includes File.read(CORE), 'VERSION = "1.1.0"'
    assert_includes $said.last, 'start it again'
    $said.clear
    install(restartable: false)
    assert_includes $said.first, 'closes afterwards'
    assert_includes $said.last, 'start it again'
  end

  def test_relaunch_starts_the_exe_in_the_same_mode_and_never_raises
    spawned = nil
    spawn = ->(*args) { spawned = args; 4242 }
    RebornTools.stub(:game_exe, 'C:\\Games\\Game.exe') do
      Process.stub(:spawn, spawn) { Process.stub(:detach, nil) { assert RebornTools.relaunch } }
      assert_equal [['C:\\Games\\Game.exe', 'C:\\Games\\Game.exe']], spawned
      assert $game_restarting
      $game_restarting = nil
      $DEBUG, was = true, $DEBUG
      Process.stub(:spawn, spawn) { Process.stub(:detach, nil) { RebornTools.relaunch } }
      $DEBUG = was
      assert_equal 'debug', spawned.last
      Process.stub(:spawn, ->(*) { raise Errno::ENOENT }) { refute RebornTools.relaunch }
    end
    $game_restarting = nil
    RebornTools.stub(:game_exe, nil) { refute RebornTools.relaunch }
    refute $game_restarting
  end

  def test_game_exe_is_game_exe_when_windows_cannot_say
    File.write('Game.exe', '')
    assert_nil RebornTools.game_exe   # Win32API is absent here
    Object.const_set(:Win32API, Class.new { def initialize(*); end; def call(*) 0; end })
    assert_equal File.expand_path('Game.exe'), RebornTools.game_exe
    File.write('Other.exe', '')
    assert_nil RebornTools.game_exe
  ensure
    Object.send(:remove_const, :Win32API) if Object.const_defined?(:Win32API)
  end

  # The draft connector shares the title screen: one restart for both, whichever entry the player chose.
  def with_connector(available, runs)
    Object.const_set(:DraftInstall, Module.new)
    DraftInstall.define_singleton_method(:available) { available }
    DraftInstall.define_singleton_method(:run) { runs << :connector; raise SystemExit if $connector_restarts }
    yield
  ensure
    Object.send(:remove_const, :DraftInstall)
    $connector_restarts = nil
  end

  def test_the_title_entry_offers_the_connectors_update_before_restarting_once
    runs = []
    with_connector('1.2.0', runs) do
      install(true)
      assert_equal [:connector], runs
      assert_nil RebornTools.available    # installed: the connector's own flow doesn't offer this update again
    end
  end

  def test_a_connector_that_restarts_the_game_ends_it_there
    runs = []
    with_connector('1.2.0', runs) do
      $connector_restarts = true
      RebornTools.latest = '1.1.0'
      RebornTools.stub(:relaunch, -> { flunk 'a second copy' }) do
        serve(release('1.1.0')) { assert_raises(SystemExit) { RebornTools.run(offer_connector: true) } }
      end
      assert_equal [:connector], runs
    end
  end

  def test_no_connector_offer_without_one_waiting_or_installed_or_from_its_own_entry
    runs = []
    with_connector(nil, runs) { install(true) }
    install(true)          # not installed at all
    with_connector('1.2.0', runs) { install(false) }   # called by the connector's own entry
    assert_empty runs
  end

  def test_a_connector_that_fails_does_not_stop_the_restart
    with_connector('1.2.0', []) do
      DraftInstall.define_singleton_method(:run) { raise 'boom' }
      install(true)
      assert $game_restarting
    end
  end

  def test_a_failed_download_changes_nothing
    RebornTools.latest = '1.1.0'
    serve(nil) { RebornTools.run }
    assert_includes $said.last, "couldn't be downloaded"
    assert_empty Dir.glob('patch/**/*')
  end

  def test_the_notice_shows_once_per_start_and_only_when_outdated
    map = Scene_Map.new
    (RebornTools::CHECK_EVERY * 2).times { map.update }
    assert_empty $said
    RebornTools.latest = '1.1.0'
    (RebornTools::CHECK_EVERY * 4).times { map.update }
    assert_equal 1, $said.length
    assert_includes $said.first, 'You can keep playing without it.'
  end

  def test_download_follows_redirects_over_https_only
    assert_nil RebornTools.download('http://example.invalid/x')
  end
end
