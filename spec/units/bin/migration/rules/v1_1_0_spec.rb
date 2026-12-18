# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_1_0'

describe Migration::V1_1_0 do
  include MigrationHelper

  it 'removes :use_deep_preprocessor with its comment' do
    yaml = ":project:\n  # workaround\n  :use_deep_preprocessor: :mocks\n  :build_root: build\n"
    outcome = migrate_yaml( yaml, described_class::S11_1, era: '1.0' )
    expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
    expect( event_summary( outcome ) ).to eq( [['REMOVED', 3, ':project ↳ :use_deep_preprocessor']] )
    expect( outcome.events.first.dropped ).to eq( [[2, '# workaround']] )
  end

  it 'renames the release command hooks in place' do
    yaml = ":command_hooks:\n  :pre_release:   # before\n    :executable: echo\n  :post_release:\n    :executable: echo\n"
    outcome = migrate_yaml( yaml, described_class::S11_2, era: '1.0' )
    expect( migrated_text( outcome ) ).to eq( ":command_hooks:\n  :pre_release_build:   # before\n    :executable: echo\n  :post_release_build:\n    :executable: echo\n" )
    expect( outcome.events.map( &:display_label ) ).to eq( ['RENAMED', 'RENAMED'] )
  end

  context ':gcov ↳ :untested_sources' do
    let(:rule) { described_class::S11_3 }

    it 'rewrites :warn and booleans as accepted options' do
      expect( migrated_text( migrate_yaml( ":gcov:\n  :untested_sources: :warn  # docs said so\n", rule ) ) ).to eq( ":gcov:\n  :untested_sources: :list  # docs said so\n" )
      expect( migrated_text( migrate_yaml( ":gcov:\n  :untested_sources: TRUE\n", rule ) ) ).to eq( ":gcov:\n  :untested_sources: :list\n" )
      expect( migrated_text( migrate_yaml( ":gcov:\n  :untested_sources: FALSE\n", rule ) ) ).to eq( ":gcov:\n  :untested_sources: :ignore\n" )
      expect( migrated_text( migrate_yaml( ":gcov:\n  :untested_sources: compile\n", rule ) ) ).to eq( ":gcov:\n  :untested_sources: :compile\n" )
    end

    it 'leaves accepted options alone and warns of unknown ones' do
      expect( migrate_yaml( ":gcov:\n  :untested_sources: :list\n", rule ).events ).to be_empty
      outcome = migrate_yaml( ":gcov:\n  :untested_sources: :maybe\n", rule )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 2, ':gcov ↳ :untested_sources :maybe left as is']] )
      expect( outcome.events.first.action ).to include( ':compile' )
    end

    it 'reports a value arriving through a merge as unmigrated' do
      yaml = "base: &base\n  :untested_sources: :warn\n:gcov:\n  <<: *base\n"
      expect( event_summary( migrate_yaml( yaml, rule ) ).map( &:first ) ).to eq( ['UNMIGRATED'] )
    end
  end

  context 'inline Ruby in a 1.0 file' do
    let(:yaml) { ":paths:\n  :source:\n    - \"\#{ENV['SRC']}/src\"\n    - lib\n" }

    it 'is noted for each string, with the flag to use' do
      outcome = migrate_yaml( yaml, described_class::S11_4, era: '1.0' )
      expect( event_summary( outcome ) ).to eq( [['NOTICE', 3, ':paths ↳ :source ↳ [0] uses inline Ruby (`#{…}`)']] )
      expect( outcome.events.first.action ).to include( '--ruby-replacement' )
      expect( migrated_text( outcome ) ).to eq( yaml )
    end

    it 'is left to the 1.0.0 step for older files' do
      expect( migrate_yaml( yaml, described_class::S11_4, era: '0.31' ).events ).to be_empty
    end
  end

  it 'warns of the retired include preprocessor tools' do
    yaml = ":tools:\n  :test_shallow_includes_preprocessor:\n    :executable: gcc\n"
    outcome = migrate_yaml( yaml, described_class::S11_5 )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 2, ':tools ↳ :test_shallow_includes_preprocessor is never used']] )
    expect( outcome.events.first.action ).to include( ':test_bare_includes_preprocessor' )
  end

  context 'gcovr thresholds of 0' do
    let(:rule) { described_class::S11_6 }

    it 'removes each, keeping other settings' do
      yaml = ":gcov:\n  :gcovr:\n    :fail_under_line: 0\n    :fail_under_branch: 80\n"
      outcome = migrate_yaml( yaml, rule )
      expect( migrated_text( outcome ) ).to eq( ":gcov:\n  :gcovr:\n    :fail_under_branch: 80\n" )
    end

    it 'removes the section they leave empty' do
      yaml = ":gcov:\n  :reports:\n    - HtmlBasic\n  :gcovr:\n    :fail_under_line: 0\n    :fail_under_branch: 0\n"
      outcome = migrate_yaml( yaml, rule )
      expect( migrated_text( outcome ) ).to eq( ":gcov:\n  :reports:\n    - HtmlBasic\n" )
      expect( event_summary( outcome ) ).to eq( [['REMOVED', 4, ':gcov ↳ :gcovr']] )
    end
  end

  it 'migrates a realistic 1.0 file end to end, and changes nothing the second time' do
    yaml = <<~YAML
      ---
      :project:
        :build_root: build
        :use_deep_preprocessor: :none   # 1.0.1 workaround

      :plugins:
        :enabled:
          - command_hooks
          - gcov

      :command_hooks:
        :post_release:
          :executable: notify
          :arguments:
            - "\#{ENV['WHO']}"

      :gcov:
        :untested_sources: :warn
        :gcovr:
          :fail_under_line: 0
      ...
    YAML
    outcome = migrate_yaml( yaml, described_class::RULES, era: '1.0' )
    expect( migrated_text( outcome ) ).to eq( <<~YAML )
      ---
      :project:
        :build_root: build

      :plugins:
        :enabled:
          - command_hooks
          - gcov

      :command_hooks:
        :post_release_build:
          :executable: notify
          :arguments:
            - "\#{ENV['WHO']}"

      :gcov:
        :untested_sources: :list
      ...
    YAML
    expect( outcome.events.map( &:rule ) ).to eq( ['S11-1', 'S11-2.post_release', 'S11-3', 'S11-4', 'S11-6'] )
    expect( migrate_yaml( migrated_text( outcome ), described_class::RULES - [described_class::S11_4], era: '1.0' ).events ).to be_empty
  end
end
