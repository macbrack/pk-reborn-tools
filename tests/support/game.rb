# Stand-ins for the game's classes and functions, shared by the tests. Each test loads only the mods it needs.
require 'minitest/autorun'

$VERBOSE = nil   # reloading a mod (as F12 does) redefines its constants
ROOT = File.expand_path('../..', __dir__)

def _INTL(s, *a)
  a.each_with_index { |v, i| s = s.gsub("{#{i + 1}}", v.to_s) }
  s
end

def load_mod(name)
  load File.join(ROOT, 'patch/Mods', "#{name}.rb")
end

def load_core
  load_mod('zzzz_0_reborn_tools')
end

class Switches
  def initialize; @h = Hash.new(false); end
  def [](k); @h[k]; end
  def []=(k, v); @h[k] = v; end
end

# Runs the block with one of the pack's settings (RebornSettings) chosen, then back at every default.
def with_setting(tag, value)
  RebornSettings.set(tag, value)
  yield
ensure
  RebornSettings.reload
end
