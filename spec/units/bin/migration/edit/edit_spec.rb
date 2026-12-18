# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/edit/edit'

describe Migration::TextEdit do
  let(:lines) { [':a: 1  # c', ':b: 2'] }

  it 'replaces a span and keeps the rest of the line' do
    edit = described_class.new( first_line: 0, first_column: 4, last_line: 0, last_column: 5, text: 'TRUE' )
    expect( edit.apply( lines ) ).to eq( [0, 0, [':a: TRUE  # c']] )
    expect( edit.start ).to eq( [0, 4] )
    expect( edit.finish ).to eq( [0, 5] )
    expect( edit.insertion? ).to be( false )
  end

  it 'can join lines' do
    edit = described_class.new( first_line: 0, first_column: 4, last_line: 1, last_column: 4, text: 'x' )
    expect( edit.apply( lines ) ).to eq( [0, 1, [':a: x2']] )
  end

  it 'can split a line' do
    edit = described_class.new( first_line: 1, first_column: 3, last_line: 1, last_column: 5, text: "\n  :c: 3" )
    expect( edit.apply( lines ) ).to eq( [1, 1, [':b:', '  :c: 3']] )
  end
end

describe Migration::LinesEdit do
  it 'replaces whole lines' do
    edit = described_class.new( first_line: 1, last_line: 2, lines: ['x'] )
    expect( edit.apply( [] ) ).to eq( [1, 2, ['x']] )
    expect( edit.start ).to eq( [1, 0] )
    expect( edit.finish ).to eq( [3, 0] )
    expect( edit.insertion? ).to be( false )
  end

  it 'inserts before first_line when last_line is first_line - 1' do
    edit = described_class.new( first_line: 3, last_line: 2, lines: ['new'] )
    expect( edit.insertion? ).to be( true )
    expect( edit.start ).to eq( [3, 0] )
  end
end
