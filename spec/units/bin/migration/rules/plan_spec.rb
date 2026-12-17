# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'stringio'
require 'migration_helper'
require 'migration/rules/rule_kit'

describe Migration::Plan do
  include MigrationHelper

  def rule(&apply)
    return Migration::RuleKit.rule( 'T1', &apply )
  end

  def confirm(safe: false)
    return Interview::Confirm.new( id: 'test.question', title: 'Change it?', default: true, safe_default: safe )
  end

  let(:yaml) { ":project:\n  # note\n  :old: 1\n  :keep: 2\n:list:\n  - a\n  - b\n" }

  it 'reads the document' do
    seen = {}
    migrate_yaml( yaml, rule do |plan|
      seen = { value: plan.value( [:project, :old] ), default: plan.value( [:nope], :d ), present: plan.present?( [:list, 1] ),
               keys: plan.keys( [:project] ), entry: plan.entry( [:list] ).kind, indirect: plan.indirect?( [:project, :old] ),
               locate: plan.locate( [:project, :old] ), token: plan.token( 'x' * 80 ), context: plan.context.era }
    end )
    expect( seen ).to eq( { value: 1, default: :d, present: true, keys: [:old, :keep], entry: :sequence, indirect: false,
                            locate: 'Line 3  :project ↳ :old', token: "#{'x' * 57}...", context: '0.31' } )
  end

  it 'records a RENAMED event with original lines, rule and step' do
    outcome = migrate_yaml( yaml, rule { |plan| plan.rename_key( [:project, :old], :new, reason: 'why' ) } )
    event = outcome.events.first
    expect( [event.label, event.lines, event.change, event.reason, event.rule, event.step, event.changed] ).to eq(
      ['RENAMED', [3, 3], ':project ↳ :old ➡️ :new', 'why', 'T1', 'test', true]
    )
    expect( migrated_text( outcome ) ).to include( ':new: 1' )
  end

  it 'records rewrites with old and new values, and a custom label' do
    outcome = migrate_yaml( yaml, rule { |plan| plan.rewrite( [:list, 0], 'z', label: 'RENAMED' ) } )
    expect( event_summary( outcome ) ).to eq( [['RENAMED', 6, ':list ↳ [0]  a ➡️ z']] )
  end

  it 'records removals with dropped comments in original lines, and the cascade' do
    outcome = migrate_yaml( yaml, rule { |plan| plan.remove( [:project, :old], reason: 'gone', action: 'Check it.' ) } )
    event = outcome.events.first
    expect( [event.label, event.dropped, event.action] ).to eq( ['REMOVED', [[2, '# note']], 'Check it.'] )

    outcome = migrate_yaml( ":a:\n  :b: 1\n:c: 2\n", rule { |plan| plan.remove( [:a, :b], reason: 'gone' ) } )
    expect( outcome.events.first.reason ).to eq( 'gone; :a was left empty and went too' )
    expect( outcome.events.first.target_path ).to eq( [:a] )
    expect( migrated_text( outcome ) ).to eq( ":c: 2\n" )
  end

  it 'records moves, additions and restructures with their targets' do
    outcome = migrate_yaml( yaml, rule do |plan|
      plan.move( [:project, :keep], [:other, :keep] )
      plan.add( [:project, :added], true )
      plan.restructure( [:list], ['c'], new_key: :items )
    end )
    expect( outcome.events.map( &:label ) ).to eq( ['MOVED', 'ADDED', 'RESTRUCTURED'] )
    expect( outcome.events.map( &:target_path ) ).to eq( [[:other, :keep], [:project, :added], [:items]] )
    expect( outcome.document.data ).to eq( { project: { old: 1, added: true }, items: ['c'], other: { keep: 2 } } )
  end

  it 'turns an unsafe change into UNMIGRATED with an action, changing nothing' do
    outcome = migrate_yaml( yaml, rule { |plan| plan.rename_key( [:project, :old], :keep ) } )
    event = outcome.events.first
    expect( event.label ).to eq( 'UNMIGRATED' )
    expect( event.change ).to end_with( 'not made' )
    expect( event.reason ).to start_with( 'could not be changed safely: ' )
    expect( event.action ).to start_with( 'Make this change by hand: ' )
    expect( migrated_text( outcome ) ).to eq( yaml )
  end

  it 'refuses a change overlapping one already made by the same rule' do
    outcome = migrate_yaml( yaml, rule do |plan|
      plan.remove( [:project, :old] )
      plan.rewrite( [:project, :old], 5 )
    end )
    expect( outcome.events.map( &:label ) ).to eq( ['REMOVED', 'UNMIGRATED'] )
    expect( outcome.events.last.reason ).to include( 'overlaps' )
  end

  it 'refuses to edit text an alias refers to' do
    outcome = migrate_yaml( ":a: &x\n  :k: 1\n:b: *x\n", rule { |plan| plan.rewrite( [:a, :k], 2 ) } )
    expect( outcome.events.first.label ).to eq( 'UNMIGRATED' )
    expect( migrated_text( outcome ) ).to eq( ":a: &x\n  :k: 1\n:b: *x\n" )
  end

  it 'records notices, warnings and unmigrated configuration without edits' do
    outcome = migrate_yaml( yaml, rule do |plan|
      plan.notice( [:project, :old], 'look', reason: 'r' )
      plan.warning( [:list], 'careful', action: 'Fix it.' )
      plan.unmigrated( [:list, 1], 'left' )
    end )
    expect( event_summary( outcome ) ).to eq( [['NOTICE', 3, 'look'], ['WARNING', 5, 'careful'], ['UNMIGRATED', 7, 'left']] )
    expect( outcome.events.map( &:changed ) ).to eq( [false, false, false] )
    expect( outcome.events.last.action ).to eq( 'Update :list ↳ [1] by hand.' )
    expect( migrated_text( outcome ) ).to eq( yaml )
  end

  it 'gives a path with no entry the lines of its nearest ancestor, and none for the top level' do
    outcome = migrate_yaml( yaml, rule do |plan|
      plan.notice( [:project, :missing, :deeper], 'a' )
      plan.notice( [:absent], 'b' )
    end )
    expect( outcome.events.map( &:lines ) ).to eq( [[1, 4], nil] )
  end

  describe '#decide' do
    it 'takes the safe default without a session, marking events DEFAULTED with an action' do
      question = confirm
      outcome = migrate_yaml( yaml, rule do |plan|
        plan.decide( question ) { |yes| plan.notice( [:project], "chose #{yes}" ) }
        plan.notice( [:project], 'after' )
      end )
      first, after = outcome.events
      expect( [first.display_label, first.change, first.decision] ).to eq( ['DEFAULTED', 'chose false', :defaulted] )
      expect( first.action ).to include( 'rerun interactively' )
      expect( [after.display_label, after.decision] ).to eq( ['NOTICE', nil] )
    end

    it 'applies a scripted answer, marking events DECIDED' do
      question = confirm
      outcome = migrate_yaml( yaml, rule { |plan| plan.decide( question ) { |yes| plan.rename_key( [:project, :old], :new ) if yes } },
                              answers: { 'test.question' => true } )
      event = outcome.events.first
      expect( [event.display_label, event.label, event.action] ).to eq( ['DECIDED', 'RENAMED', nil] )
    end

    it 'keeps an explicit action on a defaulted decision' do
      question = confirm
      outcome = migrate_yaml( yaml, rule { |plan| plan.decide( question ) { plan.notice( [:project], 'x', action: 'Mine.' ) } } )
      expect( outcome.events.first.action ).to eq( 'Mine.' )
    end

    it 'says whether a decision is in effect' do
      states = []
      question = confirm
      migrate_yaml( yaml, rule do |plan|
        states << plan.decision?
        plan.decide( question ) { states << plan.decision? }
        states << plan.decision?
      end )
      expect( states ).to eq( [false, true, false] )
    end
  end

  it 'reports lines in the original file after an earlier rule moved things' do
    first = rule { |plan| plan.add( [:project, :added], 1, after: :old ) }
    second = Migration::RuleKit.rule( 'T2' ) { |plan| plan.notice( [:project, :keep], 'here' ) }
    outcome = migrate_yaml( yaml, [first, second] )
    expect( outcome.events.last.lines ).to eq( [4, 4] )
    expect( outcome.origins ).to eq( [1, 2, 3, nil, 4, 5, 6, 7] )
  end
end
