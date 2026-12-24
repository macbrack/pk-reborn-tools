require_relative 'support/game'
require_relative '../tools/build'
require 'tmpdir'

class BuildTest < Minitest::Test
  # The files the three separate mods installed keep their names, so unzipping the pack over them replaces them:
  # nothing loads twice. Power Items and Gun are newer than the separate repos and have no old copy to replace.
  def test_the_pack_keeps_the_separate_mods_file_names
    assert_equal ['patch/Graphics/Icons/gun.png', 'patch/Graphics/Pictures/Pokegear/pokegearHeal Party.png',
                  'patch/Mods/zzzz_0_reborn_tools.rb', 'patch/Mods/zzzz_candy_multiplier.rb',
                  'patch/Mods/zzzz_gun.rb', 'patch/Mods/zzzz_incubator_utilities.rb',
                  'patch/Mods/zzzz_pokegear_healer.rb', 'patch/Mods/zzzz_power_items.rb'], Build.files
  end

  def test_the_core_loads_before_the_mods_that_need_it
    mods = Build.files.grep(%r{/Mods/}).map { |f| File.basename(f) }
    assert_equal 'zzzz_0_reborn_tools.rb', mods.min
  end

  def test_notes_need_the_versions_changelog_section
    assert_raises(RuntimeError) { Build.notes('99.0.0') }
  end
end
