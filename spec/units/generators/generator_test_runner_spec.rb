# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/generators/generator_test_runner'
require 'ceedling/parsing_parcels'
require 'ceedling/includes/includes'

describe GeneratorTestRunner do
  before(:each) do
    @parsing_parcels = ParsingParcels.new
  end

  def build_runner(test_file_contents:, preprocessed_file_contents: nil)
    described_class.new(
      config: {},
      test_file_contents: test_file_contents,
      preprocessed_file_contents: preprocessed_file_contents,
      parsing_parcels: @parsing_parcels
    )
  end

  describe '#extract_test_cases' do
    it 'finds test cases and configures setUp/tearDown presence' do
      source = <<~SOURCE
        void setUp(void) {}
        void tearDown(void) {}
        void test_ShouldDoSomething(void) {}
        void test_ShouldDoSomethingElse(void) {}
      SOURCE

      runner = build_runner( test_file_contents: source )
      test_cases = runner.send( :extract_test_cases, source )

      expect( test_cases.map { |t| t[:test] } ).to eq( ['test_ShouldDoSomething', 'test_ShouldDoSomethingElse'] )
    end
  end

  describe '#remap_line_numbers!' do
    it 'does not raise on invalid/undefined byte sequences (encoding safety)' do
      # A raw, invalid UTF-8 byte sequence embedded in a comment above the test function.
      # This is the *original*, non-preprocessed source -- the only input `remap_line_numbers!`
      # scans. Real preprocessed content never carries this, since gcc strips comments already.
      invalid_byte_sequence = (+"// \xFF\xFE garbage bytes in a comment\n").force_encoding('UTF-8')
      source = invalid_byte_sequence + "void test_ShouldDoSomething(void) {}\n"

      runner = build_runner( test_file_contents: "void test_ShouldDoSomething(void) {}\n" )
      test_cases = [ { test: 'test_ShouldDoSomething', line_number: 0 } ]

      expect { runner.send( :remap_line_numbers!, test_cases, source ) }.not_to raise_error
      expect( test_cases.first[:line_number] ).to eq( 2 )
    end

    it 'skips a test name that only appears inside a comment, matching the real definition' do
      source = <<~SOURCE
        // void test_ShouldDoSomething(void) -- old note, not the real definition
        void setUp(void) {}
        void test_ShouldDoSomething(void) {}
      SOURCE

      runner = build_runner( test_file_contents: source, preprocessed_file_contents: source )
      test_cases = [ { test: 'test_ShouldDoSomething', line_number: 0 } ]

      runner.send( :remap_line_numbers!, test_cases, source )

      expect( test_cases.first[:line_number] ).to eq( 3 )
    end

    it 'ignores test names inside multi-line block comments and handles backslash continuations' do
      source = <<~SOURCE
        /* void test_ShouldDoSomething(void)
           multi-line block comment referencing the test name */
        void setUp(void) \\
          {}
        void test_ShouldDoSomething(void) {}
      SOURCE

      runner = build_runner( test_file_contents: source, preprocessed_file_contents: source )
      test_cases = [ { test: 'test_ShouldDoSomething', line_number: 0 } ]

      runner.send( :remap_line_numbers!, test_cases, source )

      expect( test_cases.first[:line_number] ).to eq( 5 )
    end

    # #1266 follow-on: the same unanchored-substring risk class as #1262/#1266. A static
    # helper function between two test cases whose name merely contains a later test's
    # name as a substring (here "test_ab" inside "reset_test_ab_state") must not steal
    # that test's line number, and an unescaped test name must not be treated as a regex.
    it 'does not false-match a test name against an unrelated line that merely contains it as a substring' do
      source = <<~SOURCE
        void test_a(void) {}
        void reset_test_ab_state(void) {}
        void test_ab(void) {}
      SOURCE

      runner = build_runner( test_file_contents: source, preprocessed_file_contents: source )
      test_cases = [
        { test: 'test_a',  line_number: 0 },
        { test: 'test_ab', line_number: 0 }
      ]

      runner.send( :remap_line_numbers!, test_cases, source )

      expect( test_cases[0][:line_number] ).to eq( 1 )
      expect( test_cases[1][:line_number] ).to eq( 3 )
    end
  end

  describe '#initialize / #test_cases' do
    it "hands Unity's runner generator its configuration and the logging hook" do
      expect( UnityTestRunnerGenerator ).to receive( :new ).with( { setup_name: 'setUp', logger: FrameworkLogging.hook } ).and_call_original

      described_class.new( config: { setup_name: 'setUp' }, test_file_contents: '', parsing_parcels: @parsing_parcels )
    end

    it "leaves the caller's configuration without the hook" do
      config = { setup_name: 'setUp' }

      described_class.new( config: config, test_file_contents: '', parsing_parcels: @parsing_parcels )

      expect( config ).to eq( { setup_name: 'setUp' } )
    end

    it 'extracts test cases directly from source when no preprocessed content is given' do
      source = <<~SOURCE
        void setUp(void) {}
        void test_ShouldDoSomething(void) {}
      SOURCE

      runner = build_runner( test_file_contents: source )

      expect( runner.test_cases ).to eq( [ { test: 'test_ShouldDoSomething', symbol: 'test_ShouldDoSomething', line_number: 2 } ] )
    end

    it 'remaps line numbers back to the original file when preprocessed content is given' do
      original = <<~SOURCE
        // A leading comment line shifts everything down by one
        void setUp(void) {}
        void test_ShouldDoSomething(void) {}
      SOURCE

      # Simulated preprocessor output: the leading comment has been stripped.
      preprocessed = <<~SOURCE
        void setUp(void) {}
        void test_ShouldDoSomething(void) {}
      SOURCE

      runner = build_runner( test_file_contents: original, preprocessed_file_contents: preprocessed )

      expect( runner.test_cases ).to eq( [ { test: 'test_ShouldDoSomething', symbol: 'test_ShouldDoSomething', line_number: 3 } ] )
    end

    it 'takes no test name in a string for the test' do
      original = %(void test_a(void)\n{\n  TEST_MESSAGE("see http://a.b/test_b");\n  f("a", "test_b");\n}\nvoid test_b(void) {}\n)
      runner   = build_runner( test_file_contents: original, preprocessed_file_contents: "void test_a(void) {}\nvoid test_b(void) {}\n" )

      expect( runner.test_cases.map { |test| test[:line_number] } ).to eq( [1, 6] )
    end

    # What stands ahead of a test's name on its line, where a quote opens a string or doesn't
    {
      'a quotation mark as a character' => %(\n\nTEST_CASE('"') void test_a(char c) {}\n\nvoid test_b(void) {}\n),
      'a number with a digit separator' => %(\n\nTEST_CASE(1'000) void test_a(int c) {}\n\nvoid test_b(void) {}\n),
      'a string, with another after it' => %(\n\nTEST_CASE("x") void test_a(char* c) { f("y"); }\n\nvoid test_b(void) {}\n),
      'a string with an escaped quote'  => %(void f(void) { g("\\" test_a"); }\n\nvoid test_a(void) {}\n\nvoid test_b(void) {}\n),
      'an escaped apostrophe'           => %(\n\nTEST_CASE('\\'') void test_a(char c) {}\n\nvoid test_b(void) {}\n),
      'a raw string with a quote'       => %(\n\nTEST_CASE(R"(")") void test_a(char* c) {}\n\nvoid test_b(void) {}\n)
    }.each do |what, original|
      it "finds a test's line after #{what}" do
        runner = build_runner( test_file_contents: original, preprocessed_file_contents: "void test_a(void) {}\nvoid test_b(void) {}\n" )

        expect( runner.test_cases.map { |test| test[:line_number] } ).to eq( [3, 5] )
      end
    end

    it 'remaps the line numbers of tests that follow comments and strings' do
      original = <<~SOURCE
        /* http://a.b */
        void test_a(void) { f( "//" ); }

        /* test_b
           // */ void test_b(void) {} /* "c" */
      SOURCE

      runner = build_runner( test_file_contents: original, preprocessed_file_contents: "void test_a(void) {}\nvoid test_b(void) {}\n" )

      expect( runner.test_cases.map { |test| [test[:test], test[:line_number]] } ).to eq( [['test_a', 2], ['test_b', 5]] )
    end

    it 'expands a parameterized test into one entry per TEST_CASE, carrying the runtime name and wrapper symbol' do
      source = <<~SOURCE
        void setUp(void) {}
        void tearDown(void) {}

        TEST_CASE(101, 1)
        TEST_CASE(-1, 1)
        void test_value_out_of_range_good(int a, int expected) {}
      SOURCE

      runner = described_class.new(
        config: { use_param_tests: true },
        test_file_contents: source,
        parsing_parcels: @parsing_parcels
      )

      expect( runner.test_cases ).to eq(
        [
          { test: 'test_value_out_of_range_good(101, 1)', symbol: 'runner_args1_test_value_out_of_range_good', line_number: 6 },
          { test: 'test_value_out_of_range_good(-1, 1)',   symbol: 'runner_args2_test_value_out_of_range_good', line_number: 6 }
        ]
      )
    end
  end

  # ===========================================================================
  describe '#generate' do
  # ===========================================================================
    # Regression coverage for https://github.com/ThrowTheSwitch/Ceedling/issues/1236:
    # a system #include with a directory component (e.g. <sys/stat.h>) was rendered
    # into the generated runner as a bare, unbracketed basename ("stat.h"), losing
    # both the directory and the user/system distinction, breaking runner compilation.
    #
    # @unity_runner_generator is a real UnityTestRunnerGenerator, constructed directly
    # inside #initialize rather than injected -- swapped out for a double here so these
    # specs assert on exactly what GeneratorTestRunner itself hands off, independent of
    # Unity's own generated file formatting.
    def build_and_capture_includes(includes:, mocks: [])
      runner = build_runner( test_file_contents: "void test_Thing(void) {}\n" )

      captured = nil
      fake_generator = double('unity_runner_generator')
      allow(fake_generator).to receive(:generate) do |*args|
        captured = args[4]
      end
      runner.instance_variable_set(:@unity_runner_generator, fake_generator)

      runner.generate(
        module_name: 'test_thing',
        runner_filepath: '/build/test/runners/test_thing_runner.c',
        mocks: mocks,
        includes: includes
      )

      return captured
    end

    it 'renders a system include with a directory component in angle brackets, directory intact' do
      captured = build_and_capture_includes( includes: [ SystemInclude.new('sys/stat.h') ] )

      expect( captured ).to eq( ['<sys/stat.h>'] )
    end

    it 'prefers a reconciled system include\'s include_path over its resolved filepath' do
      # Mirrors what Includes.reconcile actually produces: filepath is the real,
      # resolved (possibly absolute) location; include_path is the original,
      # as-written directive text that must be what's rendered.
      reconciled = SystemInclude.new('/usr/include/sys/stat.h', include_path: 'sys/stat.h')

      captured = build_and_capture_includes( includes: [ reconciled ] )

      expect( captured ).to eq( ['<sys/stat.h>'] )
    end

    it 'renders a user include with a directory component down to its bare filename when no spelling is given' do
      # A user include's filepath can be its header's resolved location, which the runner's
      # -I search paths don't reach, so without a spelling only its filename is rendered
      captured = build_and_capture_includes( includes: [ UserInclude.new('sub/header.h') ] )

      expect( captured ).to eq( ['header.h'] )
    end

    it 'renders a user include by the spelling its caller found its header through' do
      captured = build_and_capture_includes( includes: [ UserInclude.new('src/sub/header.h', include_path: 'sub/header.h') ] )

      expect( captured ).to eq( ['sub/header.h'] )
    end

    it 'renders a mixed list of system and user includes each in their own correct form' do
      captured = build_and_capture_includes(
        includes: [ SystemInclude.new('sys/stat.h'), UserInclude.new('sub/header.h') ]
      )

      expect( captured ).to eq( ['<sys/stat.h>', 'header.h'] )
    end
  end
end
