# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'

# Rules for the whole of Ceedling's own code, checked by reading its files
describe 'File lists in Ceedling\'s own code (integration)' do
  let(:checkout) { File.expand_path( '../../..', __dir__ ) }

  # Each line of the files `patterns` name that `rule` matches, as path, line number and text
  def lines_matching(rule, *patterns)
    files = patterns.flat_map { |pattern| Dir.glob( pattern, base: checkout ) }
    expect(files).to_not be_empty

    return files.sort.flat_map do |file|
      lines = File.readlines( File.join( checkout, file ), encoding: 'UTF-8' )
      lines.each_with_index.select { |line, _| line.match?( rule ) }.map { |line, index| "#{file}:#{index + 1}: #{line.strip}" }
    end
  end

  # File.join leaves a bracket in the path active, so `clean` would empty another directory.
  # FilePathUtils.glob escapes it.
  it 'name what `clean` and `clobber` remove with brackets escaped' do
    expect(lines_matching( /\b(CLEAN|CLOBBER)\.include\b.*\bFile\.join\b/, '{lib,plugins}/**/*.rake' )).to eq( [] )
  end
end
