# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_2_3'

describe Migration::V1_2_3 do
  include MigrationHelper

  context 'tool arguments splitting a quoted string' do
    let(:rule) { described_class::SM_1 }
    let(:yaml) do
      ":tools:\n  :test_compiler:\n    :executable: gcc\n    :arguments:\n      - -DMSG=\"hello   # greeting\n      - world\"\n      - -c \"${1}\"\n"
    end

    it 'are joined when chosen' do
      outcome = migrate_yaml( yaml, rule, answers: { 'tools.split_quotes' => true } )
      expect( migrated_text( outcome ) ).to eq( ":tools:\n  :test_compiler:\n    :executable: gcc\n    :arguments:\n      - -DMSG=\"hello world\"   # greeting\n      - -c \"${1}\"\n" )
      expect( outcome.events.map( &:label ) ).to eq( ['REWRITTEN', 'REMOVED'] )
    end

    it 'are joined across several entries, in command hooks too' do
      yaml = ":command_hooks:\n  :pre_build:\n    :executable: echo\n    :arguments:\n      - \"'a\"\n      - b\n      - \"c'\"\n"
      outcome = migrate_yaml( yaml, rule, answers: { 'tools.split_quotes' => true } )
      expect( migrated_text( outcome ) ).to eq( ":command_hooks:\n  :pre_build:\n    :executable: echo\n    :arguments:\n      - \"'a b c'\"\n" )
    end

    it 'are warnings when left, as by default' do
      outcome = migrate_yaml( yaml, rule )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 5, ':tools ↳ :test_compiler ↳ :arguments ↳ [0] opens a quote entry [1] closes']] )
      expect( outcome.events.first.label ).to eq( 'WARNING' )
      expect( migrated_text( outcome ) ).to eq( yaml )
    end

    it 'warns of a quote no entry closes, without asking' do
      outcome = migrate_yaml( ":tools_test_linker:\n  :arguments:\n    - -o \"out\n    - -lm\n", rule, answers: {} )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 3, ':tools_test_linker ↳ :arguments ↳ [0] opens a quote no entry closes']] )
    end

    it 'leave balanced arguments alone' do
      expect( migrate_yaml( ":tools:\n  :x:\n    :arguments:\n      - -DMSG=\"a b\"\n      - \"${1}\"\n", rule ).events ).to be_empty
    end
  end

  context 'the gcov report root' do
    let(:rule) { described_class::SM_2 }
    let(:gcov) { ":plugins:\n  :enabled:\n    - gcov\n" }

    it 'is noted with an action when set explicitly' do
      outcome = migrate_yaml( "#{gcov}:gcov:\n  :gcovr:\n    :report_root: \".\"\n", rule )
      expect( event_summary( outcome ) ).to eq( [['NOTICE', 6, ':gcov ↳ :gcovr ↳ :report_root . must hold every source directory']] )
      expect( outcome.events.first.action ).to include( 'Remove' )
    end

    it 'notes sources outside the project when left to Ceedling' do
      outcome = migrate_yaml( "#{gcov}:paths:\n  :source:\n    - src/**\n    - ../shared/src/**\n", rule )
      expect( event_summary( outcome ) ).to eq( [['NOTICE', 7, 'gcov reports now include sources outside the project']] )
      expect( outcome.events.first.action ).to be_nil
    end

    it 'says nothing without gcov or with :auto' do
      expect( migrate_yaml( ":gcov:\n  :gcovr:\n    :report_root: .\n", rule ).events ).to be_empty
      expect( migrate_yaml( "#{gcov}:gcov:\n  :gcovr:\n    :report_root: :auto\n", rule ).events ).to be_empty
    end
  end
end
