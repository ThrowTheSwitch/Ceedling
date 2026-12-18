# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/final'

describe Migration::Final do
  include MigrationHelper

  describe Migration::Final::CeedlingVersion do
    let( :rule ) { described_class }

    it 'sets a present :ceedling_version to the release' do
      outcome = migrate_yaml( ":project:\n  :ceedling_version: '0.31.1'  # pinned\n", rule, release_version: '1.2.3' )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :ceedling_version: 1.2.3  # pinned\n" )
      expect( event_summary( outcome ) ).to eq( [['REWRITTEN', 2, ":project ↳ :ceedling_version  0.31.1 ➡️ 1.2.3"]] )
    end

    it 'leaves it alone, with a notice, for a build with no release version' do
      outcome = migrate_yaml( ":project:\n  :ceedling_version: '?'\n", rule )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :ceedling_version: '?'\n" )
      expect( event_summary( outcome ).first.first ).to eq( 'NOTICE' )
    end

    it 'never adds one, and leaves a matching one alone' do
      expect( migrate_yaml( ":project:\n  :build_root: b\n", rule, release_version: '1.2.3' ).events ).to be_empty
      expect( migrate_yaml( ":project:\n  :ceedling_version: 1.2.3\n", rule, release_version: '1.2.3' ).events ).to be_empty
    end
  end

  describe Migration::Final::Provenance do
    let( :rule ) { described_class }
    let( :header ) { '# Migrated by Ceedling 1.2.3 from project.yml on 2026-12-17 (ceedling migrate, beta)' }

    it 'goes first in a file without a heading' do
      outcome = migrate_yaml( ":project:\n  :a: 1\n", rule )
      expect( migrated_text( outcome ) ).to eq( "#{header}\n:project:\n  :a: 1\n" )
      expect( event_summary( outcome ) ).to eq( [['ADDED', nil, 'Provenance header comment']] )
    end

    it 'follows a leading comment block and document marker' do
      outcome = migrate_yaml( "# My project\n---\n\n:project:\n", rule )
      expect( migrated_text( outcome ) ).to eq( "# My project\n---\n#{header}\n\n:project:\n" )
    end

    it 'replaces the header an earlier migration added, so headers never stack' do
      earlier = '# Migrated by Ceedling 1.0.0 from old.yml on 2024-01-02 (ceedling migrate, beta)'
      outcome = migrate_yaml( "---\n#{earlier}\n:project:\n", rule )
      expect( migrated_text( outcome ) ).to eq( "---\n#{header}\n:project:\n" )
      expect( event_summary( outcome ) ).to eq( [['ADDED', nil, 'Provenance header comment updated']] )
    end

    it 'leaves a header that already names this migration alone' do
      outcome = migrate_yaml( "#{header}\n:project:\n", rule )
      expect( migrated_text( outcome ) ).to eq( "#{header}\n:project:\n" )
      expect( outcome.events ).to be_empty
    end
  end
end
