# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_defines'

describe Migration::V1_0_0::Defines do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  context ':test_preprocess' do
    it 'becomes :preprocess listing the :test symbols too, since it replaces them now' do
      yaml = ":defines:\n  :test:\n    - TEST\n  :test_preprocess:\n    - PRE\n"
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( ":defines:\n  :test:\n    - TEST\n  :preprocess:\n    - TEST\n    - PRE\n" )
      expect( event_summary( outcome ) ).to eq( [['RESTRUCTURED', 4, ':defines ↳ :test_preprocess ➡️ :defines ↳ :preprocess']] )
    end

    it 'is renamed when there are no :test symbols' do
      outcome = migrate_yaml( ":defines:\n  :test_preprocess:   # pre\n    - PRE\n", rules )
      expect( migrated_text( outcome ) ).to eq( ":defines:\n  :preprocess:   # pre\n    - PRE\n" )
      expect( outcome.events.first.label ).to eq( 'RENAMED' )
    end

    it 'goes when empty, so preprocessing keeps using the :test symbols' do
      outcome = migrate_yaml( ":defines:\n  :test:\n    - TEST\n  :test_preprocess: []\n", rules )
      expect( migrated_text( outcome ) ).to eq( ":defines:\n  :test:\n    - TEST\n" )
    end

    it 'is left when :preprocess exists' do
      yaml = ":defines:\n  :preprocess:\n    - A\n  :test_preprocess:\n    - PRE\n"
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( outcome.events.first.label ).to eq( 'UNMIGRATED' )
    end
  end

  it 'removes :release_preprocess' do
    outcome = migrate_yaml( ":defines:\n  :release: []\n  :release_preprocess:\n    - X\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":defines:\n  :release: []\n" )
  end

  context 'per-test symbol lists' do
    let(:yaml) { ":defines:\n  :test:\n    - TEST\n  :test_comms:   # serial\n    - TEST\n    - SERIAL\n  :release: []\n" }

    it 'become matchers that keep 0.31\'s result by default when interactive' do
      outcome = migrate_yaml( yaml, rules, answers: { 'defines.per_test' => 'exact' } )
      expect( migrated_text( outcome ) ).to eq(
        ":defines:\n  :test:\n    :/^(?!(.*\\/)?(?:test_comms)\\.c$)/:\n      - TEST\n    :/(^|\\/)test_comms\\.c$/:\n" \
        "      - TEST\n      - SERIAL\n  :release: []\n"
      )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DECIDED', 'DECIDED'] )
      expect( outcome.events.last.dropped ).to eq( [[4, '# serial']] )
    end

    it 'become accumulating matchers when chosen' do
      outcome = migrate_yaml( yaml, rules, answers: { 'defines.per_test' => 'accumulate' } )
      expect( migrated_text( outcome ) ).to include( "  :test:\n    :*:\n      - TEST\n    :/(^|\\/)test_comms\\.c$/:\n" )
    end

    it 'take the place of the first list when there is no :test list' do
      outcome = migrate_yaml( ":defines:\n  :test_a:\n    - A\n  :test_b:\n    - B\n", rules, answers: { 'defines.per_test' => 'exact' } )
      expect( migrated_text( outcome ) ).to eq( ":defines:\n  :test:\n    :/(^|\\/)test_a\\.c$/:\n      - A\n    :/(^|\\/)test_b\\.c$/:\n      - B\n" )
    end

    it 'are warnings, ignored by Ceedling now, when left' do
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 4, 'Per-test symbols :defines ↳ :test_comms left as is']] )
      expect( outcome.events.first.label ).to eq( 'WARNING' )
    end

    it 'use the configured test file prefix and source extension' do
      yaml = ":project:\n  :test_file_prefix: Test\n:extension:\n  :source: .cpp\n:defines:\n  :TestComms:\n    - A\n  :other: []\n"
      outcome = migrate_yaml( yaml, rules, answers: { 'defines.per_test' => 'exact' } )
      expect( migrated_text( outcome ) ).to include( ":/(^|\\/)TestComms\\.cpp$/:" )
      expect( migrated_text( outcome ) ).to include( "  :other: []\n" )
    end
  end

  it 'notes the new test file symbol of :use_test_definition' do
    outcome = migrate_yaml( ":defines:\n  :use_test_definition: TRUE\n", rules )
    expect( outcome.events.first.action ).to include( '_TEST_FOO_' )
    expect( migrate_yaml( ":defines:\n  :use_test_definition: FALSE\n", rules ).events ).to be_empty
  end

  it 'warns of matchers under :release' do
    outcome = migrate_yaml( ":defines:\n  :release:\n    :main:\n      - A\n", rules )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 2, 'Test filename matchers under :defines ↳ :release']] )
  end

  it 'keeps anchors and the aliases it does not rewrite' do
    yaml = ":common: &common\n  - A\n:defines:\n  :test: *common\n  :test_preprocess:\n    - A\n    - B\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":common: &common\n  - A\n:defines:\n  :test: *common\n  :preprocess:\n    - A\n    - B\n" )
  end

  it 'reports a per-test list that arrives through a merge as unmigrated' do
    yaml = ":base: &base\n  :test_a:\n    - A\n:defines:\n  <<: *base\n  :test:\n    - T\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( yaml )
    expect( event_summary( outcome ) ).to eq( [['UNMIGRATED', 4, 'Per-test symbols :defines ↳ :test_a left as is']] )
  end

  it 'leaves current :defines alone' do
    yaml = ":defines:\n  :test:\n    :*:\n      - A\n  :preprocess:\n    - B\n  :release:\n    - C\n"
    expect( migrate_yaml( yaml, rules ).events ).to be_empty
  end

  it 'migrates the :defines of a 0.31 project template' do
    yaml = <<~YAML
      :defines:
        # in order to add common defines:
        :common: &common_defines []
        :test:
          - *common_defines
          - TEST
        :test_preprocess:
          - *common_defines
          - TEST
        :release_preprocess: []
        :test_uart:
          - TEST
          - UART_LOOPBACK
    YAML
    outcome = migrate_yaml( yaml, rules, answers: { 'defines.per_test' => 'accumulate' } )
    expect( migrated_text( outcome ) ).to eq( <<~YAML )
      :defines:
        # in order to add common defines:
        :common: &common_defines []
        :test:
          :*:
            - []
            - TEST
          :/(^|\\/)test_uart\\.c$/:
            - TEST
            - UART_LOOPBACK
    YAML
    expect( outcome.events.map( &:rule ) ).to eq( ['D1', 'D2', 'D3', 'D3'] )
  end
end

describe Migration::V1_0_0::TestMatchers do
  # As ConfigMatchinator reads a /regex/ matcher key
  def matches?(key, filepath)
    return Regexp.new( key.to_s[1..-2] ).match?( filepath )
  end

  it 'matches only the named test files, in any directory' do
    key = described_class.only( 'test_comms', '\\.c' )
    expect( matches?( key, 'test/test_comms.c' ) ).to be true
    expect( matches?( key, 'test_comms.c' ) ).to be true
    expect( matches?( key, 'test/mytest_comms.c' ) ).to be false
    expect( matches?( key, 'test/test_comms_extra.c' ) ).to be false
  end

  it 'matches every test file but the named ones' do
    key = described_class.except( ['test_comms', 'test_.+_model'], '\\.c' )
    expect( matches?( key, 'test/test_comms.c' ) ).to be false
    expect( matches?( key, 'test/sub/test_uart_model.c' ) ).to be false
    expect( matches?( key, 'test/test_uart.c' ) ).to be true
  end
end
