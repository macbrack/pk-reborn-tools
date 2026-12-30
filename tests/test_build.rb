require_relative 'support/game'
require_relative '../tools/build'
require 'tmpdir'
require 'minitest/mock'

class BuildTest < Minitest::Test
  # The files the three separate mods installed keep their names, so unzipping the pack over them replaces them:
  # nothing loads twice. Power Items, Friendship Display, Gun, Item Move, Magnetic Lure, The Breeder, Area Encounters and Unlocks are newer than the separate repos and have no old copy to replace.
  def test_the_pack_keeps_the_separate_mods_file_names
    assert_equal ['patch/Data/badge_unlocks.rb', 'patch/Graphics/Icons/gun.png',
                  'patch/Graphics/Pictures/Pokegear/pokegearEncounters.png',
                  'patch/Graphics/Pictures/Pokegear/pokegearGuide.png',
                  'patch/Graphics/Pictures/Pokegear/pokegearHeal Party.png', 'patch/Mods/zzzz_0_reborn_tools.rb',
                  'patch/Mods/zzzz_area_encounters.rb', 'patch/Mods/zzzz_badge_unlocks.rb', 'patch/Mods/zzzz_breeder.rb', 'patch/Mods/zzzz_candy_multiplier.rb',
                  'patch/Mods/zzzz_draft_boxes.rb', 'patch/Mods/zzzz_friendship_display.rb', 'patch/Mods/zzzz_guide_arrow.rb',
                  'patch/Mods/zzzz_gun.rb',
                  'patch/Mods/zzzz_incubator_utilities.rb', 'patch/Mods/zzzz_item_move.rb', 'patch/Mods/zzzz_magnetic_lure.rb',
                  'patch/Mods/zzzz_online_fix.rb', 'patch/Mods/zzzz_pokegear_healer.rb', 'patch/Mods/zzzz_power_items.rb'], Build.files
  end

  def test_the_core_loads_before_the_mods_that_need_it
    mods = Build.files.grep(%r{/Mods/}).map { |f| File.basename(f) }
    assert_equal 'zzzz_0_reborn_tools.rb', mods.min
  end

  def test_notes_need_the_versions_changelog_section
    assert_raises(RuntimeError) { Build.notes('99.0.0') }
  end

  # The release refuses to run without the key the games check, so it never publishes a package they'd refuse.
  def test_the_release_needs_the_games_signing_key
    assert_raises(RuntimeError) { Build.signing_key('') }
    assert_raises(RuntimeError) { Build.signing_key('not a key') }
    other = OpenSSL::PKey::RSA.new(2048)
    assert_raises(RuntimeError) { Build.signing_key(other.public_key.to_pem) }
    Build.stub(:games_key, other.n.to_i) { assert_equal other.n, Build.signing_key(other.to_pem).n }
  end

  # The release reads the key the games check from the core's text: it must be the one the core loads.
  def test_the_release_reads_the_key_the_core_checks
    load_core
    assert_operator RebornTools::KEY_N.bit_length, :>=, 3072
    assert_equal RebornTools::KEY_N, Build.games_key
  end
end
