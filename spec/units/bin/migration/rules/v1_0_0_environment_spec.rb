# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_environment'

describe Migration::V1_0_0::Environment do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  context 'lists' do
    let(:yaml) { ":environment:\n  - :cflags:\n      - -Wall\n      - \" -O2\"\n  - :path:\n      - tools/bin\n      - \"\#{ENV['PATH']}\"\n" }

    it 'are joined as 0.31 joined them when chosen, leaving :path alone' do
      outcome = migrate_yaml( yaml, rules, answers: { 'environment.join' => true } )
      expect( migrated_text( outcome ) ).to eq( ":environment:\n  - :cflags: -Wall -O2\n  - :path:\n      - tools/bin\n      - \"\#{ENV['PATH']}\"\n" )
      expect( event_summary( outcome ) ).to eq( [['DECIDED', 2, ":environment ↳ [0]  {:cflags: [-Wall, ' -O2']} ➡️ {:cflags: -Wall -O2}"]] )
    end

    it 'are a notice by default' do
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DEFAULTED'] )
      expect( outcome.events.first.action ).to include( 'CFLAGS' )
    end
  end

  it 'warns of names repeated in another case' do
    outcome = migrate_yaml( ":environment:\n  - :cc: gcc\n  - :CC: clang\n", rules )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 3, 'CC is set 2 times']] )
  end

  it 'removes the copied 0.31 :rake_columns default' do
    outcome = migrate_yaml( ":environment:\n  - :rake_columns: '120'\n  - :cc: gcc\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":environment:\n  - :cc: gcc\n" )

    # The section goes too (a blank line left at the end of the file is the edit layer's)
    outcome = migrate_yaml( ":project:\n  :build_root: build\n\n:environment:\n  - :rake_columns: '120'\n", rules )
    expect( migrated_text( outcome ).rstrip ).to eq( ":project:\n  :build_root: build" )

    outcome = migrate_yaml( ":project:\n  :build_root: build\n:environment:\n  - :rake_columns: '120'\n  - :rake_columns: '120'\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
  end

  it 'leaves single values and other columns alone' do
    expect( migrate_yaml( ":environment:\n  - :rake_columns: '200'\n  - :cc: gcc\n", rules ).events ).to be_empty
  end

  it 'migrates the :environment of a 0.31 project' do
    yaml = ":environment:\n  # tools\n  - :rake_columns: '120'\n  - :path:\n      - tools/bin\n      - \"\#{ENV['PATH']}\"\n  - :cflags:\n      - '-Wall '\n      - '-O2'\n"
    outcome = migrate_yaml( yaml, rules, answers: { 'environment.join' => true } )
    expect( migrated_text( outcome ) ).to eq( ":environment:\n  - :path:\n      - tools/bin\n      - \"\#{ENV['PATH']}\"\n  - :cflags: -Wall -O2\n" )
    expect( outcome.events.map( &:rule ) ).to eq( ['E1', 'E3'] )
  end
end
