# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'

describe Migration::Entry do
  include MigrationHelper

  let(:doc) do
    migration_document( <<~YAML )
      :project:
        :build_root: build
        :empty:
        :tilde: ~
        :block: |
          text
        :list:
          - a
          - :b
        :flow: [x, y]
        :multi: {x: 1,
          y: 2}
      :defs: &d
        :k: 1
      :alias: *d
    YAML
  end

  it 'describes a scalar mapping entry' do
    entry = doc.entry( [:project, :build_root] )
    expect( entry.key ).to eq( :build_root )
    expect( entry.parent_path ).to eq( [:project] )
    expect( entry.kind ).to eq( :scalar )
    expect( entry.sequence_item? ).to be( false )
    expect( [entry.first_line, entry.last_line, entry.indent] ).to eq( [1, 1, 2] )
    expect( entry.lines ).to eq( 1..1 )
    expect( entry.single_line? ).to be( true )
    expect( entry.to_s ).to eq( ':project ↳ :build_root' )
  end

  it 'counts an empty value, ~, and null as null' do
    expect( doc.entry( [:project, :empty] ).kind ).to eq( :null )
    expect( doc.entry( [:project, :tilde] ) ).to be_null
    expect( migration_document( ":a: null\n:b: 'null'\n" ).entry( [:b] ).null? ).to be( false )
  end

  it 'describes collections' do
    expect( doc.entry( [:project] ).kind ).to eq( :mapping )
    expect( doc.entry( [:project] ).collection? ).to be( true )
    expect( doc.entry( [:project, :list] ).kind ).to eq( :sequence )
    expect( doc.entry( [:project, :list] ).flow? ).to be( false )
  end

  it 'describes sequence items' do
    item = doc.entry( [:project, :list, 1] )
    expect( item.sequence_item? ).to be( true )
    expect( item.key ).to eq( 1 )
    expect( item.key_node ).to be_nil
    expect( item.indent ).to eq( 4 )
  end

  it 'tells single-line from multi-line flow collections' do
    expect( doc.entry( [:project, :flow] ).flow? ).to be( true )
    expect( doc.entry( [:project, :flow] ).multiline_flow? ).to be( false )
    expect( doc.entry( [:project, :multi] ).multiline_flow? ).to be( true )
  end

  it 'recognizes block scalars and spans their content' do
    entry = doc.entry( [:project, :block] )
    expect( entry.block_scalar? ).to be( true )
    expect( [entry.first_line, entry.last_line] ).to eq( [4, 5] )
    expect( entry.single_line? ).to be( false )
  end

  it 'names an anchor and recognizes an alias' do
    expect( doc.entry( [:defs] ).anchor ).to eq( 'd' )
    expect( doc.entry( [:alias] ).kind ).to eq( :alias )
    expect( doc.entry( [:project, :build_root] ).anchor ).to be_nil
  end

  it 'is frozen' do
    expect( doc.entry( [:project] ) ).to be_frozen
  end
end
