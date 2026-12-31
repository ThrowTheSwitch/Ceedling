# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# A test file's #include extraction, stages 2 through 4, with GCC running for real.
#
# Each example lays a small project on disk, runs the real text scan, search path
# composition, and stage 4 against it, and checks which #includes and mocks the rest
# of the build would use. What a test can include depends on GCC's own evaluation of
# its #if branches and on what the second pass can find on the search path, which no
# unit spec can show.
#
# Every scenario runs twice: with directives-only output, and in whole-run fallback,
# where a plain expansion stands in for it. Fallback is forced, so it runs on every
# toolchain; the directives-only runs skip on a toolchain without that support. The
# expectations match, which is the best fallback can offer, not a promise it keeps for
# every project.

require 'spec_helper'
require 'spec_integration_helper'
require 'test_includes_harness'
require 'fixtures/c_fixtures'

describe 'Test file #include extraction (integration)' do
  include_context 'requires gcc'

  before(:all) { @directives_only = directives_only_supported? }

  # Runs stages 2 through 4 for test/<test> in a project laid out from `tree`, and yields
  # the harness and the Testable. `directives_only: false` forces whole-run fallback.
  # `include_paths` replaces every directory below src/ as the search paths, and
  # `all_headers` every header below src/ as the header collection.
  def extract(tree, test, directives_only:, defines: [], flags: [], bare_tool: DEFAULT_TEST_BARE_INCLUDES_PREPROCESSOR_TOOL, include_paths: nil, all_headers: nil)
    with_source_tree( tree ) do |dir|
      Dir.chdir( dir ) do
        harness  = IntegrationSpecHelpers::TestIncludesHarness.new(
          directives_only: directives_only, bare_tool: bare_tool, include_paths: include_paths, all_headers: all_headers
        )
        testable = harness.run( "test/#{test}", defines: defines, flags: flags )
        yield harness, testable
      end
    end
  end

  # Issue #1083, Case 1: only the branch that is on can build, and the other branches'
  # headers don't exist
  CASE_1_TREE = {
    'src/Gpt.h'          => CFixtures.mockable_header( 'void Gpt_StartTimer(void)' ),
    'test/test_Case_01.c' => <<~C
      #if defined(UNITTEST_HW_DEPENDANT_MOCK_NEEDED)
        #if (TARGET_BOARD_HARDWARE == HW_TYPE_1)
          #include "mock_Gpt_HwType1.h"
        #else
          #include "mock_Gpt_HwType2.h"
        #endif
      #else
        #include "mock_Gpt.h"
      #endif
    C
  }.freeze

  { 'with directives-only output' => true, 'in fallback' => false }.each do |mode, directives_only|
    context mode do
      before(:each) do
        skip 'gcc ignores -fdirectives-only on this toolchain' if directives_only && !@directives_only
      end

      let(:directives_only) { directives_only }

      # Runs stages 2 through 4 in this context's mode
      def extract_in_mode(tree, test, **options, &block)
        extract( tree, test, directives_only: directives_only, **options, &block )
      end

      # The preprocessor finds a mock at its place below its mirror root, which can carry
      # folders the test's #include never wrote. CMock and the runner name the mock by its #include.
      it 'names a mock by the #include the test wrote, not its header\'s mirrored folder' do
        tree = {
          'src/include/task.h' => CFixtures.mockable_header( 'int task_run(int x)' ),
          'test/test_task.c'   => CFixtures.test_file( 'mock_task.h', preamble: :none )
        }

        extract_in_mode( tree, 'test_task.c' ) do |harness, testable|
          expect(harness.mock_filepaths( 'test/test_task.c' )).to eq( ['mock_task.h'] )
          expect(testable.mock_search_paths).to eq( ['build/mocks/test_task/include'] )
        end
      end

      it 'keeps same-named mocks apart by the folders the test wrote' do
        tree = {
          'src/x/a/foo.h'  => CFixtures.mockable_header( 'a_read' ),
          'src/y/b/foo.h'  => CFixtures.mockable_header( 'b_read' ),
          'test/test_ab.c' => CFixtures.test_file( 'a/mock_foo.h', 'b/mock_foo.h', preamble: :none )
        }

        extract_in_mode( tree, 'test_ab.c' ) do |harness, _testable|
          expect(harness.mock_filepaths( 'test/test_ab.c' )).to contain_exactly( 'a/mock_foo.h', 'b/mock_foo.h' )
        end
      end

      # A computed #include of a mock can't be resolved this way: no stand-in exists for it
      # before the second pass, so that pass fails on it
      it 'keeps a real header that a macro from another header names' do
        tree = {
          'src/config.h'     => "#define BOARD_HEADER \"board.h\"\n",
          'src/board.h'      => CFixtures.mockable_header( 'board_id' ),
          'test/test_board.c' => "#include \"config.h\"\n#include BOARD_HEADER\n"
        }

        extract_in_mode( tree, 'test_board.c' ) do |harness, _testable|
          expect(harness.includes( 'test/test_board.c' )).to eq( ['config.h', 'board.h'] )
        end
      end

      # A header only :files supplies sits in no search path's directory, so the test gets
      # the directory its #include implies, and its stand-in reaches the header through it
      it 'reaches a header no search path lists through the directory its #include implies' do
        tree = {
          'src/path/to/sensor.h' => CFixtures.mockable_header( 'sensor_read' ),
          'test/test_sensor.c'   => CFixtures.test_file( 'mock_sensor.h', preamble: :none )
        }

        extract_in_mode( tree, 'test_sensor.c', include_paths: ['.'], all_headers: ['src/path/to/sensor.h'] ) do |harness, testable|
          expect(testable.derived_search_paths).to eq( ['src/path/to'] )
          expect(testable.search_paths.last).to eq( 'src/path/to' )
          expect(harness.mocks( 'test/test_sensor.c' )).to eq( ['mock_sensor.h'] )
        end
      end

      # The candidates include scanned mocks the preprocessor then discards; their
      # directories serve the second pass and are dropped once it has decided
      it 'narrows mock search paths to the mocks the build uses' do
        tree = CASE_1_TREE.merge( 'src/hw/Gpt_HwType1.h' => CFixtures.mockable_header( 'void Gpt_StartTimer(void)' ) )

        extract_in_mode( tree, 'test_Case_01.c' ) do |_harness, testable|
          expect(testable.mock_search_paths).to eq( ['build/mocks/test_Case_01'] )
          expect(testable.search_paths).to_not include( 'build/mocks/test_Case_01/hw' )
        end
      end

      describe 'a mock\'s stand-in' do
        let(:standin) { 'build/mocks/test_Case_01/mock_Gpt.h' }

        def place_before_run(contents)
          tree = CASE_1_TREE.merge( standin => contents )
          extract_in_mode( tree, 'test_Case_01.c' ) { |_harness, _testable| yield File.read( standin ) }
        end

        it 'includes its real header, as the generated mock will' do
          extract_in_mode( CASE_1_TREE, 'test_Case_01.c' ) do |_harness, _testable|
            expect(File.read( standin )).to eq( "#{StandinHeaderinator::MARKER}\n#include \"Gpt.h\"\n" )
          end
        end

        it 'replaces a blank stand-in an earlier version left' do
          place_before_run( "// Ceedling intentionally blank file\n\n" ) do |contents|
            expect(contents).to include( '#include "Gpt.h"' )
          end
        end

        it 'leaves a real mock alone' do
          place_before_run( "/* AUTOGENERATED FILE. DO NOT EDIT. */\n" ) do |contents|
            expect(contents).to eq( "/* AUTOGENERATED FILE. DO NOT EDIT. */\n" )
          end
        end
      end

      # The candidates hold the text scan, so the second pass alone still decides
      it 'reconciles as usual when only the first pass fails' do
        extract_in_mode( CASE_1_TREE, 'test_Case_01.c', bare_tool: IntegrationSpecHelpers::FAILING_BARE_TOOL ) do |harness, _testable|
          expect(harness.mocks( 'test/test_Case_01.c' )).to eq( ['mock_Gpt.h'] )
        end
      end

      # Nothing then checks the text scan, so it stands as the test's list, as a best effort
      it 'keeps the text-scan #includes when both passes fail' do
        tree = {
          'src/Gpt.h'           => CFixtures.mockable_header( 'void Gpt_StartTimer(void)' ),
          'src/stop.h'          => "#error stops the second pass\n",
          'test/test_Case_01.c' => CFixtures.test_file( 'stop.h', 'mock_Gpt.h', preamble: :none )
        }

        extract_in_mode( tree, 'test_Case_01.c', bare_tool: IntegrationSpecHelpers::FAILING_BARE_TOOL ) do |harness, _testable|
          expect(harness.includes( 'test/test_Case_01.c' )).to eq( ['stop.h', 'mock_Gpt.h'] )
          expect(harness.mocks( 'test/test_Case_01.c' )).to eq( ['mock_Gpt.h'] )
        end
      end

      # -P drops the line markers the second pass is read through, so reconciliation finds
      # nothing. Validation rejects it; this shows the last line of defense.
      it 'keeps the text-scan #includes when the second pass\'s output has no line markers' do
        tree = {
          'src/Gpt.h'         => CFixtures.mockable_header( 'void Gpt_StartTimer(void)' ),
          'test/test_Mixed.c' => CFixtures.test_file( 'Gpt.h', 'mock_Gpt.h', preamble: :none )
        }

        extract_in_mode( tree, 'test_Mixed.c', flags: ['-P'] ) do |harness, _testable|
          expect(harness.includes( 'test/test_Mixed.c' )).to eq( ['Gpt.h', 'mock_Gpt.h'] )
        end
      end

      it 'writes no #include list cache when the first pass fails' do
        extract_in_mode( CASE_1_TREE, 'test_Case_01.c', bare_tool: IntegrationSpecHelpers::FAILING_BARE_TOOL ) do |_harness, _testable|
          expect(Dir.glob( 'build/scratch/includes/**/*.yml' )).to eq( [] )
        end
      end

      # When the second pass fails for a file, its scanned #includes are checked against
      # GCC's bare list, which still evaluated the #if branches
      it 'still drops mocks in branches that are off when the second pass fails' do
        tree = CASE_1_TREE.merge(
          'src/stop.h'          => "#error stops the second pass\n",
          'test/test_Case_01.c' => CFixtures.test_file( 'stop.h', body: CASE_1_TREE['test/test_Case_01.c'], preamble: :none )
        )

        extract_in_mode( tree, 'test_Case_01.c' ) do |harness, testable|
          expect(testable.preprocess[:directives_only][:filepath]).to be_nil
          expect(testable.preprocess[:fallback_expansion][:filepath]).to be_nil
          expect(harness.mocks( 'test/test_Case_01.c' )).to eq( ['mock_Gpt.h'] )
        end
      end
    end
  end

  # The line-marker reader finds the test file's own lines by the output's basename, and
  # stage 11 reads only the directives-only key
  it 'keeps the fallback expansion under the test file\'s name, apart from directives-only output' do
    extract( CASE_1_TREE, 'test_Case_01.c', directives_only: false ) do |_harness, testable|
      expansion = testable.preprocess[:fallback_expansion][:filepath]

      expect(File.basename( expansion )).to eq( 'test_Case_01.c' )
      expect(File.exist?( expansion )).to be true
      expect(testable.preprocess[:directives_only][:filepath]).to be_nil
    end
  end
end
