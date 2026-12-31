# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_paths'

describe Migration::V1_0_0::Paths do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  context ':source directories as header search paths' do
    let(:yaml) { ":paths:\n  :source:\n    - src/**\n    - lib\n  :include:\n    - lib\n" }

    it 'adds them to :include when chosen' do
      outcome = migrate_yaml( yaml, rules, answers: { 'paths.include' => true } )
      expect( migrated_text( outcome ) ).to eq( ":paths:\n  :source:\n    - src/**\n    - lib\n  :include:\n    - lib\n    - src/**\n" )
      expect( event_summary( outcome ) ).to eq( [['DECIDED', 5, ':paths ↳ :include  [lib] ➡️ [lib, src/**]']] )
    end

    it 'creates :include after :source when there is none' do
      yaml = ":paths:\n  :source:\n    - src   # code\n  :test:\n    - test\n"
      outcome = migrate_yaml( yaml, rules, answers: { 'paths.include' => true } )
      expect( migrated_text( outcome ) ).to eq( ":paths:\n  :source:\n    - src   # code\n  :include:\n    - src\n  :test:\n    - test\n" )
    end

    it 'is a notice with an action by default' do
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 2, 'Headers in :paths ↳ :source are not found by test builds']] )
      expect( outcome.events.first.action ).to include( ':paths ↳ :include' )
    end

    it 'is not asked about when :include already lists them' do
      expect( migrate_yaml( ":paths:\n  :source:\n    - src\n  :include:\n    - src\n", rules ).events ).to be_empty
    end
  end

  it 'removes :bullseye_toolchain_include, with an action only when it listed something' do
    outcome = migrate_yaml( ":paths:\n  :test:\n    - test\n  :bullseye_toolchain_include: []\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":paths:\n  :test:\n    - test\n" )
    expect( outcome.events.first.action ).to be_nil

    outcome = migrate_yaml( ":paths:\n  :test:\n    - test\n  :bullseye_toolchain_include:\n    - bullseye/include\n", rules )
    expect( outcome.events.first.action ).to include( ':test_toolchain_include' )
  end

  it 'migrates the :paths of a 0.31 project template' do
    yaml = ":paths:\n  :test:\n    - +:test/**\n    - -:test/support\n  :source:\n    - src/**\n  :support:\n    - test/support\n  :libraries: []\n"
    outcome = migrate_yaml( yaml, rules, answers: { 'paths.include' => true } )
    expect( migrated_text( outcome ) ).to eq(
      ":paths:\n  :test:\n    - +:test/**\n    - -:test/support\n  :source:\n    - src/**\n  :include:\n    - src/**\n  :support:\n    - test/support\n  :libraries: []\n"
    )
  end
end
