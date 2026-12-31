# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/version_detector'

describe Migration::VersionDetector do
  include MigrationHelper

  def detect(yaml, from: nil)
    doc = migration_document( yaml )
    return described_class.detect( doc.data, doc.source.text, from: from )
  end

  it 'maps version strings to eras' do
    expect( described_class.era_of( '0.31.1' ) ).to eq( '0.31' )
    expect( described_class.era_of( '0.28' ) ).to eq( '0.31' )
    expect( described_class.era_of( '1.0.1' ) ).to eq( '1.0' )
    expect( described_class.era_of( ' 1.2.0-rc1' ) ).to eq( '1.2' )
    expect( described_class.era_of( '1.3.0' ) ).to be_nil
    expect( described_class.era_of( '?' ) ).to be_nil
    expect( described_class.era_of( nil ) ).to be_nil
  end

  it 'finds 0.31 from its old configuration, listing the evidence' do
    era = detect( <<~YAML )
      :project:
        :use_test_preprocessor: TRUE
        :use_deep_dependencies: TRUE
      :import:
        - a.yml
      :plugins:
        :enabled:
          - stdout_pretty_tests_report
      :tools:
        :pre_test:
          :executable: echo
    YAML
    expect( era.era ).to eq( '0.31' )
    expect( era.source ).to eq( :fingerprints )
    expect( era.evidence ).to include( ':project ↳ :use_deep_dependencies', ':import at the top level', 'plugin stdout_pretty_tests_report',
                                       ':tools ↳ :pre_* / :post_* hooks', ':project ↳ :use_test_preprocessor as TRUE/FALSE' )
  end

  it 'finds 0.31 from text fingerprints in tool arguments' do
    expect( detect( ":tools:\n  :test_compiler:\n    :arguments:\n      - -D$: COLLECTION_DEFINES_TEST_AND_VENDOR\n" ).era ).to eq( '0.31' )
  end

  it 'finds 1.0 from its markers' do
    era = detect( ":project:\n  :use_deep_preprocessor: :mocks\n:gcov:\n  :untested_sources: :warn\n" )
    expect( era.era ).to eq( '1.0' )
    expect( era.evidence.length ).to eq( 2 )
  end

  it 'lets the oldest era win when markers are mixed' do
    expect( detect( ":project:\n  :use_deep_preprocessor: :mocks\n  :options_paths: [x]\n" ).era ).to eq( '0.31' )
  end

  it 'falls back to :ceedling_version only without fingerprints' do
    era = detect( ":project:\n  :ceedling_version: '1.1.0'\n" )
    expect( [era.era, era.source, era.hint] ).to eq( ['1.1', :hint, '1.1'] )
  end

  it 'notes a :ceedling_version that disagrees with the fingerprints' do
    era = detect( ":project:\n  :ceedling_version: 1.2.0\n  :options_paths: [x]\n" )
    expect( era.era ).to eq( '0.31' )
    expect( era.hint_disagrees? ).to be( true )
  end

  it 'is unknown with no evidence at all' do
    era = detect( ":project:\n  :build_root: build\n" )
    expect( [era.era, era.source] ).to eq( [nil, :none] )
    expect( era.hint_disagrees? ).to be( false )
  end

  it 'takes --from over everything' do
    expect( detect( ":project:\n  :options_paths: [x]\n", from: '1.1' ).to_h ).to include( era: '1.1', source: :from )
  end

  it 'tolerates sections that are not mappings' do
    expect( detect( ":project: ~\n:plugins: [a]\n:tools: x\n:gcov: 3\n" ).era ).to be_nil
  end
end
