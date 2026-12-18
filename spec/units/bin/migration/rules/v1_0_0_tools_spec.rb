# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'migration_helper'
require 'migration/rules/v1_0_0_tools'

describe Migration::V1_0_0::Tools do
  include MigrationHelper

  let(:compiler) do
    <<~YAML
      :tools:
        :test_compiler:
          :executable: gcc
          :arguments:
            - -g   # debug info
            - -I"$": COLLECTION_PATHS_TEST_SUPPORT_SOURCE_INCLUDE_VENDOR
            - -I"$": COLLECTION_PATHS_TEST_TOOLCHAIN_INCLUDE
            - {"-D$": COLLECTION_DEFINES_TEST_AND_VENDOR}
            - -c "${1}"
    YAML
  end

  let(:all_yes) { { 'tools.collection_paths' => true, 'tools.collection_defines' => true } }

  context 'T1 and T2, collection arguments' do
    let(:rules) { [described_class::T1, described_class::T2] }

    it 'become numbered arguments when chosen, the extra search path collection going' do
      outcome = migrate_yaml( compiler, rules, answers: all_yes )
      expect( migrated_text( outcome ) ).to eq( <<~YAML )
        :tools:
          :test_compiler:
            :executable: gcc
            :arguments:
              - -g   # debug info
              - -I"${5}"
              - -D${6}
              - -c "${1}"
      YAML
      expect( outcome.events.map { |event| [event.display_label, event.first_line] } ).to eq( [['DECIDED', 6], ['DECIDED', 7], ['DECIDED', 8]] )
    end

    it 'are left by default, search paths as a notice and defines as a warning' do
      outcome = migrate_yaml( compiler, rules )
      expect( migrated_text( outcome ) ).to eq( compiler )
      expect( outcome.events.map( &:label ) ).to eq( ['NOTICE', 'NOTICE', 'WARNING'] )
      expect( outcome.events.map( &:display_label ) ).to all( eq( 'DEFAULTED' ) )
      expect( outcome.events.last.action ).to include( '-D${6}' )
    end

    it 'take each kind of tool’s own argument numbers' do
      yaml = ":tools:\n  :test_assembler:\n    :arguments:\n      - -I$: COLLECTION_PATHS_TEST\n" \
             "  :test_file_full_preprocessor:\n    :arguments:\n      - -D$: DEFINES_TEST_PREPROCESS\n"
      outcome = migrate_yaml( yaml, rules, answers: all_yes )
      expect( migrated_text( outcome ) ).to eq( ":tools:\n  :test_assembler:\n    :arguments:\n      - -I${3}\n" \
                                                "  :test_file_full_preprocessor:\n    :arguments:\n      - -D${3}\n" )
    end

    it 'in a tool with no numbered arguments are reported without asking' do
      yaml = ":tools:\n  :my_tool:\n    :arguments:\n      - -D$: COLLECTION_DEFINES_TEST_AND_VENDOR\n"
      outcome = migrate_yaml( yaml, rules, answers: all_yes )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 4, ':tools ↳ :my_tool ↳ :arguments ↳ [0]  {-D$: COLLECTION_DEFINES_TEST_AND_VENDOR} left as is']] )
    end

    it 'in a flow list rewrite the list whole' do
      yaml = ":tools:\n  :test_compiler:\n    :arguments: [-g, {-I$: COLLECTION_PATHS_TEST}, {-I$: COLLECTION_PATHS_SOURCE}]\n"
      outcome = migrate_yaml( yaml, rules, answers: all_yes )
      expect( migrate_yaml( migrated_text( outcome ), rules ).events ).to be_empty
      expect( outcome.document.data[:tools][:test_compiler][:arguments] ).to eq( ['-g', '-I${5}'] )
    end

    it 'leave other substitution arguments alone' do
      yaml = ":tools:\n  :test_linker:\n    :arguments:\n      - -L$: PATHS_LIBRARIES\n      - -I$: SOMETHING_ELSE\n"
      expect( migrate_yaml( yaml, rules ).events ).to be_empty
    end
  end

  context 'T3, whole-argument Ruby evaluation' do
    it 'is a warning for each argument and executable written {…}' do
      yaml = ":tools:\n  :t:\n    :executable: \"{ENV['CC']}\"\n    :arguments:\n      - -c\n      - \"{ENV['FLAGS']}\"\n"
      outcome = migrate_yaml( yaml, described_class::T3 )
      expect( event_summary( outcome ) ).to eq( [['WARNING', 3, "`{ENV['CC']}` is no longer evaluated as Ruby"],
                                                 ['WARNING', 6, "`{ENV['FLAGS']}` is no longer evaluated as Ruby"]] )
    end
  end

  context 'T4 and T5, inline Ruby' do
    it 'removes the built-in plugin load path, then notes every other #{} value' do
      yaml = <<~'YAML'
        :environment:
          - :path: "#{ENV['PATH']}"   # keep
        :plugins:
          :load_paths:
            - "#{Ceedling.load_path}"
            - plugins
      YAML
      outcome = migrate_yaml( yaml, [described_class::T5, described_class::T4] )
      expect( migrated_text( outcome ) ).to eq( yaml.sub( "    - \"\#{Ceedling.load_path}\"\n", '' ) )
      expect( event_summary( outcome ) ).to eq( [['REMOVED', 5, ':plugins ↳ :load_paths ↳ [0]'], ['NOTICE', 2, "`\#{…}` inline Ruby"]] )
      expect( outcome.events.last.action ).to include( '--ruby-replacement' )
    end

    it 'leaves an emptied load path list as []' do
      outcome = migrate_yaml( ":plugins:\n  :load_paths:\n    - \"\#{Ceedling.load_path}\"\n", described_class::T5 )
      expect( migrated_text( outcome ) ).to eq( ":plugins:\n  :load_paths: []\n" )
    end

    it 'ignores an escaped \#{' do
      expect( migrate_yaml( ":a: '\\\#{not ruby}'\n", described_class::T4 ).events ).to be_empty
    end
  end

  it 'T6 removes :background_exec' do
    outcome = migrate_yaml( ":tools:\n  :t:\n    :executable: x\n    :background_exec: :none\n", described_class::T6 )
    expect( migrated_text( outcome ) ).to eq( ":tools:\n  :t:\n    :executable: x\n" )
  end

  context 'T7, executables with spaces' do
    let(:yaml) { ":tools:\n  :test_compiler:\n    :executable: C:/Program Files/gcc.exe   # compiler\n" }

    it 'are quoted when chosen' do
      outcome = migrate_yaml( yaml, described_class::T7, answers: { 'tools.quote_executable' => 'quote' } )
      expect( migrated_text( outcome ) ).to eq( ":tools:\n  :test_compiler:\n    :executable: '\"C:/Program Files/gcc.exe\"'   # compiler\n" )
    end

    it 'are quoted by default, as 0.31 quoted them' do
      outcome = migrate_yaml( yaml, described_class::T7 )
      expect( migrated_text( outcome ) ).to include( ":executable: '\"C:/Program Files/gcc.exe\"'" )
      expect( outcome.events.map( &:display_label ) ).to eq( ['DEFAULTED'] )
    end

    it 'are left, as a notice, when chosen' do
      outcome = migrate_yaml( yaml, described_class::T7, answers: { 'tools.quote_executable' => 'leave' } )
      expect( migrated_text( outcome ) ).to eq( yaml )
      expect( outcome.events.first.action ).to include( 'put quotes around it' )
    end

    it 'are not asked about when already quoted or holding inline Ruby' do
      yaml = ":tools:\n  :a:\n    :executable: '\"C:/Program Files/gcc.exe\"'\n  :b:\n    :executable: \"\#{ENV['X']} y\"\n"
      expect( migrate_yaml( yaml, described_class::T7 ).events ).to be_empty
    end
  end

  context 'T8, the test preprocessors' do
    let(:yaml) { ":tools:\n  :test_file_preprocessor:\n    :executable: gcc\n  :test_file_preprocessor_directives:\n    :executable: gcc\n" }

    it 'are renamed when chosen' do
      outcome = migrate_yaml( yaml, described_class::T8, answers: { 'tools.preprocessor_names' => true } )
      expect( migrated_text( outcome ) ).to eq( ":tools:\n  :test_file_full_preprocessor:\n    :executable: gcc\n" \
                                                "  :test_file_directives_only_preprocessor:\n    :executable: gcc\n" )
    end

    it 'are left with a warning by default, or when the new name is taken' do
      expect( migrate_yaml( yaml, described_class::T8 ).events.map( &:label ) ).to eq( ['WARNING', 'WARNING'] )

      taken = ":tools:\n  :test_file_preprocessor: {}\n  :test_file_full_preprocessor: {}\n"
      expect( event_summary( migrate_yaml( taken, described_class::T8 ) ).first.first ).to eq( 'UNMIGRATED' )
    end
  end

  it 'T9 warns that the includes preprocessor is unused' do
    outcome = migrate_yaml( ":tools:\n  :test_includes_preprocessor:\n    :executable: gcc\n", described_class::T9 )
    expect( event_summary( outcome ) ).to eq( [['WARNING', 2, ':tools ↳ :test_includes_preprocessor is no longer used']] )
  end

  it 'T10 removes the test dependencies generator and notes the release one' do
    yaml = ":tools:\n  :test_dependencies_generator:\n    :executable: gcc\n  :release_dependencies_generator:\n    :executable: gcc\n"
    outcome = migrate_yaml( yaml, described_class::T10 )
    expect( migrated_text( outcome ) ).to eq( ":tools:\n  :release_dependencies_generator:\n    :executable: gcc\n" )
    expect( outcome.events.map( &:label ) ).to eq( ['REMOVED', 'NOTICE'] )
  end

  it 'T11 removes empty tool definitions but no hook or beep setting' do
    yaml = ":tools:\n  :test_compiler:\n    :arguments: []\n  :test_linker:\n  :pre_test:\n  :beep_on_done: :bell\n"
    outcome = migrate_yaml( yaml, described_class::T11 )
    expect( migrated_text( outcome ) ).to eq( ":tools:\n  :pre_test:\n  :beep_on_done: :bell\n" )
  end

  it 'T12 notes compiler environment variables' do
    outcome = migrate_yaml( ":environment:\n  - :cc: clang\n  - :cflags: -O2\n  - :path: /bin\n", described_class::T12 )
    expect( event_summary( outcome ) ).to eq( [['NOTICE', 1, 'cc, cflags no longer reach Ceedling’s built-in tools']] )
  end

  it 'T13 notes an unquoted test fixture executable' do
    outcome = migrate_yaml( ":tools:\n  :test_fixture:\n    :executable: ${1}\n", described_class::T13 )
    expect( outcome.events.map( &:label ) ).to eq( ['NOTICE'] )
    expect( migrate_yaml( ":tools:\n  :test_fixture:\n    :executable: '\"${1}\"'\n", described_class::T13 ).events ).to be_empty
  end

  it 'reports a tool that arrives through an alias as unmigrated' do
    yaml = ":base: &base\n  :executable: gcc\n  :background_exec: :none\n:tools:\n  :t: *base\n"
    outcome = migrate_yaml( yaml, described_class::T6 )
    expect( migrated_text( outcome ) ).to eq( yaml )
    expect( outcome.events.map( &:label ) ).to eq( ['UNMIGRATED'] )
  end

  it 'does nothing to a configuration with no 0.31 tools' do
    yaml = ":tools:\n  :test_compiler:\n    :executable: gcc\n    :arguments:\n      - -I\"${5}\"\n"
    expect( migrate_yaml( yaml, described_class::RULES ).events ).to be_empty
  end

  it 'migrates a 0.31 :tools section with every rule, keeping hooks for the plugin rules' do
    yaml = <<~'YAML'
      :tools:
        # Custom compiler
        :test_compiler:
          :executable: gcc
          :background_exec: :none
          :arguments:
            - -I"$": COLLECTION_PATHS_TEST_SUPPORT_SOURCE_INCLUDE_VENDOR
            - -D$: COLLECTION_DEFINES_TEST_AND_VENDOR
            - -c "${1}"
            - -o "${2}"
        :test_file_preprocessor:
          :executable: gcc
          :arguments:
            - -E
            - -I"$": COLLECTION_PATHS_TEST_SUPPORT_SOURCE_INCLUDE_VENDOR
            - -D$: DEFINES_TEST_PREPROCESS
            - '"${1}"'
            - -o "${2}"
        :test_linker:
          :arguments: []
        :pre_test:
          :executable: echo
    YAML
    answers = all_yes.merge( 'tools.preprocessor_names' => true )
    outcome = migrate_yaml( yaml, described_class::RULES, answers: answers )
    expect( migrated_text( outcome ) ).to eq( <<~'YAML' )
      :tools:
        # Custom compiler
        :test_compiler:
          :executable: gcc
          :arguments:
            - -I"${5}"
            - -D${6}
            - -c "${1}"
            - -o "${2}"
        :test_file_full_preprocessor:
          :executable: gcc
          :arguments:
            - -E
            - -I"${4}"
            - -D${3}
            - '"${1}"'
            - -o "${2}"
        :pre_test:
          :executable: echo
    YAML
    expect( outcome.events.map( &:rule ) ).to eq( %w[T8 T1 T1 T2 T2 T6 T11] )
  end
end
