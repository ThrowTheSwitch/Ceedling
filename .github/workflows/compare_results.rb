# Compares RSpec JSON results by each example's name, status and pending reason
require 'json'

runs = ARGV.to_h do |path|
  examples = JSON.parse( File.read( path, encoding: 'UTF-8' ) )['examples']
  [path, examples.map { |example| [example['full_description'], example['status'], example['pending_message']] }.tally]
end

first, *rest = runs.keys
same = rest.map do |path|
  gone  = runs[first].reject { |key, count| runs[path][key] == count }
  fresh = runs[path].reject { |key, count| runs[first][key] == count }
  puts "#{path} against #{first}: #{runs[path].values.sum} and #{runs[first].values.sum} examples, #{gone.size + fresh.size} differ"
  (gone.keys.first( 10 ).map { |key| "  - #{key}" } + fresh.keys.first( 10 ).map { |key| "  + #{key}" }).each { |line| puts line }
  gone.empty? && fresh.empty?
end
exit( same.all? )
