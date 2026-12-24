# Runs every tests/test_*.rb in its own process, in parallel. Usage: ruby tests/run.rb [file ...]
require 'open3'
files = ARGV.empty? ? Dir[File.join(__dir__, 'test_*.rb')].sort : ARGV
results = files.map { |f| Thread.new { out, st = Open3.capture2e(RbConfig.ruby, f); [f, out, st.success?] } }.map(&:value)
results.each { |f, out, ok| puts "== #{File.basename(f)} #{ok ? 'ok' : 'FAILED'}", out }
failed = results.reject { |_, _, ok| ok }
puts failed.empty? ? "\nall #{results.size} test files passed" : "\n#{failed.size} of #{results.size} test files failed"
exit(failed.empty? ? 0 : 1)
