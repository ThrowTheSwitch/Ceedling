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

  # Rake's list leaves out files for their names and reads each path as a pattern. PathList
  # and CleanList do neither.
  it 'use no list of Rake\'s' do
    expect(lines_matching( /\bFileLists?\b/, '{lib,plugins,bin}/**/*.{rb,rake}', 'bin/ceedling' )).to eq( [] )
  end

  # A bracket left active in a path would have `clean` empty another directory.
  # FilePathUtils.glob escapes it, and `<<` reads no pattern at all.
  it 'name what `clean` and `clobber` remove with brackets escaped' do
    expect(lines_matching( /\b(CLEAN|CLOBBER)\.(include|add)\b(?!\( FilePathUtils\.glob\()/, '{lib,plugins}/**/*.rake' )).to eq( [] )
  end
end
