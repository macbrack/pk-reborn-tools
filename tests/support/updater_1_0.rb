# The updater of Reborn Tools 1.0.0 and 1.0.1, before signing: its package reader as released (v1.0.1's core,
# RebornTools.package_version and unpack). Those installs update only through reborn-tools.update, so every release
# must keep giving them a package this reads (Build.legacy_package). Never change it: it is what players have.
module Updater10
  SAFE_PATH = %r{\Apatch/(?:[A-Za-z0-9 _-][A-Za-z0-9 _.-]*/)*[A-Za-z0-9 _-][A-Za-z0-9 _.-]*\z}

  class << self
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
  end
end
