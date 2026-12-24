# The updater: what it offers, the package it accepts, what it writes, and its title screen entry and notice.
require_relative 'support/game'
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

  def setup
    @home = Dir.pwd
    @dir = Dir.mktmpdir
    Dir.chdir(@dir)
    set_version('1.0.0', [])
    RebornTools.latest = nil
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

  def release(version)
    out = File.join(@dir, 'release')
    Build.stage(out, version)
    Build.package(out, version)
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

  def test_damaged_cut_or_escaping_packages_are_refused
    good = release('1.2.3')
    assert_nil RebornTools.unpack(good.sub(/\n\n.{8}/) { |m| "\n\nAAAAAAAA" })
    assert_nil RebornTools.unpack(good[0, good.length - 200])
    assert_nil RebornTools.unpack("<html>Not Found</html>")
    ['../x.rb', 'patch/../x.rb', 'Scripts/x.rb', '/patch/x.rb', 'patch/.x/y'].each do |path|
      text = "reborn-tools-update v1\nversion 9.0.0\nfile #{path} 1 #{Digest::SHA256.hexdigest('a')}\n\nYQ==\n"
      assert_nil RebornTools.unpack(text), path
    end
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
    set_version('1.0.0', [CORE, FILE, 'patch/Mods/zzzz_pokegear_healer.rb'])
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

  def test_accepting_installs_and_closes_the_game
    RebornTools.latest = '1.1.0'
    serve(release('1.1.0')) { assert_raises(SystemExit) { RebornTools.run } }
    assert_includes File.read(CORE), 'VERSION = "1.1.0"'
    assert_includes $said.last, 'start it again'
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
