# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/document/psych_compat'

describe Migration::PsychCompat do
  it 'parses a stream with node positions' do
    stream = described_class.parse( ":a: 1\n", 'project.yml' )
    expect( stream ).to be_a( Psych::Nodes::Stream )
    expect( stream.children.first.root.start_line ).to eq( 0 )
  end

  it 'reports node positions as available' do
    expect( described_class.marks? ).to be( true )
  end

  it 'turns a syntax error into a ParseError with 1-based line and column' do
    expect { described_class.parse( ":a:\n  :b: [1, 2\n", 'p.yml' ) }.to raise_error( Migration::ParseError ) do |error|
      expect( error.message ).to start_with( 'YAML syntax error: ' )
      expect( error.line ).to be >= 2
      expect( error.column ).to be_a( Integer )
    end
  end

  it 'tells flow collections from block collections' do
    root = described_class.parse( ":a: [1]\n:b: {c: 1}\n:d:\n  - 1\n", 'p.yml' ).children.first.root
    values = root.children.each_slice( 2 ).map( &:last )
    expect( values.map { |node| described_class.flow?( node ) } ).to eq( [true, true, false] )
    expect( described_class.flow?( root.children.first ) ).to be( false )
  end

  it 'recognizes literal and folded block scalars' do
    root = described_class.parse( ":a: |\n  x\n:b: >\n  y\n:c: z\n", 'p.yml' ).children.first.root
    values = root.children.each_slice( 2 ).map( &:last )
    expect( values.map { |node| described_class.block_scalar?( node ) } ).to eq( [true, true, false] )
  end

  it 'refuses, naming its version, a Psych that cannot report node positions' do
    allow( described_class ).to receive( :marks? ).and_return( false )
    expect { described_class.parse( ":a: 1\n", 'p.yml' ) }.to raise_error( Migration::Error, /library \(#{Regexp.escape( Psych::VERSION )}\) does not report node positions/ )
  end
end
