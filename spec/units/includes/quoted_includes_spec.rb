# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/includes/quoted_includes'

describe QuotedIncludes do
  # Each form a compiler accepts, and what only looks like one
  found = {
    %(#include "a.h")                         => ['a.h'],
    %(#include"a.h")                          => ['a.h'],
    %( \t# include\t"b/a.h" // why)           => ['b/a.h'],
    %(#include /* why */ "a.h")               => ['a.h'],
    %(/* why */ #include "a.h")               => ['a.h'],
    %(/* two\nlines */ #include "a.h")        => ['a.h'],
    %(#include \\\n  "a.h")                   => ['a.h'],
    %(#include \\\r\n  "a.h"\r\n)             => ['a.h'],
    %(#include "a b.h"\n#include "a b.h")     => ['a b.h'],
    %(int x; // it's\n#include "a.h")         => ['a.h'],
    %(#error don't\n#include "a.h")           => ['a.h'],
    %(char c = '"';\n#include "a.h")          => ['a.h'],
    %(#if 0\n#include "a.h"\n#endif)          => ['a.h'],
    %(\uFEFF#include "a.h")                   => ['a.h'],
    %(\uFEFF/* why */ #include "a.h")         => ['a.h'],
    %(#import "a.h")                          => ['a.h'],
    %(%:include "a.h")                        => ['a.h'],
    %( %: include "a.h")                      => ['a.h'],
    %(#error Don't add lib/*.h\n#include "a.h")      => ['a.h'],
    %(#if 0\nsay "lib/*.h\n#endif\n#include "a.h")   => ['a.h'],
    %(char* s = "a\\\r\nb"; /* c */\n#include "a.h") => ['a.h'],
    %(char* s = "a\\\r\n/*";\n#include "a.h")       => ['a.h'],
    %(#include <a.h>)                         => [],
    %(// #include "a.h")                      => [],
    %(// why \\\n#include "a.h")              => [],
    %(/*\n#include "a.h"\n*/)                 => [],
    %(/*\n#include "a.h"\n)                   => [],
    %(int x; #include "a.h")                  => [],
    %(#include_next "a.h")                    => [],
    %(#includes "a.h")                        => [],
    %(int x;\n\uFEFF#include "a.h")           => [],
    %(#embed "a.h")                           => [],
    %(#include "a.h)                          => [],
    %(const char* s = "\\\n#include \\"a.h\\"";) => [],
    ''                                        => []
  }.freeze

  describe '.paths' do
    found.each do |text, paths|
      it "finds #{paths.inspect} in #{text.inspect}" do
        expect( described_class.paths( text ) ).to eq( paths )
      end
    end

    it 'leaves out what a __has_include asks for' do
      expect( described_class.paths( %(#if __has_include("a.h")\n#endif) ) ).to eq( [] )
    end

    # Legacy C is often in an 8-bit encoding
    it 'reads text in any encoding, and gives each path as UTF-8' do
      expect( described_class.paths( "// caf\xE9\n#include \"\u00E9.h\"\n".b ) ).to eq( ["\u00E9.h"] )
    end
  end

  describe '.unquoted?' do
    [%(#include BOARD), %(# include /* why */ BOARD), %(#include_next <a.h>), %(#include "a.h"\n#include BOARD), %(%:include BOARD),
     %(#import BOARD), %(#embed BLOB), %(\uFEFF#include BOARD), %(#if __has_include( BOARD )), %(#if __has_embed(BLOB))].each do |text|
      it("is true for #{text.inspect}") { expect( described_class.unquoted?( text ) ).to be true }
    end

    [%(#include "a.h"\n#include <b.h>), %(// #include BOARD), %(/*\n#include BOARD\n*/), %(#define include_board 1),
     %(#ifdef __has_include), %(#if __has_include("a.h") || __has_include(<b.h>)), ''].each do |text|
      it("is false for #{text.inspect}") { expect( described_class.unquoted?( text ) ).to be false }
    end
  end

  describe '.respell' do
    def respell(text) = described_class.respell( text ) { |path| "x/#{path}" }

    it 'replaces the path of each #include, and nothing around it' do
      expect( respell( %(  # include /* a */ "a.h" // "b.h"\r\nint x;\r\n) ) ).to eq( %(  # include /* a */ "x/a.h" // "b.h"\r\nint x;\r\n) )
    end

    it 'replaces each path a __has_include asks for' do
      expect( respell( %(#if __has_include("a.h") && !__has_include ( "b.h" ) || __has_include(<c.h>)\n) ) )
        .to eq( %(#if __has_include("x/a.h") && !__has_include ( "x/b.h" ) || __has_include(<c.h>)\n) )
    end

    it 'replaces the path in each other form that looks for a file' do
      expect( respell( %(#import "a.h"\n%:include "b.h"\n#embed "c.bin"\n#if __has_embed("d.bin")\n) ) )
        .to eq( %(#import "x/a.h"\n%:include "x/b.h"\n#embed "x/c.bin"\n#if __has_embed("x/d.bin")\n) )
    end

    it 'keeps a byte order mark ahead of the first line' do
      expect( respell( %(\uFEFF#include "a.h"\n) ) ).to eq( %(\uFEFF#include "x/a.h"\n).b )
    end

    it 'leaves comments, strings and other directives alone' do
      text = %(// #include "a.h"\n/* __has_include("a.h") */\nchar* s = "#include";\n#include <a.h>\n#line 3 "a.h"\n)
      expect( respell( text ) ).to eq( text )
    end

    # A block's text holds backslashes on Windows, which must not read as group references
    it 'takes the new path literally' do
      expect( described_class.respell( %(#include "a.h") ) { '\\0\\1' } ).to eq( %(#include "\\0\\1") )
    end

    it 'keeps bytes of any encoding' do
      expect( respell( "// caf\xE9\n#include \"a.h\"\n".b ) ).to eq( "// caf\xE9\n#include \"x/a.h\"\n".b )
    end
  end

  context 'with text that is not valid UTF-8' do
    let(:text) { "// caf\xE9\n#include \"\u00E9.h\"\n" }

    it 'reads it, whatever encoding it claims' do
      expect( described_class.paths( text ) ).to eq( ["\u00E9.h"] )
      expect( described_class.respell( text ) { 'a.h' } ).to eq( "// caf\xE9\n#include \"a.h\"\n".b )
    end

    it 'gives the block each path as UTF-8, and takes one back beside its other bytes' do
      given = nil
      expect( described_class.respell( text.b ) { |path| ( given = path ) && "\u00FC/a.h" } ).to eq( "// caf\xE9\n#include \"\u00FC/a.h\"\n".b )
      expect( given ).to eq( "\u00E9.h" )
    end
  end

  # Quotes and comments that end where they seem not to, or run on where they seem to end
  {
    %(#include\f"a.h")                     => ['a.h'],
    %(// why \\\r\n#include "a.h")         => [],
    %(char* s = "\\" /* ";\n#include "a.h") => ['a.h'],
    %(int c = '\\'/*';\n#include "a.h")    => ['a.h'],
    %(#error say "\n#include "a.h")        => ['a.h'],
    %(#include "a.h\nchar* s = "b";)       => []
  }.each do |text, paths|
    it("finds #{paths.inspect} in #{text.inspect}") { expect( described_class.paths( text ) ).to eq( paths ) }
  end

  { '#include board' => true, '#include _BOARD' => true, 'int x; #include BOARD' => false }.each do |text, answer|
    it("says #{answer} of a macro in #{text.inspect}") { expect( described_class.unquoted?( text ) ).to be answer }
  end

  it 'leaves a path that ends on another line, and a macro whose name ends in __has_include' do
    text = %(#if __has_include("a.h\n")\n#if my__has_include("a.h")\n)
    expect( described_class.respell( text ) { 'x' } ).to eq( text )
  end

  # A regular expression can take a time that grows with the square of its input, or worse
  it 'reads a long file of openings that never close in linear time' do
    text   = "#{%q(don't "a ) * 40_000}\n#{'/* a ' * 40_000}\n#{'#include /* ' * 40_000}\n#{'__has_include( ' * 20_000}"
    started = Process.clock_gettime( Process::CLOCK_MONOTONIC )
    described_class.paths( text )
    described_class.unquoted?( text )

    expect( Process.clock_gettime( Process::CLOCK_MONOTONIC ) - started ).to be < 2
  end

  context 'with random text' do
    let(:fuzz)   { Fuzz.new( seed_var: 'QUOTED_INCLUDES_FUZZ_SEED', seed: 1414, runs_var: 'QUOTED_INCLUDES_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    # Lines that stand alone, each with the paths it includes
    let(:lines) do
      {
        %(#include "%s") => true, %( # include /* c */ "%s" // d) => true, %(#include \\\n"%s") => true, %(/* "c" */#include "%s") => true,
        %(// #include "%s") => false, %(/* #include "%s"\n#include "%s" */) => false, %(#include <%s>) => false,
        %(char q = '"'; // %s) => false, %(#error it's %s/*.h) => false, %(#import "%s") => true, %(%:include "%s") => true, %(char* s = "/* %s";) => false, %(#define A "%s") => false
      }
    end

    it 'finds the paths the directives quote, and respells those alone' do
      fuzz.each_run do
        drawn    = Array.new( random.rand( 1..8 ) ) { lines.to_a.sample( random: random ) + ["#{%w[a b c].sample( random: random )}/#{random.rand( 9 )}.h"] }
        text     = drawn.map { |line, _, path| line.gsub( '%s', path ) }.join( "\n" )
        expected = drawn.map { |line, found, path| line.gsub( '%s', found ? "z/#{path}" : path ) }.join( "\n" )

        expect( described_class.paths( text ) ).to eq( drawn.select { |_, found, _| found }.map( &:last ).uniq )
        expect( described_class.respell( text ) { |path| "z/#{path}" } ).to eq( expected )
      end
    end
  end
end
