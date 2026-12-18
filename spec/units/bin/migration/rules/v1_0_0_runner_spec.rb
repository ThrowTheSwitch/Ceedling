# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_runner'

describe Migration::V1_0_0::Runner do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  it 'renames :cmock ↳ :unity_helper, or removes it when FALSE' do
    outcome = migrate_yaml( ":cmock:\n  :unity_helper: test/support/helper.h   # custom asserts\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":cmock:\n  :unity_helper_path: test/support/helper.h   # custom asserts\n" )
    expect( event_summary( outcome ) ).to eq( [['RENAMED', 2, ':cmock ↳ :unity_helper ➡️ :unity_helper_path']] )

    outcome = migrate_yaml( ":cmock:\n  :mock_prefix: Mock\n  :unity_helper: FALSE\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":cmock:\n  :mock_prefix: Mock\n" )
  end

  context ':test_runner ↳ :use_param_tests' do
    let(:yaml) { ":unity:\n  :defines:\n    - UNITY_SUPPORT_TEST_CASES\n    - UNITY_INCLUDE_DOUBLE\n:test_runner:\n  :use_param_tests: TRUE\n" }

    it 'moves to :unity and keeps the support symbols by default' do
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq(
        ":unity:\n  :defines:\n    - UNITY_SUPPORT_TEST_CASES\n    - UNITY_INCLUDE_DOUBLE\n  :use_param_tests: TRUE\n"
      )
      expect( event_summary( outcome ) ).to eq( [['MOVED', 6, ':test_runner ↳ :use_param_tests ➡️ :unity ↳ :use_param_tests']] )
    end

    it 'removes the now redundant support symbols when chosen' do
      outcome = migrate_yaml( yaml, rules, answers: { 'unity.param_test_defines' => true } )
      expect( migrated_text( outcome ) ).to eq( ":unity:\n  :defines:\n    - UNITY_INCLUDE_DOUBLE\n  :use_param_tests: TRUE\n" )
    end

    it 'empties a list that held only support symbols' do
      yaml = ":defines:\n  :test:\n    - UNITY_SUPPORT_TEST_CASES\n    - UNITY_SUPPORT_VARIADIC_MACROS\n:test_runner:\n  :use_param_tests: TRUE\n"
      outcome = migrate_yaml( yaml, rules, answers: { 'unity.param_test_defines' => true } )
      expect( migrated_text( outcome ) ).to eq( ":defines:\n  :test: []\n\n:unity:\n  :use_param_tests: TRUE\n" )
    end

    it 'goes when :unity sets the same, and is a warning when :unity differs' do
      outcome = migrate_yaml( ":unity:\n  :use_param_tests: TRUE\n:test_runner:\n  :use_param_tests: TRUE\n  :cmdline_args: TRUE\n", rules )
      expect( migrated_text( outcome ) ).to eq( ":unity:\n  :use_param_tests: TRUE\n:test_runner:\n  :cmdline_args: TRUE\n" )

      outcome = migrate_yaml( ":unity:\n  :use_param_tests: FALSE\n:test_runner:\n  :use_param_tests: TRUE\n", rules )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 4, ':test_runner ↳ :use_param_tests differs from :unity ↳ :use_param_tests']] )
    end
  end

  it 'removes CMock runner options :test_runner repeats and warns of ones CMock overrides' do
    yaml = ":cmock:\n  :mock_prefix: mock_\n:test_runner:\n  :mock_prefix: Mock\n  :enforce_strict_ordering: TRUE\n  :mock_suffix: _fake\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":cmock:\n  :mock_prefix: mock_\n:test_runner:\n  :mock_prefix: Mock\n  :mock_suffix: _fake\n" )
    expect( outcome.events.map( &:label ) ).to eq( ['WARNING', 'WARNING', 'REMOVED'] )
  end

  it 'notes the per-test mock directories below :mock_path' do
    outcome = migrate_yaml( ":cmock:\n  :mock_path: build/mocks\n", rules )
    expect( event_summary( outcome ) ).to eq( [['NOTICE', 2, 'Each test\'s mocks are in a directory of its own below :cmock ↳ :mock_path now']] )
  end

  it 'removes :libraries settings Ceedling no longer reads' do
    yaml = ":libraries:\n  :test: []\n  :test_preprocess: []\n  :release_preprocess: []\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":libraries:\n  :test: []\n" )
    expect( outcome.events.map( &:rule ) ).to eq( ['L1.test_preprocess', 'L1.release_preprocess'] )
  end

  it 'notes release artifacts in the old out/c layout' do
    outcome = migrate_yaml( ":release_build:\n  :artifacts:\n    - build/release/out/c/main.o\n", rules )
    expect( outcome.events.first.action ).to include( ':release_build ↳ :artifacts' )
    expect( migrate_yaml( ":release_build:\n  :artifacts:\n    - build/release/out/main.o\n", rules ).events ).to be_empty
  end

  it 'migrates the runner sections of a 0.31 project' do
    yaml = <<~YAML
      :cmock:
        :mock_prefix: mock_
        :enforce_strict_ordering: TRUE
        :unity_helper: test/support/unity_helper.h
      :test_runner:
        :use_param_tests: TRUE
        :mock_prefix: mock_
      :libraries:
        :placement: :end
        :system: []
    YAML
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( <<~YAML )
      :cmock:
        :mock_prefix: mock_
        :enforce_strict_ordering: TRUE
        :unity_helper_path: test/support/unity_helper.h
      :libraries:
        :system: []

      :unity:
        :use_param_tests: TRUE
    YAML
  end
end
