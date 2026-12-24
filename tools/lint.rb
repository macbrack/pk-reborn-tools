# Syntax-checks every Ruby file in the repo. Usage: ruby tools/lint.rb
require 'open3'
root = File.expand_path('..', __dir__)
files = Dir[File.join(root, '{patch,tests,tools}', '**', '*.rb')].sort
bad = files.map { |f| Thread.new { o, st = Open3.capture2e(RbConfig.ruby, '-c', f); st.success? ? nil : o } }
           .map(&:value).compact
bad.each { |b| puts b }
puts bad.empty? ? "lint: #{files.size} files OK" : "lint: #{bad.size} file(s) failed"
exit(bad.empty? ? 0 : 1)
