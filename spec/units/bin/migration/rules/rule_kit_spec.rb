# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/rule_kit'

describe Migration::RuleKit do
  include MigrationHelper

  it 'builds a Rule class with an ID' do
    rule = described_class.rule( 'X9' ) { |_plan| nil }
    expect( rule.superclass ).to eq( Migration::Rule )
    expect( rule.id ).to eq( 'X9' )
  end

  describe '.remove' do
    let(:rule) { described_class.remove( 'R', [:project, :gone], reason: 'r', action: 'a' ) }

    it 'removes the key' do
      outcome = migrate_yaml( ":project:\n  :gone: 1\n  :keep: 2\n", rule )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :keep: 2\n" )
      expect( outcome.events.first.action ).to eq( 'a' )
    end

    it 'does nothing when the key is absent' do
      expect( migrate_yaml( ":project:\n  :keep: 2\n", rule ).events ).to eq( [] )
    end

    it 'reports a key arriving through a merge as unmigrated' do
      outcome = migrate_yaml( ":base: &b\n  :gone: 1\n:project:\n  <<: *b\n  :keep: 2\n", rule )
      expect( event_summary( outcome ) ).to eq( [['UNMIGRATED', 3, 'Removal of :project ↳ :gone not made']] )
      expect( outcome.events.first.reason ).to include( 'alias or merge' )
    end
  end

  describe '.rename_key' do
    let(:rule) { described_class.rename_key( 'R', [:cmock, :unity_helper], :unity_helper_path ) }

    it 'renames the key' do
      expect( migrated_text( migrate_yaml( ":cmock:\n  :unity_helper: h.h\n", rule ) ) ).to eq( ":cmock:\n  :unity_helper_path: h.h\n" )
    end

    it 'reports both names present as unmigrated' do
      outcome = migrate_yaml( ":cmock:\n  :unity_helper: h.h\n  :unity_helper_path: i.h\n", rule )
      expect( outcome.events.first.label ).to eq( 'UNMIGRATED' )
      expect( outcome.events.first.action ).to start_with( 'Merge ' )
    end
  end

  describe '.move' do
    let(:rule) { described_class.move( 'R', [:graceful_fail], [:test_build, :graceful_fail] ) }

    it 'moves the key' do
      outcome = migrate_yaml( ":graceful_fail: TRUE\n", rule )
      expect( outcome.document.data ).to eq( { test_build: { graceful_fail: true } } )
    end

    it 'reports an occupied destination as unmigrated' do
      outcome = migrate_yaml( ":graceful_fail: TRUE\n:test_build:\n  :graceful_fail: FALSE\n", rule )
      expect( outcome.events.first.label ).to eq( 'UNMIGRATED' )
    end
  end

  describe '.map_value' do
    let(:rule) { described_class.map_value( 'R', [:project, :pre], { true => :all, false => :none }, reason: 'r' ) }

    it 'rewrites a mapped value and leaves others' do
      expect( migrated_text( migrate_yaml( ":project:\n  :pre: FALSE\n", rule ) ) ).to eq( ":project:\n  :pre: :none\n" )
      expect( migrate_yaml( ":project:\n  :pre: :tests\n", rule ).events ).to eq( [] )
    end
  end
end
