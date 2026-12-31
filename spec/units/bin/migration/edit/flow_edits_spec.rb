# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/edit/operations'
require 'migration/verify/verifier'

describe Migration::FlowEdits do
  include MigrationHelper

  # The text after applying an operation's result, verified against its declared effects
  def applied(doc, result)
    set = Migration::ChangeSet.new( protected_spans: doc.index.protected_spans )
    raise 'change refused' unless set.add( result.change )

    lines, = set.apply( doc.lines, (1..doc.lines.length).to_a )
    after = doc.with_lines( lines, loader: migration_loader )
    Migration::Verifier.check!( before: doc.data, effects: set.effects, after: after.data, rule: 'spec' )
    return lines.map { |line| "#{line}\n" }.join
  end

  def operate(yaml)
    doc = migration_document( yaml )
    return applied( doc, yield( Migration::Operations.new( doc ) ) )
  end

  it 'rewrites a single-line flow sequence without an item, keeping what follows it' do
    expect( operate( ":a: [x, y, z]  # c\n" ) { |ops| ops.remove( [:a, 1] ) } ).to eq( ":a: [x, z]  # c\n" )
  end

  it 'leaves an empty flow collection when its last item goes' do
    expect( operate( ":a: [x, y]\n:b: 1\n" ) { |ops| ops.remove( [:a, 0] ) } ).to eq( ":a: [y]\n:b: 1\n" )
  end

  it 'removes, inserts and rewrites in a flow mapping' do
    expect( operate( ":a: {x: 1, y: 2}\n" ) { |ops| ops.remove( [:a, 'x'] ) } ).to eq( ":a: {y: 2}\n" )
    expect( operate( ":a: {x: 1, y: 2}\n" ) { |ops| ops.insert( [:a], 'z', 3 ) } ).to eq( ":a: {x: 1, y: 2, z: 3}\n" )
    expect( operate( ":a: {x: 1, y: 2}\n" ) { |ops| ops.rewrite( [:a, 'x'], 'w', 5 ) } ).to eq( ":a: {y: 2, w: 5}\n" )
  end

  it 'regenerates a flow collection written across lines as a block, reporting the path asked for' do
    doc = migration_document( ":a: [x,\n  y]\n:b: 1\n" )
    result = Migration::Operations.new( doc ).remove( [:a, 0] )
    expect( applied( doc, result ) ).to eq( ":a:\n  - y\n:b: 1\n" )
    expect( result.path ).to eq( [:a, 0] )
  end

  it 'regenerates a flow mapping as a block when a Symbol key or value is added, since libyaml rejects :sym in flow' do
    expect( operate( ":a: {x: 1}\n" ) { |ops| ops.insert( [:a], :z, 3 ) } ).to eq( ":a:\n  x: 1\n  :z: 3\n" )
    expect( operate( ":a: {x: 1}\n" ) { |ops| ops.insert( [:a], 'z', :s ) } ).to eq( ":a:\n  x: 1\n  z: :s\n" )
  end
end
