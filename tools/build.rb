# Builds the release: ruby tools/build.rb [--out DIR]
#
#   dist/reborn-tools.zip     the pack, to unzip into the game folder
#   dist/reborn-tools.update  the same files for the game's own updater (RebornTools.unpack reads it)
#   dist/notes.md             this version's CHANGELOG section
#
# The version is version.json's; the release workflow writes it (scripts/release.py).
require 'digest'
require 'fileutils'
require 'json'

module Build
  ROOT = File.expand_path('..', __dir__)
  CORE = 'patch/Mods/zzzz_0_reborn_tools.rb'

  class << self
    def files
      Dir.glob('patch/**/*', base: ROOT).sort.select { |f| File.file?(File.join(ROOT, f)) }
    end

    # The pack in DIR, the core stamped with the version and the list of files.
    def stage(dir, version)
      FileUtils.rm_rf(File.join(dir, 'patch'))
      files.each do |file|
        FileUtils.mkdir_p(File.join(dir, File.dirname(file)))
        FileUtils.cp(File.join(ROOT, file), File.join(dir, file))
      end
      core = File.join(dir, CORE)
      text = File.read(core, encoding: 'utf-8')
      { "VERSION = 'dev' unless" => "VERSION = #{version.dump} unless",
        'FILES = [].freeze unless' => "FILES = #{files.inspect}.freeze unless" }.each do |marker, stamp|
        raise "build: the core has no '#{marker}' to stamp" unless text.include?(marker)
        text = text.sub(marker) { stamp }
      end
      File.write(core, text)
    end

    def package(dir, version)
      data = files.map { |f| File.binread(File.join(dir, f)) }
      head = +"reborn-tools-update v1\nversion #{version}\n"
      files.zip(data) { |f, d| head << "file #{f} #{d.bytesize} #{Digest::SHA256.hexdigest(d)}\n" }
      head.b + "\n".b + data.map { |d| "#{[d].pack('m0')}\n" }.join.b
    end

    def notes(version)
      text = File.read(File.join(ROOT, 'CHANGELOG.md'), encoding: 'utf-8')
      section = text[/^## #{Regexp.escape(version)}\b[^\n]*\n(.*?)(?=^## |\z)/m, 1].to_s.strip
      raise "build: CHANGELOG.md has no section for #{version}" if section.empty?
      "#{section}\n\n**Install:** unzip `reborn-tools.zip` into the game folder (next to `Game.exe`). " \
        "Already installed? Choose Update Reborn Tools on the title screen.\n"
    end

    def run(out)
      version = JSON.parse(File.read(File.join(ROOT, 'version.json'))).fetch('version')
      stage_dir = File.join(out, 'stage')
      stage(stage_dir, version)
      File.binwrite(File.join(out, 'reborn-tools.update'), package(stage_dir, version))
      File.write(File.join(out, 'notes.md'), notes(version))
      archive = File.join(out, 'reborn-tools.zip')
      FileUtils.rm_f(archive)
      Dir.chdir(stage_dir) { system('zip', '-qrX', archive, 'patch') || raise('build: zip failed') }
      FileUtils.rm_rf(stage_dir)
      puts "build: #{version} in #{out}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  out = File.expand_path((i = ARGV.index('--out')) ? ARGV[i + 1] : File.join(Build::ROOT, 'dist'))
  FileUtils.mkdir_p(out)
  Build.run(out)
end
