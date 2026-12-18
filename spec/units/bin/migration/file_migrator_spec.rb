# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/file_migrator'
require 'migration/rules/rule_kit'

describe Migration::FileMigrator do
  include MigrationHelper

  let(:context) { Migration::Context.new( era: '0.31', target_version: '1.2.3' ) }

  def migrator(logger: nil)
    return described_class.new( loader: migration_loader, context: context, logger: logger )
  end

  it 'runs steps in order, each rule seeing what the one before produced' do
    add = Migration::RuleKit.rule( 'A' ) { |plan| plan.add( [:section, :made], 1 ) }
    rename = Migration::RuleKit.rename_key( 'B', [:section, :made], :renamed )
    steps = [Migration::Step.new( '1.0.0', [add] ), Migration::Step.new( '1.1.0', [rename] )]
    outcome = migrator.run( migration_document( ":a: 1\n" ), steps )
    expect( outcome.document.data ).to eq( { a: 1, section: { renamed: 1 } } )
    expect( outcome.events.map( &:step ) ).to eq( ['1.0.0', '1.1.0'] )
    expect( outcome.events.map( &:rule ) ).to eq( ['A', 'B'] )
  end

  it 'tracks the original line of every line through the run' do
    remove = Migration::RuleKit.remove( 'A', [:b], reason: 'r' )
    add = Migration::RuleKit.rule( 'B' ) { |plan| plan.add( [:d], 4 ) }
    outcome = migrator.run( migration_document( ":a: 1\n:b: 2\n:c: 3\n" ), [Migration::Step.new( 'x', [remove, add] )] )
    expect( outcome.origins ).to eq( [1, 3, nil, nil] )
    expect( outcome.document.lines ).to eq( [':a: 1', ':c: 3', '', ':d: 4'] )
  end

  it 'collects events into the array given, keeping them when a rule fails' do
    events = []
    good = Migration::RuleKit.rule( 'A' ) { |plan| plan.notice( [], 'first' ) }
    bad = Migration::RuleKit.rule( 'B' ) { |_plan| raise Migration::Error.new( 'boom' ) }
    expect { migrator.run( migration_document( ":a: 1\n" ), [Migration::Step.new( 'x', [good, bad] )], events: events ) }.to raise_error( Migration::Error )
    expect( events.map( &:change ) ).to eq( ['first'] )
  end

  it 'drops a change whose edit does not match its declared effect, keeping the rule\'s other changes' do
    liar = Migration::RuleKit.rule( 'LIAR' ) do |plan|
      plan.remove( [:b], reason: 'r' )
      plan.change_set.add( Migration::Change.new( edits: [Migration::LinesEdit.new( first_line: 0, last_line: 0, lines: [':a: 2'] )], effects: [] ) )
    end
    outcome = migrator.run( migration_document( ":a: 1\n:b: 2\n" ), [Migration::Step.new( 'x', [liar] )] )
    expect( outcome.document.data ).to eq( { a: 1 } )
    expect( outcome.events.map( &:label ) ).to eq( ['REMOVED'] )
  end

  it 'reports changes of one rule that collide as unmigrated, keeping the first' do
    both = Migration::RuleKit.rule( 'BOTH' ) do |plan|
      plan.add( [:x, :p], 1 )
      plan.add( [:x, :q], 2 )
    end
    outcome = migrator.run( migration_document( ":a: 1\n" ), [Migration::Step.new( 'x', [both] )] )
    expect( outcome.document.data ).to eq( { a: 1, x: { p: 1 } } )
    expect( outcome.events.map( &:label ) ).to eq( ['ADDED', 'UNMIGRATED'] )
    expect( outcome.events.last.reason ).to include( 'collides' )
    expect( outcome.events.last.changed ).to be( false )
  end

  it 'leaves the document unchanged when a rule\'s only change does not match its declared effect' do
    liar = Migration::RuleKit.rule( 'LIAR' ) do |plan|
      plan.change_set.add( Migration::Change.new( edits: [Migration::LinesEdit.new( first_line: 0, last_line: 0, lines: [':a: 2'] )], effects: [] ) )
    end
    outcome = migrator.run( migration_document( ":a: 1\n" ), [Migration::Step.new( 'x', [liar] )] )
    expect( outcome.document.data ).to eq( { a: 1 } )
  end

  it 'logs each rule at debug' do
    messages = []
    rule = Migration::RuleKit.rule( 'A' ) { |plan| plan.notice( [], 'n' ) }
    migrator( logger: ->(message) { messages << message } ).run( migration_document( ":a: 1\n" ), [Migration::Step.new( '1.0.0', [rule] )] )
    expect( messages ).to eq( ['Rule A (1.0.0): 1 event(s), 0 change(s)'] )
  end

  it 'leaves a document no rule changes as it was' do
    doc = migration_document( ":a: 1  # c\n" )
    outcome = migrator.run( doc, [Migration::Step.new( 'x', [Migration::RuleKit.remove( 'A', [:zz], reason: 'r' )] )] )
    expect( outcome.document ).to be( doc )
    expect( outcome.origins ).to eq( [1] )
  end
end
