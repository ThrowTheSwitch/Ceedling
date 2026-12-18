# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_project'
require 'migration/rules/v1_0_0_mixins'

describe Migration::V1_0_0::Mixins do
  include MigrationHelper

  let(:rules) { described_class::RULES }

  it 'converts an :import list to :mixins ↳ :enabled, in order, with a notice about imported files' do
    yaml = ":project:\n  :build_root: build\n\n# shared settings\n:import:\n  - config/common.yml   # first\n  - config/target.yml\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq(
      ":project:\n  :build_root: build\n\n# shared settings\n# [migrated from line 6] first\n:mixins:\n  :enabled:\n    - config/common.yml\n    - config/target.yml\n"
    )
    expect( event_summary( outcome ) ).to eq( [['NOTICE', 5, 'Imported files merge as mixins now'],
                                               ['RESTRUCTURED', 5, ':import ➡️ :mixins']] )
    expect( outcome.events.first.action ).to include( 'Migrate each imported file' )
  end

  it 'does not ask for the imported files to be migrated when --follow migrates them' do
    outcome = migrate_yaml( ":import:\n  - config/common.yml\n", rules, follow: true )
    expect( outcome.events.first.action ).to eq( 'Fold any :import inside one into :mixins ↳ :enabled here.' )
  end

  it 'converts an :import hash to its files, skipping names with none' do
    yaml = ":import:\n  :common: config/common.yml\n  :unused:\n  :target: config/target.yml\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":mixins:\n  :enabled:\n    - config/common.yml\n    - config/target.yml\n" )
    expect( outcome.events.last.rule ).to eq( 'M2' )
  end

  it 'adds :enabled to a :mixins section already there' do
    yaml = ":mixins:\n  :load_paths:\n    - mixins\n:import:\n  - a.yml\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":mixins:\n  :load_paths:\n    - mixins\n  :enabled:\n    - a.yml\n" )
    expect( outcome.events.map( &:display_label ) ).to eq( ['NOTICE', 'ADDED', 'REMOVED'] )
  end

  it 'reports :import unmigrated when :mixins ↳ :enabled exists' do
    yaml = ":mixins:\n  :enabled:\n    - b.yml\n:import:\n  - a.yml\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( yaml )
    expect( outcome.events.last.label ).to eq( 'UNMIGRATED' )
    expect( outcome.events.last.action ).to include( 'by hand' )
  end

  it 'removes an empty :import' do
    outcome = migrate_yaml( ":project:\n  :build_root: build\n:import: []\n", rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
    expect( event_summary( outcome ) ).to eq( [['REMOVED', 3, ':import']] )
  end

  it 'does nothing without :import' do
    expect( migrate_yaml( ":mixins:\n  :enabled:\n    - a.yml\n", rules ).events ).to be_empty
  end

  it 'follows the :options_paths move into :mixins' do
    yaml = ":project:\n  :options_paths:\n    - options\n:import:\n  - a.yml\n"
    rules = Migration::V1_0_0::Project::RULES + described_class::RULES
    outcome = migrate_yaml( yaml, rules, answers: { 'project.options_paths' => 'move' } )
    expect( migrated_text( outcome ) ).to eq( ":mixins:\n  :load_paths:\n    - options\n  :enabled:\n    - a.yml\n" )
  end

  it 'migrates the :import of a 0.31 project with its comments' do
    yaml = ":project:\n  :build_root: build\n\n:import:\n  # board settings\n  :board: config/board.yml\n  :debug:\n"
    outcome = migrate_yaml( yaml, rules )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n\n# [migrated from line 5] board settings\n:mixins:\n  :enabled:\n    - config/board.yml\n" )
  end
end
