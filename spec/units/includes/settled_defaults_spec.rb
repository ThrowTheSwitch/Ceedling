# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/includes/settled_defaults'

describe SettledDefaults do
  def guarded(body) = "#ifndef FOO_H\n#define FOO_H\n#{body}#endif\n"

  describe '.in' do
    it 'gives a default that the copy holds outright, and never the include guard' do
      header = guarded( "#ifndef BUF\n#define BUF 16\n#endif\n#define PLAIN 1\n" )
      expect( described_class.in( header, guarded( "\n#define BUF 16\n#define PLAIN 1\n" ) ) ).to eq( { 'BUF' => '16' } )
    end

    it 'gives none that the copy still leaves open, or that it lacks' do
      header = guarded( "#ifndef BUF\n#define BUF 16\n#endif\n" )
      expect( described_class.in( header, header ) ).to eq( {} )
      expect( described_class.in( header, guarded( '' ) ) ).to eq( {} )
    end

    {
      'defined with parentheses'     => "#if !defined(BUF)\n#define BUF 16\n#endif\n",
      'defined with a space'         => "#if ! defined ( BUF )\n#define BUF 16\n#endif\n",
      'defined without parentheses'  => "#if FAST && !defined BUF\n#define BUF 16\n#endif\n",
      '#elif'                        => "#if FAST\n#elif !defined(BUF)\n#define BUF 16\n#endif\n",
      'blanks within the directives' => "  #  ifndef\tBUF\n #\tdefine BUF 16\n#endif\n",
      'a condition over two lines'   => "#if FAST && \\\n  !defined(BUF)\n#define BUF 16\n#endif\n"
    }.each do |form, text|
      it "reads a default tested by #{form}" do
        expect( described_class.in( text, "#define BUF 16\n" ) ).to eq( { 'BUF' => '16' } )
      end
    end

    it 'passes over a test for a macro that is defined' do
      expect( described_class.in( "#if defined(BUF)\n#define BUF 16\n#endif\n", "#define BUF 16\n" ) ).to eq( {} )
    end

    it 'passes over what comments and strings hold' do
      header = "/*\n#ifndef BUF\n*/\n// \\\n#ifndef BUF\nconst char *s = \"\\\n#ifndef BUF\";\n"
      expect( described_class.in( header, "#define BUF 16\n" ) ).to eq( {} )
    end

    it 'reads text in any encoding' do
      expect( described_class.in( "// caf\xE9\n#ifndef BUF\n#define BUF 16\n#endif\n", "#define BUF 16 // \u00e9\n" ) ).to eq( { 'BUF' => '16' } )
    end
  end

  describe '.definitions' do
    def definitions(text, macro) = described_class.definitions( described_class.directives( text ), macro )

    it 'gives each value once, without comments, on one line' do
      text = "#define BUF 16 /* why */\n#define BUF   16\n#define BUF (8 + \\\n  8) // more\n"
      expect( definitions( text, 'BUF' ) ).to eq( ['16', '(8 + 8)'] )
    end

    it 'gives an empty value for a macro defined as nothing' do
      expect( definitions( "#define BUF\n", 'BUF' ) ).to eq( [''] )
    end

    # A preprocessor puts one blank in a comment's place
    it 'keeps a name apart from a value that only a comment divides from it' do
      expect( definitions( "#define BUF/* bytes */16\n", 'BUF' ) ).to eq( ['16'] )
    end

    it 'keeps a string value whole' do
      expect( definitions( "#define NAME \"a // b\"\n", 'NAME' ) ).to eq( ['"a // b"'] )
      expect( definitions( "#define NAME \"ab\\\ncd\" \\\r\n\"e\"\n", 'NAME' ) ).to eq( ['"abcd" "e"'] )
      expect( definitions( "#define NAME   \"a  b\"   \"c\"\n", 'NAME' ) ).to eq( ['"a  b" "c"'] )
    end

    it 'passes over a longer name, a use, and a macro with parameters' do
      expect( definitions( "#define BUFFER 1\n#define X BUF\nint a[BUF];\n#define BUF(x) x\n", 'BUF' ) ).to eq( [] )
    end

    it 'gives only what follows the last #undef of the macro' do
      expect( definitions( "#define BUF 1\n#undef BUF\n#define BUF 2\n#undef BUFFER\n", 'BUF' ) ).to eq( ['2'] )
      expect( definitions( "#define BUF 1\n#undef BUF\n", 'BUF' ) ).to eq( [] )
    end
  end

  describe '.undefined?' do
    it 'finds an #undef of that macro alone' do
      expect( described_class.undefined?( " # undef BUF\n", 'BUF' ) ).to be true
      expect( described_class.undefined?( "#undef BUFFER\n#define BUF 1\n", 'BUF' ) ).to be false
    end
  end

  describe '.parts' do
    it 'splits the directives at each #include, by any path and in either form, and names its file' do
      ['#include "foo.h"', '#import "foo.h"', '# include <hal/foo.h>', '#include "..\\hal\\foo.h"'].each do |include|
        expect( described_class.parts( "#define A 1\n#{include}\n#define B\n" ) ).to eq( [["#define A 1\n", 'foo.h'], ["#{include}\n#define B\n", nil]] )
      end
    end

    it 'marks an #include whose file a macro names' do
      expect( described_class.parts( "#define A 1\n#include NEXT\n" ) ).to eq( [["#define A 1\n", :unnamed], ["#include NEXT\n", nil]] )
    end

    it 'gives the whole where nothing is included' do
      expect( described_class.parts( "#include_next <a.h>\n#includes B\n" ) ).to eq( [["#include_next <a.h>\n#includes B\n", nil]] )
    end
  end

  describe '.same?' do
    it 'compares values without their blanks' do
      expect( described_class.same?( '(a,b) ((a)+(b))', '(a, b) ((a) + (b))' ) ).to be true
      expect( described_class.same?( '16', '160' ) ).to be false
    end

    it 'compares numbers by value, however they are written' do
      ['(16)', '( (16) )', '16U', '16ul', '0x10', '020'].each { |value| expect( described_class.same?( value, '16' ) ).to be( true ), value }
      ['(16) + 1', '(1)(6)', '16.0', '09', '-16'].each { |value| expect( described_class.same?( value, '16' ) ).to be( false ), value }
    end

    it 'compares the blanks inside a string' do
      expect( described_class.same?( '"a  b"', '"a b"' ) ).to be false
      expect( described_class.same?( "\"a b\"\" \xB0\"".b, "( \"a b\" \" \xB0\" )".b ) ).to be true
    end

    it 'tells apart values that are not numbers' do
      expect( described_class.same?( 'SMALL', 'LARGE' ) ).to be false
    end
  end

  # Headers with defaults written in random ways among text that only looks like them. The copy
  # holds a random part of the defaults outright, as preprocessing leaves them.
  describe 'over random headers' do
    let(:fuzz) { Fuzz.new( seed_var: 'SETTLED_DEFAULTS_FUZZ_SEED', seed: 1226, runs_var: 'SETTLED_DEFAULTS_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    def blank = ['', ' ', "\t", '  '].sample( random: random )

    def gap = [' ', "\t", '  '].sample( random: random )

    def noise(name)
      return [
        "// #ifndef #{name}\n", "/*\n#ifndef #{name}\n#define #{name} 0\n*/\n", "static const char *s = \"#ifndef #{name}\";\n",
        "#define USE_#{name} #{name}\n", "int #{name.downcase};\n", "#undef #{name}\n", ''
      ].sample( random: random )
    end

    def default(name, value)
      test = ["#{blank}##{blank}ifndef#{gap}#{name}", "##{blank}if#{gap}!#{blank}defined#{blank}(#{blank}#{name}#{blank})", "#if A && \\\n!defined #{name}"].sample( random: random )
      return "#{test}\n#{blank}##{blank}define#{gap}#{name}#{gap}#{value}#{[' // note', ' /* note */', ''].sample( random: random )}\n#endif\n"
    end

    it 'gives just the defaults that the copy holds outright' do
      fuzz.each_run do
        macros = Array.new( random.rand( 5 ) ) { |n| ["M#{n}_BUF", random.rand( 100 ).to_s] }.to_h
        header = macros.map { |name, value| noise( name ) + default( name, value ) + noise( name ) }.join
        kept   = macros.select { random.rand( 2 ).zero? }
        copy   = macros.map { |name, value| kept.key?( name ) ? "#define #{name} #{value}\n" : default( name, value ) }.shuffle( random: random ).join

        expect( described_class.in( header, copy ) ).to eq( kept )
      end
    end
  end
end
