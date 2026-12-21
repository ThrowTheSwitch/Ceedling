# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'fixtures/c_fixtures'

# Specs for the builders of C source that specs write into projects. Each builder returns
# a file's text, or a Hash of paths to texts, so nothing here touches the file system or a shell.
#
# The fuzz group uses random but repeatable inputs. Set C_FIXTURES_FUZZ_SEED to try
# others, and C_FIXTURES_FUZZ_RUNS for more of them. A failure names the seed and run.
describe CFixtures do
  let(:fuzz) { Fuzz.new( seed_var: 'C_FIXTURES_FUZZ_SEED', seed: 6217, runs_var: 'C_FIXTURES_FUZZ_RUNS', runs: 200 ) }
  let(:random) { fuzz.random }

  # Random C-like identifiers, file names and lines for the fuzz group
  let(:words) { %w[calc engine hw_port Foo bar2 a _x TEST_ONLY Ab9 z 7seg] }
  let(:suffixes) { ['', '.h', '.c', '_h', '/x.h'] }

  def word
    return words.sample( random: random )
  end

  def header_name
    return word + suffixes.sample( random: random )
  end

  def guard
    return word.upcase + '_H'
  end

  def line
    return ['int a;', '', ' ', '#define X 1', 'void f(void) { return; }', "tab\there", 'é😀', '// #endif', "\n", "one\ntwo", "two\n\n"].sample( random: random )
  end

  describe 'the test preambles' do
    it 'open a Unity test with its setup and teardown' do
      expect(UNITY_TEST_PREAMBLE).to eq( "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n" )
    end

    it 'open a Partials test with the Ceedling header, which declares no setup or teardown' do
      expect(PARTIALS_TEST_PREAMBLE).to eq( "#include \"unity.h\"\n#include \"ceedling.h\"\n" )
    end

    it 'are frozen, so no test changes what the others build on' do
      expect(UNITY_TEST_PREAMBLE).to be_frozen
      expect(PARTIALS_TEST_PREAMBLE).to be_frozen
    end
  end

  describe '.include_line' do
    it 'quotes a header name' do
      expect(CFixtures.include_line( 'foo.h' )).to eq( "#include \"foo.h\"\n" )
    end

    it 'quotes a name with a directory' do
      expect(CFixtures.include_line( 'drivers/mock_task.h' )).to eq( "#include \"drivers/mock_task.h\"\n" )
    end

    it 'writes a system header bare' do
      expect(CFixtures.include_line( '<stdint.h>' )).to eq( "#include <stdint.h>\n" )
    end

    it 'writes a macro call bare' do
      expect(CFixtures.include_line( 'TEST_PARTIAL_ALL_MODULE(calc)' )).to eq( "#include TEST_PARTIAL_ALL_MODULE(calc)\n" )
    end

    it 'writes a macro call with arguments bare' do
      expect(CFixtures.include_line( 'MOCK_PARTIAL_PRIVATE_MODULE_AT(hw, port)' )).to eq( "#include MOCK_PARTIAL_PRIVATE_MODULE_AT(hw, port)\n" )
    end

    it 'quotes a name with lowercase letters before its parenthesis' do
      expect(CFixtures.include_line( 'foo(1).h' )).to eq( "#include \"foo(1).h\"\n" )
    end

    it 'quotes a name that only holds a parenthesis later' do
      expect(CFixtures.include_line( 'x/FOO(a)' )).to eq( "#include \"x/FOO(a)\"\n" )
    end
  end

  describe '.test_file' do
    it 'opens with the Unity preamble by default' do
      expect(CFixtures.test_file).to eq( UNITY_TEST_PREAMBLE )
    end

    it 'includes each name in order after the preamble' do
      expect(CFixtures.test_file( 'a.h', '<b.h>', 'c.h' )).to eq( UNITY_TEST_PREAMBLE + "#include \"a.h\"\n#include <b.h>\n#include \"c.h\"\n" )
    end

    it 'ends with the body as given' do
      expect(CFixtures.test_file( 'foo.h', body: "void test_it(void) {}\n" )).to eq( UNITY_TEST_PREAMBLE + "#include \"foo.h\"\nvoid test_it(void) {}\n" )
    end

    it 'adds no newline to a body that has none' do
      expect(CFixtures.test_file( body: 'x' )).to eq( UNITY_TEST_PREAMBLE + 'x' )
    end

    it 'writes a macro call among the includes bare' do
      expect(CFixtures.test_file( 'TEST_PARTIAL_ALL_MODULE(calc)', preamble: :partials )).to eq( PARTIALS_TEST_PREAMBLE + "void setUp(void) {}\nvoid tearDown(void) {}\n#include TEST_PARTIAL_ALL_MODULE(calc)\n" )
    end

    it 'opens with the Ceedling header and an empty setUp() and tearDown() for :partials' do
      expect(CFixtures.test_file( preamble: :partials )).to eq( "#include \"unity.h\"\n#include \"ceedling.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n" )
    end

    it 'spells :partials as the Unity preamble with the Ceedling header after its first line' do
      expect(CFixtures.test_file( 'a.h', body: "x\n", preamble: :partials )).to eq( UNITY_TEST_PREAMBLE.sub( "\n", "\n#include \"ceedling.h\"\n" ) + "#include \"a.h\"\nx\n" )
    end

    it 'opens with nothing for :none' do
      expect(CFixtures.test_file( 'a.h', 'b.h', preamble: :none )).to eq( "#include \"a.h\"\n#include \"b.h\"\n" )
    end

    it 'is empty for :none with nothing else' do
      expect(CFixtures.test_file( preamble: :none )).to eq( '' )
    end

    it 'refuses a preamble it does not know' do
      expect { CFixtures.test_file( preamble: :other ) }.to raise_error( ArgumentError, /other/ )
    end

    it 'returns text a spec may change' do
      expect(CFixtures.test_file( 'a.h' )).to_not be_frozen
    end
  end

  describe '.guarded_header' do
    it 'wraps one line in its guard' do
      expect(CFixtures.guarded_header( 'FOO_H', 'int foo(void);' )).to eq( "#ifndef FOO_H\n#define FOO_H\nint foo(void);\n#endif\n" )
    end

    it 'keeps each line in order with one newline after it' do
      expect(CFixtures.guarded_header( 'A_H', 'int a;', 'int b;' )).to eq( "#ifndef A_H\n#define A_H\nint a;\nint b;\n#endif\n" )
    end

    it 'gives a line that ends in a newline no second one' do
      expect(CFixtures.guarded_header( 'A_H', "int a;\n", 'int b;' )).to eq( "#ifndef A_H\n#define A_H\nint a;\nint b;\n#endif\n" )
    end

    it 'passes a multi-line string through as given' do
      expect(CFixtures.guarded_header( 'A_H', "int a;\nint b;\n" )).to eq( "#ifndef A_H\n#define A_H\nint a;\nint b;\n#endif\n" )
    end

    it 'keeps a blank line after a line that ends in two newlines' do
      expect(CFixtures.guarded_header( 'A_H', "int a;\n\n" )).to eq( "#ifndef A_H\n#define A_H\nint a;\n\n#endif\n" )
    end

    it 'writes an empty line as a blank line' do
      expect(CFixtures.guarded_header( 'A_H', '' )).to eq( "#ifndef A_H\n#define A_H\n\n#endif\n" )
    end

    it 'writes nothing between the guard lines for no lines' do
      expect(CFixtures.guarded_header( 'A_H' )).to eq( "#ifndef A_H\n#define A_H\n#endif\n" )
    end

    it 'names the guard after #endif with endif_comment' do
      expect(CFixtures.guarded_header( 'A_H', 'int a;', endif_comment: true )).to eq( "#ifndef A_H\n#define A_H\nint a;\n#endif // A_H\n" )
    end

    it 'names the guard after #endif with endif_comment and no lines' do
      expect(CFixtures.guarded_header( 'A_H', endif_comment: true )).to eq( "#ifndef A_H\n#define A_H\n#endif // A_H\n" )
    end
  end

  describe '.module_source' do
    it 'includes the header, then writes each line' do
      expect(CFixtures.module_source( 'foo.h', 'int foo_read(void) { return 1; }' )).to eq( "#include \"foo.h\"\nint foo_read(void) { return 1; }\n" )
    end

    it 'includes each header of an Array in order' do
      expect(CFixtures.module_source( ['a.h', 'b.h'], 'int x;' )).to eq( "#include \"a.h\"\n#include \"b.h\"\nint x;\n" )
    end

    it 'includes nothing for nil' do
      expect(CFixtures.module_source( nil, 'int x;' )).to eq( "int x;\n" )
    end

    it 'includes nothing for an empty Array' do
      expect(CFixtures.module_source( [], 'int x;' )).to eq( "int x;\n" )
    end

    it 'gives a line that ends in a newline no second one' do
      expect(CFixtures.module_source( 'a.h', "int x;\n", 'int y;' )).to eq( "#include \"a.h\"\nint x;\nint y;\n" )
    end

    it 'is only the include with no lines' do
      expect(CFixtures.module_source( 'a.h' )).to eq( "#include \"a.h\"\n" )
    end

    it 'is empty for no header and no lines' do
      expect(CFixtures.module_source( nil )).to eq( '' )
    end

    it 'writes a macro call among the headers bare' do
      expect(CFixtures.module_source( 'TEST_PARTIAL_ALL_MODULE(calc)' )).to eq( "#include TEST_PARTIAL_ALL_MODULE(calc)\n" )
    end
  end

  describe '.mockable_header' do
    it 'declares a bare name as an int function of no arguments' do
      expect(CFixtures.mockable_header( 'foo_read' )).to eq( "int foo_read(void);\n" )
    end

    it 'declares each name in order' do
      expect(CFixtures.mockable_header( 'a', 'b' )).to eq( "int a(void);\nint b(void);\n" )
    end

    it 'ends a whole prototype with a semicolon only' do
      expect(CFixtures.mockable_header( 'void Gpt_StartTimer(void)' )).to eq( "void Gpt_StartTimer(void);\n" )
    end

    it 'mixes names and whole prototypes' do
      expect(CFixtures.mockable_header( 'a', 'void b(int x)' )).to eq( "int a(void);\nvoid b(int x);\n" )
    end

    it 'is empty for no functions' do
      expect(CFixtures.mockable_header).to eq( '' )
    end

    it 'adds no guard' do
      expect(CFixtures.mockable_header( 'a' )).to_not include( '#' )
    end
  end

  describe '.c_module' do
    it 'returns the header, then the source, under their stem' do
      expect(CFixtures.c_module( 'src/foo', 'foo' ).to_a).to eq( [
        ['src/foo.h', "int foo(void);\n"],
        ['src/foo.c', "#include \"foo.h\"\nint foo(void) { return 0; }\n"]
      ] )
    end

    it 'declares and defines a function with no #include when told not to' do
      expect(CFixtures.c_module( 'app/src/main', 'main', include_header: false )).to eq( {
        'app/src/main.h' => "int main(void);\n",
        'app/src/main.c' => "int main(void) { return 0; }\n"
      } )
    end

    it 'returns each value the functions return' do
      expect(CFixtures.c_module( 'a', 'x', 'y', value: 7 )['a.c']).to eq( "#include \"a.h\"\nint x(void) { return 7; }\nint y(void) { return 7; }\n" )
    end

    it 'declares each function in the header' do
      expect(CFixtures.c_module( 'a', 'x', 'y' )['a.h']).to eq( "int x(void);\nint y(void);\n" )
    end

    it 'guards the header when it has a guard' do
      expect(CFixtures.c_module( 'a', 'x', guard: 'A_H' )['a.h']).to eq( "#ifndef A_H\n#define A_H\nint x(void);\n#endif\n" )
    end

    it 'guards a header with no functions' do
      expect(CFixtures.c_module( 'a', guard: 'A_H' )['a.h']).to eq( "#ifndef A_H\n#define A_H\n#endif\n" )
    end

    it 'includes the header by its base name only' do
      expect(CFixtures.c_module( 'deep/dir/mod', 'm' )['deep/dir/mod.c']).to start_with( "#include \"mod.h\"\n" )
    end

    it 'includes no header when told not to' do
      expect(CFixtures.c_module( 'a', 'x', include_header: false )['a.c']).to eq( "int x(void) { return 0; }\n" )
    end

    it 'writes an empty source for no functions and no include' do
      expect(CFixtures.c_module( 'a', include_header: false )).to eq( { 'a.h' => '', 'a.c' => '' } )
    end

    it 'refuses a whole prototype, since it defines each function by its name' do
      expect { CFixtures.c_module( 'a', 'void f(void)' ) }.to raise_error( ArgumentError, /void f\(void\)/ )
    end

    it 'refuses any function name that is not a C identifier' do
      expect { CFixtures.c_module( 'a', 'void f' ) }.to raise_error( ArgumentError, /void f/ )
      expect { CFixtures.c_module( 'a', '7seg' ) }.to raise_error( ArgumentError, /7seg/ )
    end
  end

  describe '.partials_module' do
    it 'returns the header, then the source, under their stem' do
      expect(CFixtures.partials_module( 'src/engine', prototypes: ['int run(void)'], source: ['int run(void) { return 1; }'] ).to_a).to eq( [
        ['src/engine.h', "#ifndef ENGINE_H\n#define ENGINE_H\nint run(void);\n#endif\n"],
        ['src/engine.c', "#include \"engine.h\"\nint run(void) { return 1; }\n"]
      ] )
    end

    it 'names the guard from the base name in capitals' do
      expect(CFixtures.partials_module( 'x/y/hw_port', prototypes: [], source: [] )['x/y/hw_port.h']).to start_with( "#ifndef HW_PORT_H\n#define HW_PORT_H\n" )
    end

    it 'spells each character that is not a letter or digit as an underscore' do
      expect(CFixtures.partials_module( 'a-b.c', prototypes: [], source: [] )['a-b.c.h']).to start_with( "#ifndef A_B_C_H\n#define A_B_C_H\n" )
    end

    it 'declares each prototype with a semicolon, in order' do
      expect(CFixtures.partials_module( 'm', prototypes: ['int a(void)', 'void b(int x)'], source: [] )['m.h']).to eq( "#ifndef M_H\n#define M_H\nint a(void);\nvoid b(int x);\n#endif\n" )
    end

    it 'writes nothing between the guard lines for no prototypes' do
      expect(CFixtures.partials_module( 'm', prototypes: [], source: [] )['m.h']).to eq( "#ifndef M_H\n#define M_H\n#endif\n" )
    end

    it 'includes the header by its base name before the source lines' do
      expect(CFixtures.partials_module( 'deep/m', prototypes: [], source: ['int a;', "int b;\n"] )['deep/m.c']).to eq( "#include \"m.h\"\nint a;\nint b;\n" )
    end

    it 'refuses a file name that would start its guard with a digit' do
      expect { CFixtures.partials_module( 'src/7seg', prototypes: [], source: [] ) }.to raise_error( ArgumentError, /7seg/ )
    end

    it 'takes a multi-line string as the source' do
      expect(CFixtures.partials_module( 'm', prototypes: [], source: "int a;\nint b;\n" )['m.c']).to eq( "#include \"m.h\"\nint a;\nint b;\n" )
    end
  end

  describe 'with fuzzed names and lines' do
    # Each line is given bare, ending in its newline, or ending in a blank line too. The first
    # two spell the same text.
    it 'wraps a guarded header\'s lines in its guard, each in order with one newline' do
      fuzz.each_run do
        name  = guard
        bare  = Array.new( random.rand( 0..5 ) ) { line.sub( /\n+\z/, '' ) }
        ends  = bare.map { ['', "\n", "\n\n"].sample( random: random ) }
        given = bare.zip( ends ).map { |item, tail| item + tail }
        text  = bare.zip( ends ).map { |item, tail| item + (tail == "\n\n" ? tail : "\n") }.join

        expect(CFixtures.guarded_header( name, *given )).to eq( "#ifndef #{name}\n#define #{name}\n" + text + "#endif\n" ), "for the lines #{given.inspect}"
      end
    end

    it 'names the guard on the #endif line only when asked to' do
      fuzz.each_run do
        name  = guard
        lines = Array.new( random.rand( 0..3 ) ) { line }

        expect(CFixtures.guarded_header( name, *lines, endif_comment: true )).to end_with( "#endif // #{name}\n" )
        expect(CFixtures.guarded_header( name, *lines, endif_comment: true ).delete_suffix( "#endif // #{name}\n" )).to eq( CFixtures.guarded_header( name, *lines ).delete_suffix( "#endif\n" ) )
      end
    end

    it 'builds a test file of its preamble, one include per name in order, then its body' do
      fuzz.each_run do
        names    = Array.new( random.rand( 0..5 ) ) { header_name }
        body     = Array.new( random.rand( 0..3 ) ) { line }.join
        preamble = [:unity, :partials, :none].sample( random: random )
        head     = { unity: UNITY_TEST_PREAMBLE, partials: PARTIALS_TEST_PREAMBLE + "void setUp(void) {}\nvoid tearDown(void) {}\n", none: '' }[preamble]

        expect(CFixtures.test_file( *names, body: body, preamble: preamble )).to eq( head + names.map { |name| CFixtures.include_line( name ) }.join + body ), "for #{preamble} #{names.inspect}"
      end
    end

    it 'quotes exactly the names that are neither system headers nor macro calls' do
      fuzz.each_run do
        macro  = "#{word.upcase}(#{header_name})"
        system = "<#{header_name}>"
        plain  = header_name

        expect(CFixtures.include_line( plain )).to eq( "#include \"#{plain}\"\n" )
        expect(CFixtures.include_line( system )).to eq( "#include #{system}\n" )
        expect(CFixtures.include_line( macro )).to eq( "#include #{macro}\n" )
      end
    end

    # Lines are given as in the guarded header's property above
    it 'includes each header of a module source in order before its lines' do
      fuzz.each_run do
        headers = Array.new( random.rand( 0..3 ) ) { header_name }
        bare    = Array.new( random.rand( 0..3 ) ) { line.sub( /\n+\z/, '' ) }
        ends    = bare.map { ['', "\n", "\n\n"].sample( random: random ) }
        given   = bare.zip( ends ).map { |item, tail| item + tail }
        text    = bare.zip( ends ).map { |item, tail| item + (tail == "\n\n" ? tail : "\n") }.join

        expect(CFixtures.module_source( headers, *given )).to eq( headers.map { |name| CFixtures.include_line( name ) }.join + text )
        expect(CFixtures.module_source( headers.first, *given )).to eq( ( headers.first.nil? ? '' : CFixtures.include_line( headers.first ) ) + text )
      end
    end

    it 'returns a header and source that name each other, for any stem' do
      fuzz.each_run do
        stem      = ['', 'src/', 'a/b/', 'x-y/'].sample( random: random ) + word
        functions = Array.new( random.rand( 0..3 ) ) { word }.grep( /\A[A-Za-z_]/ )
        files     = CFixtures.c_module( stem, *functions )

        expect(files.keys).to eq( ["#{stem}.h", "#{stem}.c"] )
        expect(files["#{stem}.c"]).to start_with( "#include \"#{File.basename( stem )}.h\"\n" )
        functions.each do |name|
          expect(files["#{stem}.h"]).to include( "int #{name}(void);\n" )
          expect(files["#{stem}.c"]).to include( "int #{name}(void) { return 0; }\n" )
        end
      end
    end

    it 'guards a Partial module header by a C identifier, or refuses a name that starts with a digit' do
      fuzz.each_run do
        stem = ['', 'src/', 'a b/'].sample( random: random ) + header_name

        if File.basename( stem ).match?( /\A\d/ )
          expect { CFixtures.partials_module( stem, prototypes: [], source: [] ) }.to raise_error( ArgumentError ), "for the stem #{stem.inspect}"
        else
          first = CFixtures.partials_module( stem, prototypes: [], source: [] )["#{stem}.h"].lines.first( 2 )
          expect(first[0]).to match( /\A#ifndef [A-Z_][A-Z0-9_]*\n\z/ ), "for the stem #{stem.inspect}"
          expect(first[1]).to eq( first[0].sub( 'ifndef', 'define' ) )
        end
      end
    end
  end
end
