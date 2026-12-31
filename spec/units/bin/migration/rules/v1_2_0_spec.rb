# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_2_0'

describe Migration::V1_2_0 do
  include MigrationHelper

  context '-P and --no-line-commands with test preprocessing' do
    let(:rule) { described_class::Build::S12_1 }
    let(:yaml) do
      ":project:\n  :use_test_preprocessor: :all\n:flags:\n  :test:\n    :preprocess:\n      - -P   # no markers\n      - -DFOO\n" \
        "    :compile:\n      :test_:\n        - -O2 --no-line-commands\n  :release:\n    :compile:\n      - -P\n"
    end

    it 'are removed when chosen, leaving release flags alone' do
      outcome = migrate_yaml( yaml, rule, answers: { 'flags.line_markers' => true } )
      expect( migrated_text( outcome ) ).to eq(
        ":project:\n  :use_test_preprocessor: :all\n:flags:\n  :test:\n    :preprocess:\n      - -DFOO\n" \
        "    :compile:\n      :test_:\n        - -O2\n  :release:\n    :compile:\n      - -P\n" )
      expect( event_summary( outcome ) ).to eq( [['DECIDED', 6, ':flags ↳ :test ↳ :preprocess ↳ [0]'],
                                                 ['DECIDED', 10, ":flags ↳ :test ↳ :compile ↳ :test_ ↳ [0]  -O2 --no-line-commands ➡️ -O2"]] )
      expect( outcome.events.first.dropped ).to eq( [[6, '# no markers']] )
    end

    it 'leave an empty list rather than none, so :compile flags do not take over' do
      outcome = migrate_yaml( ":project:\n  :use_test_preprocessor: :all\n:flags:\n  :test:\n    :preprocess:\n      - -P\n", rule,
                              answers: { 'flags.line_markers' => true } )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :use_test_preprocessor: :all\n:flags:\n  :test:\n    :preprocess: []\n" )
    end

    it 'are found in -Wp, lists and preprocessor tool arguments' do
      yaml = ":project:\n  :use_partials: TRUE\n:tools:\n  :test_file_full_preprocessor:\n    :arguments:\n      - -E\n      - -Wp,-P,-dD\n"
      outcome = migrate_yaml( yaml, rule, answers: { 'flags.line_markers' => true } )
      expect( migrated_text( outcome ) ).to end_with( "      - -E\n      - -Wp,-dD\n" )
    end

    it 'are warnings when left, as by default' do
      outcome = migrate_yaml( yaml, rule )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DEFAULTED', 'DEFAULTED'] )
      expect( outcome.events.map( &:label ) ).to eq( ['WARNING', 'WARNING'] )
      expect( migrated_text( outcome ) ).to eq( yaml )
    end

    it 'are harmless without test preprocessing' do
      expect( migrate_yaml( yaml.sub( ':all', ':none' ), rule ).events ).to be_empty
      expect( migrate_yaml( yaml.sub( "  :use_test_preprocessor: :all\n", "  :build_root: build\n" ), rule ).events ).to be_empty
    end
  end

  it 'warns of release preprocessing flags' do
    outcome = migrate_yaml( ":flags:\n  :release:\n    :preprocess:\n      - -DX\n", described_class::Build::S12_2 )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 3, ':flags ↳ :release ↳ :preprocess is never used']] )
  end

  context 'settings new in 1.2.0' do
    it 'are left to their defaults: never written in, never asked, noted only with --verbose' do
      # With a session, a question would have been asked and recorded as a decision
      outcome = migrate_yaml( ":project:\n  :build_root: build\n", described_class::Build::S12_3, answers: {} )
      expect( migrated_text( outcome ) ).to eq( ":project:\n  :build_root: build\n" )
      event = outcome.events.first
      expect( [event.label, event.decision, event.verbose, event.action] ).to eq( ['NOTICE', nil, true, nil] )
      expect( event.change ).to eq( ':cmock ↳ :mock_name_include_folder takes its default' )
      expect( event.reason ).to eq( 'a mock included through a folder is named by that folder' )
    end

    it 'are not noted when the setting exists or mocks are off' do
      rule = described_class::Build::S12_3
      expect( migrate_yaml( ":cmock:\n  :mock_name_include_folder: TRUE\n", rule ).events ).to be_empty
      expect( migrate_yaml( ":project:\n  :use_mocks: FALSE\n", rule ).events ).to be_empty
    end

    it 'are noted for enabled plugins only' do
      yaml = ":plugins:\n  :enabled:\n    - report_tests_ide_stdout\n    - report_tests_gtestlike_stdout\n    - cppcheck\n:cppcheck:\n  :reports:\n    - xml\n"
      rules = [described_class::Plugins::S12_4, described_class::Plugins::S12_5, described_class::Plugins::S12_11]
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( outcome.events.map { |event| [event.label, event.verbose, event.change] } ).to eq(
        [['NOTICE', true, ':report_tests_ide_stdout ↳ :format takes its default'],
         ['NOTICE', true, ':report_tests_gtestlike_stdout ↳ :ignored_as_skipped takes its default'],
         ['NOTICE', true, ':cppcheck ↳ :xml_report_version takes its default']] )
      expect( migrate_yaml( ":plugins:\n  :enabled:\n    - fff\n", rules ).events ).to be_empty
    end
  end

  context 'module_generator' do
    let(:yaml) { ":plugins:\n  :enabled:\n    - module_generator\n:module_generator:\n  :naming: :camel\n  :update_svn: TRUE\n" }

    it 'drops :update_svn and keeps :naming unless asked' do
      outcome = migrate_yaml( yaml, [described_class::Plugins::S12_6, described_class::Plugins::S12_7] )
      expect( migrated_text( outcome ) ).to eq( ":plugins:\n  :enabled:\n    - module_generator\n:module_generator:\n  :naming: :camel\n" )
      expect( event_summary( outcome ) ).to eq( [[ 'DEFAULTED', 5, ':module_generator ↳ :naming now takes effect'], ['REMOVED', 6, ':module_generator ↳ :update_svn']] )
    end

    it 'removes :naming to keep names as typed when chosen' do
      outcome = migrate_yaml( yaml, described_class::Plugins::S12_6, answers: { 'module_generator.naming' => true } )
      expect( migrated_text( outcome ) ).to eq( ":plugins:\n  :enabled:\n    - module_generator\n:module_generator:\n  :update_svn: TRUE\n" )
    end
  end

  context 'the build warnings log :filename' do
    let(:rule) { described_class::Plugins::S12_8 }

    it 'loses its extension' do
      outcome = migrate_yaml( ":report_build_warnings_log:\n  :filename: build_warnings.log\n", rule )
      expect( migrated_text( outcome ) ).to eq( ":report_build_warnings_log:\n  :filename: build_warnings\n" )
      expect( outcome.events.length ).to eq( 1 )
    end

    it 'notes a text log renamed by its extension' do
      outcome = migrate_yaml( ":report_build_warnings_log:\n  :filename: warnings.txt\n", rule )
      expect( outcome.events.map( &:label ) ).to eq( ['REWRITTEN', 'NOTICE'] )
      expect( outcome.events.last.change ).to eq( 'The text log is warnings.log, not warnings.txt' )
    end

    it 'leaves a base name alone' do
      expect( migrate_yaml( ":report_build_warnings_log:\n  :filename: warnings\n", rule ).events ).to be_empty
    end
  end

  context ':post_compile_execute arguments' do
    let(:rule) { described_class::Plugins::S12_9 }
    let(:yaml) { ":command_hooks:\n  :post_compile_execute:\n    - :executable: size\n      :arguments:\n        - \"${1}\"   # the object\n    - :executable: true\n" }

    it 'are renumbered when chosen' do
      outcome = migrate_yaml( yaml, rule, answers: { 'command_hooks.post_compile_execute' => true } )
      expect( migrated_text( outcome ) ).to eq( yaml.sub( '"${1}"', '${2}' ) )
    end

    it 'are noted when left' do
      outcome = migrate_yaml( yaml, rule )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 2, ':command_hooks ↳ :post_compile_execute ${1} left as is']] )
      expect( migrate_yaml( ":command_hooks:\n  :pre_compile_execute:\n    :executable: lint\n    :arguments: ['${1}']\n", rule ).events ).to be_empty
    end
  end

  it 'warns of malformed dependency environment entries and notes kept spaces' do
    yaml = ":dependencies:\n  :deps:\n    - :name: lib\n      :environment:\n        - CFLAGS+= -O2\n        - export PATH\n        - CC=gcc\n"
    outcome = migrate_yaml( yaml, described_class::Checks::S12_12 )
    expect( outcome.events.map { |event| [event.label, event.first_line] } ).to eq( [['NOTICE', 5], ['WARNING', 6]] )
  end

  it 'warns of sanitizer flags reaching valgrind: builds and notes suppression arguments' do
    yaml = ":plugins:\n  :enabled:\n    - valgrind\n:flags:\n  :test:\n    :compile:\n      - -fsanitize=address\n    :link:\n      - -fsanitize=address\n" \
           "  :valgrind:\n    :link: []\n:valgrind:\n  :arguments:\n    - --suppressions=my.supp\n"
    outcome = migrate_yaml( yaml, described_class::Checks::S12_13 )
    expect( outcome.events.map { |event| [event.label, event.first_line] } ).to eq( [['WARNING', 7], ['NOTICE', 14]] )
    expect( migrate_yaml( yaml.sub( 'valgrind', 'gcov' ), described_class::Checks::S12_13 ).events ).to be_empty
  end

  it 'migrates a realistic 1.1 file end to end, unattended, changing only what is safe' do
    yaml = <<~YAML
      :project:
        :build_root: build
        :use_test_preprocessor: :all

      :plugins:
        :enabled:
          - report_tests_pretty_stdout
          - report_build_warnings_log
          - module_generator
          - gcov

      :report_build_warnings_log:
        :filename: warnings.log   # keep

      :module_generator:
        :update_svn: FALSE

      :gcov:
        :untested_sources: :warn
        :gcovr:
          :fail_under_line: 0
    YAML
    outcome = migrate_yaml( yaml, described_class::RULES, era: '1.1' )
    expect( migrated_text( outcome ) ).to eq( <<~YAML )
      :project:
        :build_root: build
        :use_test_preprocessor: :all

      :plugins:
        :enabled:
          - report_tests_pretty_stdout
          - report_build_warnings_log
          - module_generator
          - gcov

      :report_build_warnings_log:
        :filename: warnings   # keep

      :gcov:
        :untested_sources: :list
    YAML
    expect( outcome.events.map( &:rule ) ).to eq( ['S11-3', 'S11-6', 'S12-3', 'S12-7', 'S12-8'] )
    expect( migrate_yaml( migrated_text( outcome ), described_class::RULES - [described_class::Build::S12_3] ).events ).to be_empty
  end
end
