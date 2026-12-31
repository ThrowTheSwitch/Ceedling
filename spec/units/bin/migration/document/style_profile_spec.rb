# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'

describe Migration::StyleProfile do
  include MigrationHelper

  def style(yaml)
    return migration_document( yaml ).style
  end

  it 'falls back to Ceedling template style for a file with nothing to learn from' do
    profile = style( '' )
    expect( [profile.indent_width, profile.sequence_indent, profile.true_token, profile.false_token] ).to eq( [2, 2, 'TRUE', 'FALSE'] )
  end

  it 'learns the most common indent step' do
    expect( style( ":a:\n    :b: 1\n    :c:\n        :d: 1\n:e:\n  :f: 1\n" ).indent_width ).to eq( 4 )
  end

  it 'prefers the smaller step on a tie' do
    expect( style( ":a:\n    :b: 1\n:c:\n  :d: 1\n" ).indent_width ).to eq( 2 )
  end

  it 'learns whether sequence dashes sit under their key or past it' do
    expect( style( ":a:\n- x\n- y\n:b:\n  :c: 1\n" ).sequence_indent ).to eq( 0 )
    expect( style( ":a:\n    - x\n:b:\n  :c: 1\n" ).sequence_indent ).to eq( 4 )
  end

  it 'defaults the sequence indent to the indent step' do
    expect( style( ":a:\n   :b: 1\n" ).sequence_indent ).to eq( 3 )
  end

  it 'ignores flow collections and sequence items when learning steps' do
    expect( style( ":a: {b: 1}\n:c:\n  - :d: 1\n" ).indent_width ).to eq( 2 )
  end

  it 'spells booleans the way the file mostly does' do
    expect( style( ":a: true\n:b: false\n:c: TRUE\n" ).boolean( true ) ).to eq( 'true' )
    expect( style( ":a: true\n:b: FALSE\n:c: TRUE\n" ).boolean( false ) ).to eq( 'FALSE' )
    expect( style( ":a: true\n:b: FALSE\n" ).boolean( true ) ).to eq( 'TRUE' )
  end
end
