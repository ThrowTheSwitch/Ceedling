# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'timeout'
require 'ceedling/includes/mock_header_copy'

describe MockHeaderCopy do
  def guarded(body, name = 'FOO_H') = "#ifndef #{name}\n#define #{name}\n#{body}#endif\n"

  describe '.leaves_bodies_out?' do
    it 'is true where CMock turned an inline function into a declaration' do
      expect( described_class.leaves_bodies_out?( "static inline int f(void) { return 1; }\n", "int f(void);\n" ) ).to be true
    end

    # A project can name a macro of its own for `static inline`
    it 'is true for a function declared in any words' do
      expect( described_class.leaves_bodies_out?( "FORCE_INLINE int f(void) { return 1; }\n", "int f(void);\n" ) ).to be true
    end

    it 'is false where the copy has all but the comments' do
      header = "/* { */\ntypedef struct { int a; } a_t; // {\n#define OPEN \"{\"\nint f(void);\n"
      copy   = "\ntypedef struct { int a; } a_t; \n#define OPEN \"{\"\nint f(void);\n"
      expect( described_class.leaves_bodies_out?( header, copy ) ).to be false
    end

    it 'reads text in any encoding' do
      expect( described_class.leaves_bodies_out?( "// caf\xE9\nint x;\n", "int x;\n".encode( 'UTF-16LE' ).b ) ).to be false
    end
  end

  describe '.functions_dropped' do
    it 'gives a function whose body the copy lacks, declared there or not' do
      header = "extern inline int f(void) { return 1; }\nstatic inline int g(int x)\n{\n  return x;\n}\nint h(void);\n"
      expect( described_class.functions_dropped( header, "extern int f(void);\nint h(void);\n", '' ) ).to eq( %w[f g] )
    end

    it 'gives none that the copy has with its body' do
      text = "static inline int f(void) { return 1; }\n"
      expect( described_class.functions_dropped( text, text, '' ) ).to eq( [] )
    end

    it 'reads past attributes on either side, and a parameter that is a function pointer' do
      header = "extern inline __attribute__((gnu_inline)) int f(int (*cb)(int), int n) __attribute__((always_inline, pure)) { return cb( n ); }\n"
      expect( described_class.functions_dropped( header, '', '' ) ).to eq( %w[f] )
    end

    it 'passes over what only looks like a definition' do
      header = "// int a(void) {\n/* int b(void) { */\nconst char *s = \"int c(void) {\";\nstruct d { int (*e)(void); };\n" \
               "static inline void f(int x) { if (x) { g(x); } while (x) { x--; } for (;;) { } switch (x) { } }\n"
      expect( described_class.functions_dropped( header, '', '' ) ).to eq( %w[f] )
    end

    # CMock writes the function out, and an FFF fake hands its name to a macro
    it 'gives none that the mock supplies' do
      header = "extern inline int f(void) { return 1; }\n"
      ["#include \"mock_f.h\"\nint f(void)\n{\n}\n", "DEFINE_FAKE_VALUE_FUNC(int, f, void);\n", "DEFINE_FAKE_VOID_FUNC(f);\n"].each do |mock|
        expect( described_class.functions_dropped( header, '', mock ) ).to eq( [] ), mock
      end
      expect( described_class.functions_dropped( header, '', "#include \"f.h\"\nstatic const char* CMockString_f = \"f\";\nint g_f(int f_g)\n{\n}\n" ) ).to eq( %w[f] )
    end

    # A header can declare a function after another whose parameter has its name
    it "gives a function that only a parameter of another mock shares its name with" do
      header = "extern inline int f(void) { return 1; }\n"
      ["int g(int a, int f)\n{\n}\n", "int g(int f, int a)\n{\n}\n", "DEFINE_FAKE_VALUE_FUNC(int, g, int);\nint a = (f);\n"].each do |mock|
        expect( described_class.functions_dropped( header, '', mock ) ).to eq( %w[f] ), mock
      end
    end

    it 'gives a function once that the header defines in two branches' do
      header = "#ifdef FAST\nstatic inline int f(void) { return 1; }\n#else\nstatic inline int f(void) { return 0; }\n#endif\n"
      expect( described_class.functions_dropped( header, "int f(void);\n", '' ) ).to eq( ['f'] )
    end

    it 'keeps a name apart from a type that only a comment divides from it, in any encoding' do
      expect( described_class.functions_dropped( "static inline int/* caf\xE9 */f(void) { return 0; }\n", '', '' ) ).to eq( ['f'] )
    end

    it 'reads the source of a mock in any encoding' do
      expect( described_class.functions_dropped( "extern inline int f(void) { return 1; }\n", '', "// caf\xE9\nint f(void)\n{\n}\n" ) ).to eq( [] )
    end

    # A header can hold a long table that no function follows
    it 'reads a long run of parentheses in little time' do
      text = "static int t = f(#{'(1,' * 20_000}\n"
      expect { Timeout.timeout( 5 ) { described_class.functions_dropped( text, '', '' ) } }.not_to raise_error
    end
  end

  # Functions declared in random words and spacing, some of which the copy keeps whole
  describe '.functions_dropped over random headers' do
    let(:fuzz) { Fuzz.new( seed_var: 'DROPPED_FUNCTIONS_FUZZ_SEED', seed: 1227, runs_var: 'DROPPED_FUNCTIONS_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    def pick(*texts) = texts.sample( random: random )

    def function(name)
      words  = pick( 'extern inline', 'static inline', 'FORCE_INLINE', '__attribute__((gnu_inline)) extern inline', '' )
      params = pick( 'void', '', 'int a, char b', 'int (*cb)(int, char), void *p', 'int a[2]' )
      after  = pick( '', ' ', "\n", ' __attribute__((pure)) ', " /* { */ " )
      body   = pick( ' return 0; ', ' if (1) { return 2; } return 3; ', " const char *s = \"}\"; return s[0]; ", "\n  while (0) { }\n" )
      return "#{words}#{pick( ' ', "\n" )}int#{pick( ' ', " *", "\n" )}#{name}#{pick( '', ' ' )}(#{params})#{after}{#{body}}\n"
    end

    # What CMock or FFF writes for a function, amid the strings and longer names that hold it too
    def supplied(name) = pick( "int #{name}(int a)\n{\n}\n", "int* #{name} (void)\n{\n}\n", "DEFINE_FAKE_VALUE_FUNC(int, #{name}, int);\n", "DEFINE_FAKE_VOID_FUNC(#{name});\n" )
    def aside(name)    = pick( "static const char* CMockString_#{name} = \"#{name}\";\n", "void #{name}_CMockExpect(int line);\n", "#include \"#{name}.h\"\n", '' )

    it 'gives just the functions that lost their bodies and that no mock supplies' do
      fuzz.each_run do
        names   = Array.new( random.rand( 6 ) ) { |n| "fn_#{n}" }
        bodies  = names.to_h { |name| [name, function( name )] }
        dropped = names.select { random.rand( 2 ).zero? }
        header  = bodies.map { |name, text| pick( "int #{name}_other(void);\n", "// #{name}(void) {\n", "#define M_#{name}(x) x\n", '' ) + text }.join
        copy    = names.map { |name| dropped.include?( name ) ? pick( "int #{name}(void);\n", '' ) : bodies[name] }.join

        mocked  = names.select { random.rand( 3 ).zero? }
        mock    = names.map { |name| aside( name ) + ( mocked.include?( name ) ? supplied( name ) : '' ) }.join

        expect( described_class.functions_dropped( header, copy, mock ) ).to eq( dropped - mocked )
      end
    end
  end

  describe '.shares_guard?' do
    it 'is true for one guard in both' do
      expect( described_class.shares_guard?( "// why\n#{guarded( "int f(void);\n" )}", guarded( "int f(void);\n" ) ) ).to be true
    end

    it 'is false for two guards, one alone, or none' do
      expect( described_class.shares_guard?( guarded( '' ), guarded( '', 'OTHER_H' ) ) ).to be false
      expect( described_class.shares_guard?( "#pragma once\n", guarded( '' ) ) ).to be false
      expect( described_class.shares_guard?( "#pragma once\n", "#pragma once\n" ) ).to be false
    end
  end
end
