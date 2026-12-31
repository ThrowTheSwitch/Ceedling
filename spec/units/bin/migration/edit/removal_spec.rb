# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/removal'

describe Migration::Removal do
  include MigrationHelper

  def removal(yaml, path)
    doc = migration_document( yaml )
    return [doc, described_class.new( doc, path )]
  end

  it 'removes an entry with the comment lines directly above it' do
    _doc, removal = removal( ":a:\n  :x: 1\n  # about b\n  :b: 2  # t\n  :c: 3\n", [:a, :b] )
    expect( [removal.first_line, removal.last_line, removal.path] ).to eq( [2, 3, [:a, :b]] )
    expect( removal.comments ).to eq( [[2, '# about b'], [3, '# t']] )
    expect( removal.edit ).to eq( Migration::LinesEdit.new( first_line: 2, last_line: 3, lines: [] ) )
    expect( removal.cascaded? ).to be( false )
  end

  it 'leaves a comment indented less than the entry, and one set off by a blank line' do
    _doc, removal = removal( ":a:\n# section note\n  :b: 1\n  # apart\n\n  :c: 2\n", [:a, :b] )
    expect( [removal.first_line, removal.last_line] ).to eq( [2, 2] )
    _doc, removal = removal( ":a:\n  :b: 1\n  # apart\n\n  :c: 2\n  :d: 3\n", [:a, :c] )
    expect( [removal.first_line, removal.last_line] ).to eq( [4, 4] )
  end

  it 'takes an emptied parent with it, up to the top level' do
    _doc, removal = removal( ":keep: 1\n:a:\n  :b:\n    :c: 1\n", [:a, :b, :c] )
    expect( removal.path ).to eq( [:a] )
    expect( [removal.first_line, removal.last_line] ).to eq( [1, 3] )
    expect( removal.cascaded? ).to be( true )
  end

  it 'does not empty a mapping that also merges keys in' do
    _doc, removal = removal( ":base: &b\n  :k: 1\n:use:\n  <<: *b\n  :j: 2\n", [:use, :j] )
    expect( removal.path ).to eq( [:use, :j] )
  end

  it 'never removes the whole document through the top level' do
    _doc, removal = removal( ":only: 1\n", [:only] )
    expect( removal.path ).to eq( [:only] )
  end

  it 'removes a blank line the removal would leave doubled' do
    _doc, removal = removal( ":a: 1\n\n:b: 2\n\n:c: 3\n", [:b] )
    expect( [removal.first_line, removal.last_line] ).to eq( [2, 3] )
    _doc, removal = removal( ":b: 2\n\n:c: 3\n", [:b] )
    expect( [removal.first_line, removal.last_line] ).to eq( [0, 1] )
  end

  it 'takes the blank lines before an entry at the end of the file, and those after it' do
    _doc, removal = removal( ":a: 1\n\n\n:b: 2\n\n", [:b] )
    expect( [removal.first_line, removal.last_line] ).to eq( [1, 4] )
  end

  it 'refuses an entry sharing its line with other content' do
    expect { removal( ":a: {b: 1, c: 2}\n", [:a, 'b'] ) }.to raise_error( Migration::Unsupported, /whole lines/ )
  end

  describe '.whole_lines?' do
    it 'is true for an entry on lines of its own, trailing comment allowed' do
      doc = migration_document( ":a:\n  :b: 1  # c\n  :f: [x, y]\n" )
      expect( described_class.whole_lines?( doc, doc.entry( [:a, :b] ) ) ).to be( true )
      expect( described_class.whole_lines?( doc, doc.entry( [:a, :f] ) ) ).to be( true )
      expect( described_class.whole_lines?( doc, doc.entry( [:a, :f, 0] ) ) ).to be( false )
      expect( described_class.whole_lines?( doc, nil ) ).to be( false )
    end

    it 'is false for a mapping entry inline after a sequence dash' do
      doc = migration_document( ":a:\n  - :b: 1\n    :c: 2\n" )
      expect( described_class.whole_lines?( doc, doc.entry( [:a, 0, :b] ) ) ).to be( false )
      expect( described_class.whole_lines?( doc, doc.entry( [:a, 0, :c] ) ) ).to be( true )
    end
  end

  it 'tells entries inside flow collections' do
    doc = migration_document( ":a: [x]\n:b:\n  - y\n" )
    expect( described_class.in_flow?( doc, doc.entry( [:a, 0] ) ) ).to be( true )
    expect( described_class.in_flow?( doc, doc.entry( [:b, 0] ) ) ).to be( false )
  end
end
