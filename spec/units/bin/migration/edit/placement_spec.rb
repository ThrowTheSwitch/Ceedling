# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/placement'
require 'migration/edit/block_emitter'

describe Migration::Placement do
  include MigrationHelper

  def placed(yaml, parent_path, after: nil, value: 1)
    doc = migration_document( yaml )
    placement = described_class.new( doc, parent_path, after: after )
    emitter = Migration::BlockEmitter.new( doc.style )
    edits = placement.edits( emitter ) { |indent| emitter.entry( :new, value, indent ) }
    set = Migration::ChangeSet.new
    set.add( Migration::Change.new( edits: edits, effects: [] ) )
    return set.apply( doc.lines, [] ).first.map { |line| "#{line}\n" }.join
  end

  it 'adds at the end of an existing section, indented like its children' do
    expect( placed( ":a:\n    :b: 1\n\n:c: 2\n", [:a] ) ).to eq( ":a:\n    :b: 1\n    :new: 1\n\n:c: 2\n" )
  end

  it 'adds after a named sibling' do
    expect( placed( ":a:\n  :b: 1\n  :c: 2\n", [:a], after: :b ) ).to eq( ":a:\n  :b: 1\n  :new: 1\n  :c: 2\n" )
  end

  it 'creates missing levels below the deepest existing ancestor' do
    placement = described_class.new( migration_document( ":a:\n  :b: 1\n" ), [:a, :x, :y] )
    expect( placement.anchor.path ).to eq( [:a] )
    expect( placement.missing ).to eq( [:x, :y] )
    expect( placed( ":a:\n  :b: 1\n", [:a, :x, :y] ) ).to eq( ":a:\n  :b: 1\n  :x:\n    :y:\n      :new: 1\n" )
  end

  it 'creates a new top-level section after a blank line' do
    expect( placed( ":a: 1\n", [:z] ) ).to eq( ":a: 1\n\n:z:\n  :new: 1\n" )
    expect( placed( ":a: 1\n\n:b: 2\n", [:z] ) ).to eq( ":a: 1\n\n:b: 2\n\n:z:\n  :new: 1\n" )
  end

  it 'adds at the top level and to an empty file' do
    expect( placed( ":a: 1\n", [] ) ).to eq( ":a: 1\n\n:new: 1\n" )
    expect( placed( '', [] ) ).to eq( ":new: 1\n" )
    expect( described_class.new( migration_document( '' ), [] ).indent ).to eq( 0 )
  end

  it 'adds the top-level section after the last section, before trailing comments' do
    expect( placed( ":a: 1\n# trailing\n", [:z] ) ).to eq( ":a: 1\n\n:z:\n  :new: 1\n# trailing\n" )
  end

  it 'gives a null section its first children' do
    expect( placed( ":a:\n:b: 2\n", [:a] ) ).to eq( ":a:\n  :new: 1\n:b: 2\n" )
  end

  it 'removes an explicit null from a section given children' do
    pending( 'framework bug: removing `~` leaves the space before it, so `:a: ~` becomes `:a: ` with trailing whitespace' )
    expect( placed( ":a: ~\n:b: 2\n", [:a] ) ).to eq( ":a:\n  :new: 1\n:b: 2\n" )
  end

  it 'adds to a single-line flow mapping only through FlowEdits, and refuses levels below one' do
    expect( described_class.new( migration_document( ":a: {b: 1}\n" ), [:a] ).missing ).to eq( [] )
    expect { described_class.new( migration_document( ":a: {b: 1}\n" ), [:a, :c] ) }.to raise_error( Migration::Unsupported )
  end

  it 'refuses to add under a scalar or a sequence' do
    expect { described_class.new( migration_document( ":a: 1\n" ), [:a] ) }.to raise_error( Migration::Unsupported, /block mapping/ )
    expect { described_class.new( migration_document( ":a:\n  - x\n" ), [:a] ) }.to raise_error( Migration::Unsupported )
  end
end
