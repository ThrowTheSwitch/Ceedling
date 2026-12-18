# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration/document/psych_compat'
require 'migration/document/spans'

describe Migration::Spans do
  def value_nodes(yaml)
    root = Psych.parse_stream( yaml ).children.first.root
    return [root.children.each_slice( 2 ).map( &:last ), yaml.split( "\n", -1 )]
  end

  it 'ends a block mapping at its last child, not at the next token' do
    nodes, lines = value_nodes( ":a:\n  :b: 1\n\n# about c\n:c: 2\n" )
    expect( described_class.content_end( nodes.first, lines ) ).to eq( [1, 7] )
  end

  it 'ends a nested block collection at its deepest last child' do
    nodes, lines = value_nodes( ":a:\n  :b:\n    - x\n    - yy\n\n:c: 2\n" )
    expect( described_class.content_end( nodes.first, lines ) ).to eq( [3, 8] )
  end

  it 'ends a block scalar on its last non-blank line' do
    nodes, lines = value_nodes( ":a: |\n  one\n  two\n\n# next\n:c: 2\n" )
    expect( described_class.content_end( nodes.first, lines ) ).to eq( [2, 5] )
  end

  it 'ends an empty block scalar at its header' do
    nodes, lines = value_nodes( ":a: |-\n:c: 2\n" )
    expect( described_class.content_end( nodes.first, lines ) ).to eq( [0, 6] )
  end

  it 'ends scalars and flow collections where Psych does' do
    nodes, lines = value_nodes( ":a: [1, 2]  # c\n:b: x\n" )
    expect( described_class.content_end( nodes[0], lines ) ).to eq( [0, 10] )
    expect( described_class.content_end( nodes[1], lines ) ).to eq( [1, 5] )
  end

  it 'finds a block sequence item dash, even on the line above the item' do
    nodes, lines = value_nodes( ":a:\n  - x\n  -\n    y\n" )
    sequence = nodes.first
    expect( described_class.dash_position( sequence.children[0], sequence, lines ) ).to eq( [1, 2] )
    expect( described_class.dash_position( sequence.children[1], sequence, lines ) ).to eq( [2, 2] )
  end

  it 'places a flow item at the item itself' do
    nodes, lines = value_nodes( ":a: [x, y]\n" )
    sequence = nodes.first
    expect( described_class.dash_position( sequence.children[1], sequence, lines ) ).to eq( [0, 8] )
  end
end
