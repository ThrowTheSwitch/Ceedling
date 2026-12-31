# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'

describe Migration::NodeIndex do
  include MigrationHelper

  def index(yaml)
    return migration_document( yaml ).index
  end

  it 'indexes every mapping entry and sequence item by key path' do
    idx = index( ":a:\n  :b: 1\n  :c:\n    - x\n    - :y: 2\n" )
    expect( idx.entries.keys ).to eq( [[:a], [:a, :b], [:a, :c], [:a, :c, 0], [:a, :c, 1], [:a, :c, 1, :y]] )
  end

  it 'lists children in file order' do
    idx = index( ":z: 1\n:a: 2\n:m: 3\n" )
    expect( idx.children( [] ).map( &:key ) ).to eq( [:z, :a, :m] )
    expect( idx.children( [:nothing] ) ).to eq( [] )
  end

  it 'keeps quoted and bare keys as Strings' do
    expect( index( "\":a\": 1\nb: 2\n" ).entries.keys ).to eq( [[':a'], ['b']] )
  end

  it 'indexes an empty file and a file of comments as having no entries' do
    expect( index( '' ).entries ).to eq( {} )
    expect( index( "# only a comment\n" ).entries ).to eq( {} )
    expect( index( "---\n...\n" ).entries ).to eq( {} )
  end

  it 'refuses several documents' do
    expect { index( ":a: 1\n---\n:b: 2\n" ) }.to raise_error( Migration::ParseError, /several YAML documents/ )
  end

  it 'refuses a top level that is not a mapping' do
    expect { index( "- a\n- b\n" ) }.to raise_error( Migration::ParseError, /not a mapping/ ) do |error|
      expect( error.line ).to eq( 1 )
    end
    expect { index( "just text\n" ) }.to raise_error( Migration::ParseError )
  end

  it 'records mappings that merge keys in with <<' do
    idx = index( ":base: &b\n  :k: 1\n:use:\n  <<: *b\n  :j: 2\n" )
    expect( idx.merges.to_a ).to eq( [[:use]] )
    expect( idx.entry( [:use, :k] ) ).to be_nil
    expect( idx.children( [:use] ).map( &:key ) ).to eq( [:j] )
  end

  it 'protects only anchors some alias refers to' do
    idx = index( ":base: &b\n  :k: 1\n:other: &o 2\n:use: *b\n" )
    expect( idx.protected_spans ).to eq( [[0, 1]] )
    expect( idx.protected?( 1, 1 ) ).to be( true )
    expect( idx.protected?( 2, 3 ) ).to be( false )
  end

  it 'protects lines that only touch an anchored span at either end' do
    idx = index( ":x: 0\n:base: &b\n  :k: 1\n:use: *b\n" )
    expect( idx.protected_spans ).to eq( [[1, 2]] )
    expect( idx.protected?( 0, 1 ) ).to be( true )
    expect( idx.protected?( 2, 3 ) ).to be( true )
    expect( idx.protected?( 0, 0 ) ).to be( false )
  end

  it 'says which lines hold an alias, or an anchor an alias uses' do
    idx = index( ":a: 1\n:base: &b\n  :k: 1\n:other: &o 2\n:use: *b\n" )
    expect( idx.aliasing?( 4, 4 ) ).to be( true )
    expect( idx.aliasing?( 1, 2 ) ).to be( true )
    expect( idx.aliasing?( 0, 0 ) ).to be( false )
    expect( idx.aliasing?( 3, 3 ) ).to be( false )
  end

  it 'keeps an anchor span when the alias comes later' do
    idx = index( ":a: &x [1, 2]\n:b: *x\n:c: *x\n" )
    expect( idx.protected_spans ).to eq( [[0, 0]] )
  end

  it 'records scalar spans for keys and values, a block scalar through its last line' do
    idx = index( ":a: |\n  # not a comment\n:b: 'x # y'\n" )
    expect( idx.scalar_spans ).to include( [0, 0, 0, 2], [0, 4, 1, 17], [2, 4, 2, 11] )
  end

  it 'starts a sequence item on its dash' do
    idx = index( ":a:\n  -\n    x\n" )
    expect( idx.entry( [:a, 0] ).first_line ).to eq( 1 )
    expect( idx.entry( [:a, 0] ).last_line ).to eq( 2 )
  end

  it 'is frozen' do
    expect( index( ":a: 1\n" ) ).to be_frozen
  end
end
