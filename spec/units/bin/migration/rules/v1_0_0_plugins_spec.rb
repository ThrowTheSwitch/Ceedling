# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_tools'
require 'migration/rules/v1_0_0_plugins'

describe Migration::V1_0_0::Plugins do
  include MigrationHelper

  def enabled(*names)
    return ":plugins:\n  :enabled:\n" + names.map { |name| "    - #{name}\n" }.join
  end

  context 'K1 and K4, plugin names' do
    let(:rules) { [described_class::K1, described_class::K4] }

    it 'renames plugins item by item, keeping comments, and removes colour_report' do
      yaml = ":plugins:\n  :enabled:\n    - fake_function_framework   # mocks\n    - colour_report\n    - stdout_pretty_tests_report\n"
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( ":plugins:\n  :enabled:\n    - fff   # mocks\n    - report_tests_pretty_stdout\n" )
      expect( event_summary( outcome ) ).to eq( [['RENAMED', 3, ':plugins ↳ :enabled ↳ [0]  fake_function_framework ➡️ fff'],
                                                 ['RENAMED', 5, ':plugins ↳ :enabled ↳ [2]  stdout_pretty_tests_report ➡️ report_tests_pretty_stdout'],
                                                 ['REMOVED', 4, ':plugins ↳ :enabled ↳ [1]']] )
    end

    it 'keeps a plugin enabled under both of its names once' do
      outcome = migrate_yaml( enabled( 'teamcity_tests_report', 'stdout_teamcity_tests_report', 'report_tests_teamcity_stdout' ), rules )
      expect( migrated_text( outcome ) ).to eq( enabled( 'report_tests_teamcity_stdout' ) )
    end

    it 'rewrites a flow list whole, and leaves an emptied list as []' do
      outcome = migrate_yaml( ":plugins:\n  :enabled: [warnings_report, raw_output_report]\n", rules )
      expect( outcome.document.data[:plugins][:enabled] ).to eq( ['report_build_warnings_log', 'report_tests_raw_output_log'] )

      expect( migrated_text( migrate_yaml( enabled( 'colour_report' ), rules ) ) ).to eq( ":plugins:\n  :enabled: []\n" )
    end

    it 'leaves current names alone' do
      expect( migrate_yaml( enabled( 'fff', 'gcov' ), rules ).events ).to be_empty
    end
  end

  context 'K2 and K3, test reports' do
    let(:rules) { described_class::REPORT_RULES }

    it 'combines the report plugins into the log factory, keeping the old default filenames when chosen' do
      outcome = migrate_yaml( enabled( 'json_tests_report', 'gcov', 'xml_tests_report' ), rules, answers: { 'plugins.report_filenames' => true } )
      expect( migrated_text( outcome ) ).to eq( <<~YAML )
        :plugins:
          :enabled:
            - report_tests_log_factory
            - gcov

        :report_tests_log_factory:
          :json:
            :filename: report.json
          :cppunit:
            :filename: report.xml
          :reports:
            - json
            - cppunit
      YAML
    end

    it 'takes the new filenames by default, noting each' do
      outcome = migrate_yaml( enabled( 'junit_tests_report' ), rules )
      expect( event_summary( outcome ) ).to eq( [['DEFAULTED', 2, 'junit_tests_report’s report is now written as junit_tests_report.xml'],
                                                 ['RENAMED', 3, ':plugins ↳ :enabled ↳ [0]  junit_tests_report ➡️ report_tests_log_factory'],
                                                 ['ADDED', nil, ':report_tests_log_factory: {:reports: [junit]}']] )
    end

    it 'keeps only junit’s old filename when junit and xml both wrote report.xml' do
      outcome = migrate_yaml( enabled( 'junit_tests_report', 'xml_tests_report' ), rules, answers: { 'plugins.report_filenames' => true } )
      expect( outcome.document.data[:report_tests_log_factory] ).to eq( { junit: { filename: 'report.xml' }, reports: ['junit', 'cppunit'] } )
      expect( outcome.events.map( &:change ) ).to include( 'xml_tests_report’s report is now written as cppunit_tests_report.xml' )
    end

    it 'moves an explicit :artifact_filename and warns of :path' do
      yaml = enabled( 'junit_tests_report' ) + ":junit_tests_report:\n  :artifact_filename: tests.xml   # CI reads this\n  :path: out\n"
      outcome = migrate_yaml( yaml, rules )
      expect( migrated_text( outcome ) ).to eq( <<~YAML )
        :plugins:
          :enabled:
            - report_tests_log_factory
        :junit_tests_report:
          :path: out

        :report_tests_log_factory:
          :junit:
            :filename: tests.xml   # CI reads this
          :reports:
            - junit
      YAML
      expect( outcome.events.map( &:label ) ).to eq( ['MOVED', 'WARNING', 'RENAMED', 'ADDED'] )
    end

    it 'adds to an existing :reports list and drops old plugins when the factory is already on' do
      yaml = enabled( 'report_tests_log_factory', 'json_tests_report' ) + ":report_tests_log_factory:\n  :reports: [html]\n"
      outcome = migrate_yaml( yaml, rules, answers: { 'plugins.report_filenames' => false } )
      expect( outcome.document.data[:plugins][:enabled] ).to eq( ['report_tests_log_factory'] )
      expect( outcome.document.data[:report_tests_log_factory][:reports] ).to eq( ['html', 'json'] )
    end
  end

  context 'K5 and K6, settings 0.31 kept in :tools' do
    it 'moves hooks under :command_hooks and beeps under :beep, with their comments' do
      yaml = ":tools:\n  # before tests\n  :pre_test:\n    :executable: echo\n  :beep_on_done: :bell\n  :test_compiler:\n    :executable: gcc\n"
      outcome = migrate_yaml( yaml, [*described_class::K5, *described_class::K6] )
      expect( migrated_text( outcome ) ).to eq( <<~YAML )
        :tools:
          :test_compiler:
            :executable: gcc

        :command_hooks:
          # before tests
          :pre_test:
            :executable: echo

        :beep:
          :on_done: :bell
      YAML
    end
  end

  context 'gcov' do
    let(:rules) { described_class::GCOV_RULES }

    it 'K7 turns the old report switches into :reports in place' do
      yaml = enabled( 'gcov' ) + ":gcov:\n  :html_report: TRUE\n  :html_report_type: detailed\n  :xml_report: TRUE\n  :utilities: [gcovr]\n"
      outcome = migrate_yaml( yaml, rules, era: '1.0' )
      expect( migrated_text( outcome ) ).to eq( enabled( 'gcov' ) + ":gcov:\n  :reports:\n    - HtmlDetailed\n    - Cobertura\n  :utilities: [gcovr]\n" )
    end

    it 'K7 adds to an existing :reports list, and removes switches that ask for nothing' do
      yaml = ":gcov:\n  :reports: [Text]\n  :html_report: TRUE\n"
      expect( migrate_yaml( yaml, rules, era: '1.0' ).document.data[:gcov] ).to eq( { reports: ['Text', 'HtmlBasic'] } )
      expect( migrated_text( migrate_yaml( ":gcov:\n  :xml_report: FALSE\n:x: 1\n", rules, era: '1.0' ) ) ).to eq( ":x: 1\n" )
    end

    it 'K8 renames the Cobertura options and K9 warns of removed ones' do
      yaml = ":gcov:\n  :abort_on_uncovered: TRUE\n  :gcovr:\n    :xml_artifact_filename: cov.xml\n    :xml_pretty: TRUE\n"
      outcome = migrate_yaml( yaml, rules, era: '1.0' )
      expect( outcome.document.data[:gcov][:gcovr] ).to eq( { cobertura_artifact_filename: 'cov.xml', cobertura_pretty: true } )
      expect( outcome.events.map( &:label ) ).to eq( ['RENAMED', 'RENAMED', 'WARNING'] )
    end

    it 'K7 and K10 pin the 0.31 report behavior when chosen' do
      outcome = migrate_yaml( enabled( 'gcov' ), rules, answers: { 'gcov.reports' => true, 'gcov.report_task' => true } )
      expect( migrated_text( outcome ) ).to eq( enabled( 'gcov' ) + "\n:gcov:\n  :reports:\n    - HtmlBasic\n  :report_task: TRUE\n" )
    end

    it 'K7 and K10 are notices by default, and only for 0.31 files' do
      outcome = migrate_yaml( enabled( 'gcov' ), rules )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DEFAULTED', 'DEFAULTED'] )
      expect( migrate_yaml( enabled( 'gcov' ), rules, era: nil ).events ).to be_empty
    end

    it 'K11 renames gcov’s tools without a name collision' do
      yaml = ":tools:\n  :gcov_report:\n    :executable: gcov\n  :gcov_gcov_post_report:\n    :executable: gcov\n  :gcov_gcovr_post_report:\n    :executable: gcovr\n"
      outcome = migrate_yaml( yaml, rules, era: nil )
      expect( migrated_text( outcome ) ).to eq( ":tools:\n  :gcov_summary:\n    :executable: gcov\n  :gcov_report:\n    :executable: gcov\n" \
                                                "  :gcov_gcovr_report:\n    :executable: gcovr\n" )
    end

    it 'K11 only notes a lone :gcov_report in a file of unknown age' do
      yaml = ":tools:\n  :gcov_report:\n    :executable: gcov\n"
      expect( migrate_yaml( yaml, rules, era: nil ).events.map( &:label ) ).to eq( ['NOTICE'] )
      expect( migrated_text( migrate_yaml( yaml, rules ) ) ).to eq( ":tools:\n  :gcov_summary:\n    :executable: gcov\n" )
    end
  end

  context 'K12, dependencies' do
    it 'moves 0.31 :libraries to :deps with their paths under :paths' do
      yaml = <<~YAML
        :dependencies:
          :libraries:
            - :name: WolfSSL
              :source_path: wolf/source
              :build_path: wolf/build
              :build:
                - make
      YAML
      outcome = migrate_yaml( yaml, described_class::K12 )
      expect( migrated_text( outcome ) ).to eq( <<~YAML )
        :dependencies:
          :deps:
            - :name: WolfSSL
              :paths:
                :source: wolf/source
                :build: wolf/build
                :artifact: wolf/source
              :build:
                - make
      YAML
    end

    it 'leaves :libraries unmigrated when :deps is already present' do
      yaml = ":dependencies:\n  :libraries:\n    - :name: A\n  :deps:\n    - :name: B\n"
      outcome = migrate_yaml( yaml, described_class::K12 )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['UNMIGRATED', 2, ':dependencies ↳ :libraries and :dependencies ↳ :deps both present']] )
    end

    it 'converts subprojects to dependencies when chosen' do
      yaml = enabled( 'subprojects' ) + <<~YAML
        :subprojects:
          :paths:
            - :name: libA
              :source:
                - ./subA/src
              :include:
                - ./subA/inc
              :build_root: ./subA/build
      YAML
      outcome = migrate_yaml( yaml, described_class::K12Subprojects, answers: { 'plugins.subprojects' => true } )
      expect( outcome.document.data[:plugins][:enabled] ).to eq( ['dependencies'] )
      expect( outcome.document.data[:dependencies] ).to eq(
        { deps: [{ name: 'libA', paths: { source: './subA/src', build: './subA/build', artifact: './subA/build' },
                   fetch: { method: :none }, build: [:build_lib], artifacts: { static_libraries: ['libA.a'] }, include: ['./subA/inc'] }] } )
      expect( outcome.events.last.action ).to include( ':static_libraries' )
    end

    it 'leaves subprojects with a warning by default' do
      yaml = ":subprojects:\n  :paths: []\n"
      outcome = migrate_yaml( yaml, described_class::K12Subprojects )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( outcome.events.map( &:label ) ).to eq( ['WARNING'] )
    end

    it 'leaves subprojects unmigrated, without a question, when :dependencies already exists' do
      yaml = ":subprojects:\n  :paths: []\n:dependencies:\n  :deps: []\n"
      outcome = migrate_yaml( yaml, described_class::K12Subprojects, answers: { 'plugins.subprojects' => true } )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['UNMIGRATED', 1, ':subprojects left as is']] )
    end
  end

  it 'K13 removes 0.31 Bullseye settings and notes Bullseye tools' do
    yaml = ":bullseye:\n  :auto_license: TRUE\n:plugins:\n  :bullseye_lib_path: []\n  :enabled: [bullseye]\n:tools:\n  :bullseye_compiler:\n    :executable: gcc\n"
    outcome = migrate_yaml( yaml, described_class::K13 )
    expect( migrated_text( outcome ) ).to eq( ":plugins:\n  :enabled: [bullseye]\n:tools:\n  :bullseye_compiler:\n    :executable: gcc\n" )
    expect( outcome.events.map( &:label ) ).to eq( ['REMOVED', 'REMOVED', 'NOTICE'] )
  end

  it 'K14 maps module_generator directories to its :path_* options, headers going with sources' do
    yaml = ":module_generator:\n  :project_root: ./\n  :source_root: src/   # sources\n  :test_root: test/\n"
    outcome = migrate_yaml( yaml, described_class::K14 )
    expect( migrated_text( outcome ) ).to eq( ":module_generator:\n  :path_src: src/   # sources\n  :path_tst: test/\n  :path_inc: src/\n" )
  end

  it 'reports enabled plugins that arrive through an alias as unmigrated' do
    yaml = ":base: &base\n  - fake_function_framework\n:plugins:\n  :enabled: *base\n"
    outcome = migrate_yaml( yaml, described_class::K1 )
    expect( migrated_text( outcome ) ).to eq( yaml )
    expect( outcome.events.map( &:label ) ).to eq( ['UNMIGRATED'] )
  end

  it 'does nothing to a current configuration' do
    yaml = enabled( 'report_tests_log_factory', 'gcov' ) + ":gcov:\n  :reports: [HtmlBasic]\n  :report_task: FALSE\n"
    expect( migrate_yaml( yaml, described_class::RULES ).events ).to be_empty
  end

  it 'migrates a realistic 0.31 plugin configuration after the tool rules' do
    yaml = <<~'YAML'
      ---
      :plugins:
        :load_paths:
          - "#{Ceedling.load_path}"
        :enabled:
          - stdout_pretty_tests_report
          - module_generator
          - junit_tests_report
          - gcov
          - command_hooks

      :gcov:
        :html_report: TRUE
        :html_report_type: basic

      :junit_tests_report:
        :artifact_filename: junit.xml

      :tools:
        :post_test:
          :executable: echo
        :gcov_gcovr_post_report:
          :executable: gcovr
      ...
    YAML
    rules = Migration::V1_0_0::Tools::RULES + described_class::RULES
    outcome = migrate_yaml( yaml, rules, answers: { 'gcov.report_task' => false } )
    expect( migrated_text( outcome ) ).to eq( <<~'YAML' )
      ---
      :plugins:
        :load_paths: []
        :enabled:
          - report_tests_pretty_stdout
          - module_generator
          - report_tests_log_factory
          - gcov
          - command_hooks

      :gcov:
        :reports:
          - HtmlBasic

      :tools:
        :gcov_gcovr_report:
          :executable: gcovr

      :report_tests_log_factory:
        :junit:
          :filename: junit.xml
        :reports:
          - junit

      :command_hooks:
        :post_test:
          :executable: echo
      ...
    YAML
    expect( outcome.events.select { |event| event.label == 'NOTICE' }.map( &:rule ) ).to eq( ['K10'] )
  end
end
