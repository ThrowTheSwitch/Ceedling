# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/report/event_format'
require 'migration/report/unchanged_runs'

describe Migration::EventFormat do
  def event(**fields)
    return Migration::Event.new( label: 'RENAMED', changed: true, lines: [9, 9], path: [:a], change: ':a ➡️ :b', dropped: [], relocated: [], **fields )
  end

  it 'lays out line, label and change in columns, the label padded to the width given' do
    expect( described_class.line( event, width: 11, label_width: 9 ) ).to eq( 'Line 9       RENAMED   :a ➡️ :b' )
    expect( described_class.line( event, width: 11 ) ).to eq( 'Line 9       RENAMED      :a ➡️ :b' )
  end

  it 'gives the columns up to where the message starts' do
    expect( described_class.prefix( event, width: 7, label_width: 7 ) ).to eq( 'Line 9   RENAMED ' )
  end

  it 'refuses a label outside the vocabulary' do
    expect { described_class.prefix( event( label: 'BOGUS' ) ) }.to raise_error( ArgumentError, /BOGUS/ )
  end

  it 'ranges multi-line spans, leaves added text blank, and marks file-wide events' do
    expect( described_class.reference( event( lines: [22, 26] ) ) ).to eq( 'Lines 22–26' )
    expect( described_class.reference( event( lines: nil ) ) ).to eq( '' )
    expect( described_class.reference( event( lines: nil, changed: false ) ) ).to eq( 'File' )
    expect( described_class.line( event( label: 'ADDED', lines: nil ), width: 6, label_width: 5 ) ).to eq( '        ADDED :a ➡️ :b' )
  end

  it 'shows the display label for decisions' do
    expect( described_class.line( event( label: 'UNMIGRATED', decision: :defaulted ) ) ).to include( 'DEFAULTED' )
  end

  it 'adds where a moved entry now is, the reason, and comment notes' do
    text = described_class.line( event( label: 'MOVED', reason: 'why', dropped: [[5, '# a']], relocated: [[7, '# b'], [8, '# c']] ), now_line: 40 )
    expect( text ).to end_with( ':a ➡️ :b (now line 40; why; 2 comments relocated from lines 7, 8; 1 comment dropped from line 5)' )
  end

  it 'puts the reason alone in parentheses, and leaves out lines comments had none of' do
    expect( described_class.message( event( reason: 'why' ) ) ).to eq( ':a ➡️ :b (why)' )
    expect( described_class.message( event( dropped: [[nil, '# a']] ) ) ).to eq( ':a ➡️ :b (1 comment dropped)' )
    expect( described_class.message( event ) ).to eq( ':a ➡️ :b' )
  end

  it 'leaves out a now-line that did not change' do
    expect( described_class.line( event, now_line: 9 ) ).not_to include( 'now line' )
  end
end

describe Migration::UnchangedRuns do
  include MigrationHelper

  let( :document ) { migration_document( "# top\n:project:\n  :a: 1\n  :b: 2\n\n:paths:\n  :test: []\n" ) }

  def event(lines, dropped: [])
    return Migration::Event.new( label: 'REMOVED', lines: lines, path: [], change: 'x', dropped: dropped, relocated: [] )
  end

  it 'merges untouched lines into runs naming the sections they span' do
    runs = described_class.events( document, [event( [3, 3] )] )
    expect( runs.map { |run| [run.lines, run.change] } ).to eq( [[[1, 2], ':project'], [[4, 7], ':project, :paths']] )
    expect( runs.map( &:label ).uniq ).to eq( ['UNCHANGED'] )
  end

  it 'counts dropped comment lines as touched' do
    runs = described_class.events( document, [event( [3, 3], dropped: [[1, '# top']] )] )
    expect( runs.first.lines ).to eq( [2, 2] )
  end

  it 'names a run of only comments and blank lines as such' do
    runs = described_class.events( document, [event( [2, 7] )] )
    expect( runs.map( &:change ) ).to eq( ['(comments and blank lines)'] )
  end

  it 'ignores events on added text' do
    expect( described_class.events( document, [event( nil )] ).map( &:lines ) ).to eq( [[1, 7]] )
  end
end
