# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/edit/change_set'

describe Migration::ChangeSet do
  def text_edit(line, first, last, text)
    return Migration::TextEdit.new( first_line: line, first_column: first, last_line: line, last_column: last, text: text )
  end

  def lines_edit(first, last, lines)
    return Migration::LinesEdit.new( first_line: first, last_line: last, lines: lines )
  end

  def change(*edits, effects: [])
    return Migration::Change.new( edits: edits, effects: effects )
  end

  let(:lines) { ['a: 1', 'b: 2', 'c: 3', 'd: 4'] }
  let(:origins) { [1, 2, 3, 4] }

  it 'applies edits from the end backward so positions stay valid' do
    set = described_class.new
    expect( set.add( change( text_edit( 0, 3, 4, '10' ) ) ) ).to be( true )
    expect( set.add( change( lines_edit( 1, 1, [] ) ) ) ).to be( true )
    expect( set.add( change( lines_edit( 3, 2, ['new'] ) ) ) ).to be( true )
    expect( set.apply( lines, origins ) ).to eq( [['a: 10', 'c: 3', 'new', 'd: 4'], [1, 3, nil, 4]] )
  end

  it 'inserts before line 0 without replacing the file' do
    set = described_class.new
    set.add( change( lines_edit( 0, -1, ['# header'] ) ) )
    expect( set.apply( lines, origins ) ).to eq( [['# header'] + lines, [nil, 1, 2, 3, 4]] )
  end

  it 'appends after the last line' do
    set = described_class.new
    set.add( change( lines_edit( 4, 3, ['e: 5'] ) ) )
    expect( set.apply( lines, origins ).first.last ).to eq( 'e: 5' )
  end

  it 'keeps insertions at one point in the order they were added' do
    set = described_class.new
    set.add( change( lines_edit( 2, 1, ['first'] ) ) )
    set.add( change( lines_edit( 2, 1, ['second'] ) ) )
    expect( set.apply( lines, origins ).first ).to eq( ['a: 1', 'b: 2', 'first', 'second', 'c: 3', 'd: 4'] )
  end

  it 'places an insertion at a replaced line before the replacement' do
    set = described_class.new
    set.add( change( lines_edit( 2, 2, ['C: 3'] ) ) )
    set.add( change( lines_edit( 2, 1, ['inserted'] ) ) )
    expect( set.apply( lines, origins ).first ).to eq( ['a: 1', 'b: 2', 'inserted', 'C: 3', 'd: 4'] )
  end

  it 'keeps the origin of the first line a text edit touches' do
    set = described_class.new
    set.add( change( Migration::TextEdit.new( first_line: 1, first_column: 3, last_line: 2, last_column: 4, text: "x\ny: z" ) ) )
    expect( set.apply( lines, origins ) ).to eq( [['a: 1', 'b: x', 'y: z', 'd: 4'], [1, 2, nil, 4]] )
  end

  it 'refuses a change overlapping an accepted one, and accepts touching ones' do
    set = described_class.new
    set.add( change( lines_edit( 1, 2, [] ) ) )
    expect( set.add( change( text_edit( 2, 0, 1, 'x' ) ) ) ).to be( false )
    expect( set.add( change( lines_edit( 2, 1, ['inside'] ) ) ) ).to be( false )
    expect( set.add( change( lines_edit( 3, 3, [] ) ) ) ).to be( true )
    expect( set.add( change( lines_edit( 1, 0, ['before'] ) ) ) ).to be( true )
    expect( set.changes.length ).to eq( 3 )
  end

  it 'refuses a change that encloses an accepted one' do
    set = described_class.new
    set.add( change( lines_edit( 2, 2, [] ) ) )
    expect( set.add( change( lines_edit( 1, 3, [] ) ) ) ).to be( false )
  end

  it 'does not count a text edit ending at the start of a line as touching that line' do
    set = described_class.new( protected_spans: [[1, 2]] )
    to_next_line = Migration::TextEdit.new( first_line: 0, first_column: 2, last_line: 1, last_column: 0, text: '' )
    expect( set.add( change( to_next_line ) ) ).to be( true )
  end

  it 'refuses a change whose own edits overlap' do
    expect( described_class.new.add( change( lines_edit( 0, 1, [] ), lines_edit( 1, 1, [] ) ) ) ).to be( false )
  end

  it 'refuses a change touching protected text, but not an insertion at its edges' do
    set = described_class.new( protected_spans: [[1, 2]] )
    expect( set.add( change( text_edit( 2, 0, 1, 'x' ) ) ) ).to be( false )
    expect( set.add( change( lines_edit( 0, 1, [] ) ) ) ).to be( false )
    expect( set.add( change( lines_edit( 2, 1, ['between'] ) ) ) ).to be( false )
    expect( set.add( change( lines_edit( 1, 0, ['above'] ) ) ) ).to be( true )
    expect( set.add( change( lines_edit( 3, 2, ['below'] ) ) ) ).to be( true )
    expect( set.add( change( lines_edit( 3, 3, [] ) ) ) ).to be( true )
  end

  it 'lists effects last position first' do
    early = Migration::Effect::Delete.new( [:a] )
    late = Migration::Effect::Delete.new( [:d] )
    set = described_class.new
    set.add( change( lines_edit( 0, 0, [] ), effects: [early] ) )
    set.add( change( lines_edit( 3, 3, [] ), effects: [late] ) )
    expect( set.effects ).to eq( [late, early] )
  end

  it 'starts empty and leaves its input alone' do
    set = described_class.new
    expect( set ).to be_empty
    set.add( change( lines_edit( 0, 0, [] ) ) )
    set.apply( lines, origins )
    expect( lines.length ).to eq( 4 )
    expect( set ).not_to be_empty
  end
end
