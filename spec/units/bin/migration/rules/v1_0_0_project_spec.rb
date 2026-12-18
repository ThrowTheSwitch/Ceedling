# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_project'

describe Migration::V1_0_0::Project do
  include MigrationHelper

  # The CException question applies to any 0.31 file, so it is exercised on its own
  let(:rules) { described_class::RULES - [described_class::P7] }

  it 'rewrites a boolean :use_test_preprocessor as :all or :none' do
    outcome = migrate_yaml( ":project:\n  :use_test_preprocessor: TRUE   # keep me\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :use_test_preprocessor: :all   # keep me\n" )
    expect( event_summary( outcome ) ).to eq( [['REWRITTEN', 2, ':project ↳ :use_test_preprocessor  TRUE ➡️ :all']] )

    outcome = migrate_yaml( ":project:\n  :use_test_preprocessor: FALSE\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :use_test_preprocessor: :none\n" )
  end

  it 'leaves a current :use_test_preprocessor value alone' do
    outcome = migrate_yaml( ":project:\n  :use_test_preprocessor: :mocks\n", rules )
    expect( outcome.events ).to be_empty
  end

  it 'removes the deep dependency keys with their comments and reports the comments' do
    yaml = ":project:\n  # deep\n  :use_deep_dependencies: TRUE\n  :generate_deep_dependencies: TRUE\n  :build_root: build\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
    expect( outcome.events.map( &:display_label ) ).to eq( ['REMOVED', 'REMOVED'] )
    expect( outcome.events.first.dropped ).to eq( [[2, '# deep']] )
  end

  it 'moves top-level :graceful_fail and :default_tasks into their sections' do
    yaml = ":project:\n  :build_root: build\n\n:graceful_fail: TRUE\n:default_tasks:\n  - test:all\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n  :default_tasks:\n    - test:all\n\n:test_build:\n  :graceful_fail: TRUE\n" )
    expect( outcome.events.map( &:target_path ) ).to eq( [[:test_build, :graceful_fail], [:project, :default_tasks]] )
  end

  it 'reports both keys present instead of moving over an existing one' do
    outcome = migrate_yaml( ":graceful_fail: TRUE\n:test_build:\n  :graceful_fail: FALSE\n", rules )
    expect( event_summary( outcome ).first.first ).to eq( 'UNMIGRATED' )
    expect( outcome.events.first.action ).to include( ':test_build ↳ :graceful_fail' )
  end

  context ':options_paths' do
    let(:yaml) { ":project:\n  :options_paths:\n    - options\n" }

    it 'is left, as an action item, when nobody answers' do
      outcome = migrate_yaml( yaml, rules )
      expect( outcome.events.first.display_label ).to eq( 'DEFAULTED' )
      expect( outcome.events.first.action ).to include( ':mixins ↳ :load_paths' )
      expect( migrated_text( outcome ) ).to eq( yaml )
    end

    it 'moves to :mixins ↳ :load_paths when chosen' do
      outcome = migrate_yaml( yaml, rules, answers: { 'project.options_paths' => 'move' } )
      expect( migrated_text( outcome ) ).to eq( "\n:mixins:\n  :load_paths:\n    - options\n" )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DECIDED', 'DECIDED'] )
    end

    it 'is left unmigrated, without a question, when :mixins ↳ :load_paths already exists' do
      both = "#{yaml}:mixins:\n  :load_paths:\n    - mixins\n"
      outcome = migrate_yaml( both, rules, answers: { 'project.options_paths' => 'move' } )
      expect( migrated_text( outcome ) ).to eq( both )
      expect( event_summary( outcome ) ).to eq( [['UNMIGRATED', 2, ':project ↳ :options_paths left as is']] )
      expect( outcome.events.first.action ).to include( 'by hand' )
    end
  end

  context ':use_exceptions in a 0.31 file' do
    let(:rules) { described_class::P7 }

    it 'is pinned TRUE when chosen' do
      outcome = migrate_yaml( ":project:\n  :build_root: build\n", rules, answers: { 'project.use_exceptions' => true } )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n  :use_exceptions: TRUE\n" )
    end

    it 'is a notice by default' do
      outcome = migrate_yaml( ":project:\n  :build_root: build\n", rules )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 1, 'CException is no longer enabled by default']] )
    end

    it 'is not asked about for a later file or when CMock enables it' do
      expect( migrate_yaml( ":project:\n  :build_root: build\n", rules, era: '1.0' ).events ).to be_empty
      expect( migrate_yaml( ":project:\n  :a: 1\n:cmock:\n  :plugins:\n    - :cexception\n", rules ).events ).to be_empty
    end

    it 'is not asked about in a file without :project, such as a mixin' do
      expect( migrate_yaml( ":defines:\n  :test:\n    - A\n", rules ).events ).to be_empty
    end
  end
end
