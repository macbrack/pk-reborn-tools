# Builds the release: ruby tools/build.rb [--out DIR], or --check-key to check UPDATE_SIGNING_KEY alone
#
#   dist/reborn-tools.zip            the pack, to unzip into the game folder
#   dist/reborn-tools-signed.update  the same files, signed, for the game's own updater (RebornTools.unpack)
#   dist/reborn-tools.update         the same files unsigned, read by the updater of 1.0.x, from before signing: the
#                                    way those installs reach a signed version. Keep publishing it.
#   dist/notes.md                    this version's CHANGELOG section
#
# The version is version.json's; the release workflow writes it (scripts/release.py). The signed package is signed
# with UPDATE_SIGNING_KEY (an RSA private key, PEM, the release workflow's secret), which must be the private half of
# KEY_N in the core: a package signed by any other key would be refused by every game.
require 'digest'
require 'fileutils'
require 'json'
require 'openssl'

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

    # The signed package (RebornTools.unpack reads it): the header (its magic, the version, each file with its size
    # and SHA-256), the header's RSA signature (PKCS#1 v1.5, SHA-256) by `key`, then each file's bytes as base64.
    def package(dir, version, key)
      data = files.map { |f| File.binread(File.join(dir, f)) }
      head = +"reborn-tools-update v2\nversion #{version}\n"
      files.zip(data) { |f, d| head << "file #{f} #{d.bytesize} #{Digest::SHA256.hexdigest(d)}\n" }
      head = head.b
      sig = key.sign(OpenSSL::Digest::SHA256.new, head)
      head + "signature #{[sig].pack('m0')}\n".b + data.map { |d| "data #{[d].pack('m0')}\n" }.join.b
    end

    # The unsigned package 1.0.x's updater reads (tests/support/updater_1_0.rb is it): "reborn-tools-update v1", the
    # version, each file with its size and SHA-256, a blank line, then each file's bytes as base64.
    def legacy_package(dir, version)
      data = files.map { |f| File.binread(File.join(dir, f)) }
      head = +"reborn-tools-update v1\nversion #{version}\n"
      files.zip(data) { |f, d| head << "file #{f} #{d.bytesize} #{Digest::SHA256.hexdigest(d)}\n" }
      head.b + "\n".b + data.map { |d| "#{[d].pack('m0')}\n" }.join.b
    end

    # The key the games check packages against: KEY_N in the core.
    def games_key
      text = File.read(File.join(ROOT, CORE), encoding: 'utf-8')
      (text[/KEY_N = %w\[(.*?)\]\.join\.hex/m, 1] || '0').split.join.hex
    end

    # UPDATE_SIGNING_KEY, refused unless it's the private half of the games' key.
    def signing_key(pem = ENV['UPDATE_SIGNING_KEY'].to_s)
      raise 'build: UPDATE_SIGNING_KEY is not set: the update package must be signed' if pem.strip.empty?
      key = OpenSSL::PKey::RSA.new(pem)
      raise 'build: UPDATE_SIGNING_KEY is not an RSA private key' unless key.private?
      raise "build: UPDATE_SIGNING_KEY isn't the key the games check (KEY_N in #{CORE})" unless key.n.to_i == games_key
      key
    rescue OpenSSL::PKey::PKeyError => e
      raise "build: UPDATE_SIGNING_KEY: #{e.message}"
    end

    def notes(version)
      text = File.read(File.join(ROOT, 'CHANGELOG.md'), encoding: 'utf-8')
      section = text[/^## #{Regexp.escape(version)}\b[^\n]*\n(.*?)(?=^## |\z)/m, 1].to_s.strip
      raise "build: CHANGELOG.md has no section for #{version}" if section.empty?
      "#{section}\n\n**Install:** unzip `reborn-tools.zip` into the game folder (next to `Game.exe`). " \
        "Already installed? Choose Update Reborn Tools on the title screen.\n"
    end

    def run(out)
      key = signing_key
      version = JSON.parse(File.read(File.join(ROOT, 'version.json'))).fetch('version')
      stage_dir = File.join(out, 'stage')
      stage(stage_dir, version)
      File.binwrite(File.join(out, 'reborn-tools-signed.update'), package(stage_dir, version, key))
      File.binwrite(File.join(out, 'reborn-tools.update'), legacy_package(stage_dir, version))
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
  if ARGV.include?('--check-key')   # the release checks the secret before it tags anything
    Build.signing_key
    puts "build: UPDATE_SIGNING_KEY matches the games' key"
    exit
  end
  out = File.expand_path((i = ARGV.index('--out')) ? ARGV[i + 1] : File.join(Build::ROOT, 'dist'))
  FileUtils.mkdir_p(out)
  Build.run(out)
end
