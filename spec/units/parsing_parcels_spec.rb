# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'support/fuzz'
require 'ceedling/parsing_parcels'

describe ParsingParcels do
  before(:each) do

    @parsing_parcels = described_class.new()
  end

  # Every line of `text` as code_lines gives it
  def lines(text)
    got = []
    @parsing_parcels.code_lines( text ) { |line| got << line }
    return got
  end

  # Every value code_lines_with_num gives, the lines without their blanks
  def numbered(text)
    got = []
    @parsing_parcels.code_lines_with_num( text ) { |line, *rest| got << [line.strip, *rest] }
    return got
  end

  context "#code_lines" do
    it "should clean code of encoding problems and comments" do
      file_contents = <<~CONTENTS
      /* TEST_SOURCE_FILE("foo.c") */    // Eliminate single line comment block
      // TEST_SOURCE_FILE("bar.c")       // Eliminate single line comment
      Some text⛔️
      /* // /*                           // Eliminate tricky comment block enclosing comments
        TEST_SOURCE_FILE("boom.c")
        */   //                          // Eliminate trailing single line comment following block comment
      More text
      #define STR1 "/* comment  "        // Keep C string that looks like a comment block
      #define STR2 "  // comment  "      // Keep C string that looks like a single line comment
      CONTENTS

      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expected = [
        'Some text', # ⛔️ removed with encoding sanitizing
        'More text',
        '#define STR1 "/* comment  "',
        '#define STR2 "  // comment  "'
      ]

      expect( got ).to eq expected
    end

    it "removes a single inline block comment, preserving surrounding code" do
      file_contents = "int x = /* init */ 0;\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expect( got ).to eq( ['int x =   0;'] )
    end

    it "removes adjacent inline block comments independently, preserving the code between them" do
      file_contents = "int x = /* foo */ 1 + /* bar */ 2;\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expect( got ).to eq( ['int x =   1 +   2;'] )
    end

    it "keeps strings that hold comment markers, and the code between them" do
      file_contents = "char *a = \"/* \", *b = \"*/ // end_\";\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expect( got ).to eq( ['char *a = "/* ", *b = "*/ // end_";'] )
    end

    it "keeps code after a single line block comment that contains a line comment marker" do
      file_contents = "/* See https://example.com */\n#include \"mock_foo.h\"\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expect( got ).to eq( ['#include "mock_foo.h"'] )
    end

    it "ends a multiline block comment whose closing line contains a line comment marker" do
      file_contents = "/*\n  See https://example.com */\nint x;\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expect( got ).to eq( ['int x;'] )
    end

    it "cleans an incomplete (truncated) multi-byte UTF-8 sequence without raising, wherever it falls on a line" do
      # \xE4\xBD is the first two of three bytes of U+4F60 (你), missing its
      # final continuation byte -- a "half" Unicode character, as if clipped
      # by a chunk boundary or a truncated copy/paste. One case mid-line,
      # one right at a line's end, immediately before the newline.
      half = [0xE4, 0xBD].pack('C*').force_encoding('BINARY')
      file_contents = ("abc" + half + "def\n" + "ghi" + half + "\n").force_encoding('BINARY')
      got = []

      expect {
        @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
          line.strip!
          got << line if !line.empty?
        end
      }.not_to raise_error

      expect( got ).to eq( ['abcdef', 'ghi'] )
    end

    it "should treat continuations as a single line" do
      file_contents = "// TEST_SOURCE_FILE(\"foo.c\") \\  \nTEST_SOURCE_FILE(\"bar.c\")\nSome text⛔️ \\\nMore text\n"
      got = []

      @parsing_parcels.code_lines( StringIO.new( file_contents ) ) do |line|
        line.strip!
        got << line if !line.empty?
      end

      expected = [
        'Some text More text'
      ]

      expect( got ).to eq expected
    end

    it "leaves the code after and between comments that follow a comment block" do
      expect( lines( "/* a\n b */ int x; /* c */ int y; /* d\n */ int z;\n" ) ).to eq( [" \n", "  int x;   int y;  \n", "  int z;\n"] )
    end

    it "puts one space where a comment was, so no two words join" do
      expect( lines( "int/**/x; // a\n" ) ).to eq( ["int x;  \n"] )
    end

    it "takes no quotes within a comment for a string" do
      expect( lines( %(#include "a.h" /* the "real" one */\n) ) ).to eq( [%(#include "a.h"  \n)] )
    end

    it "takes nothing within a comment block for a comment" do
      expect( lines( "/*\n// */ int x;\n/* \" \n\" */ int y;\n" ) ).to eq( [" \n", "  int x;\n", " \n", "  int y;\n"] )
    end

    it "reads lines that end as Windows ends them" do
      expect( lines( "/* http://a.b */\r\nint x; // c \\\r\nd\r\nint y;\r\n" ) ).to eq( [" \n", "int x;  \n", "int y;\n"] )
    end

    it "reads a comment marker that a line ends within" do
      expect( lines( "/\\\n/ int x;\n/\\\n* a *\\\n/ int y;\n" ) ).to eq( [" \n", "  int y;\n"] )
    end

    it "keeps a last line that ends in a backslash" do
      expect( lines( "int x; \\" ) ).to eq( ["int x; "] )
      expect( lines( "int x; \\\n" ) ).to eq( ["int x; "] )
    end

    it "ends a line whose comment joins an empty one" do
      lines = []
      ParsingParcels.new.code_lines( "#define A 1 // \\\\\n\nint x;\n" ) { |line| lines << line }

      expect( lines ).to eq( ["#define A 1  \n", "int x;\n"] )
    end

    it "keeps a last line without a line break" do
      expect( lines( "int x;" ) ).to eq( ["int x;"] )
      expect( lines( "int x; /* a" ) ).to eq( ["int x;  "] )
    end

    it "gives nothing for empty text" do
      expect( lines( "" ) ).to eq( [] )
    end
  end

  context "#code_lines_with_num" do
    it "should clean code of encoding problems and comments" do
      file_contents = <<~CONTENTS
      /* TEST_SOURCE_FILE("foo.c") */    // Eliminate single line comment block
      // TEST_SOURCE_FILE("bar.c")       // Eliminate single line comment
      Some text⛔️
      /* // /*                           // Eliminate tricky comment block enclosing comments
        TEST_SOURCE_FILE("boom.c")
        */   //                          // Eliminate trailing single line comment following block comment
      More text
      #define STR1 "/* comment  "        // Keep C string that looks like a comment block
      #define STR2 "  // comment  "      // Keep C string that looks like a single line comment
      CONTENTS

      got = []

      @parsing_parcels.code_lines_with_num( StringIO.new( file_contents ) ) do |line, num|
        line.strip!
        got << {:text => line, :num => num} if !line.empty?
      end

      expected = [
        {:text => 'Some text', :num => 3}, # ⛔️ removed with encoding sanitizing
        {:text => 'More text', :num => 7},
        {:text => '#define STR1 "/* comment  "', :num => 8},
        {:text => '#define STR2 "  // comment  "', :num => 9}
      ]

      expect( got ).to eq expected
    end

    # Characterizes today's contract before a 3rd yielded value is added below: for a
    # folded backslash continuation, the 2nd value (num) is the FIRST physical line of
    # the run, not the last. This must keep passing unmodified -- every existing
    # consumer of this 2nd value (generator_test_runner.rb#remap_line_numbers!, and
    # every code_lines caller via its own 1-arg pass-through) depends on this exact
    # meaning never changing.
    it "reports the first physical line of a folded continuation as its (2-arg) line number" do
      file_contents = "one\ntwo \\\nthree\nfour\n"
      got = []

      @parsing_parcels.code_lines_with_num( StringIO.new( file_contents ) ) do |line, num|
        got << [line.strip, num]
      end

      expect( got ).to eq( [['one', 1], ['two three', 2], ['four', 4]] )
    end

    # A block declaring a 3rd parameter receives the line's ENDING physical line number
    # too -- for an ordinary, uncontinued line this is identical to the 2nd value; for a
    # folded continuation it's the run's LAST physical line, not its first. This is what
    # PreprocessinatorIncludesHandler#computed_include_source_lines needs to correlate a
    # multi-physical-line computed #include against -fdirectives-only's own line markers
    # (see preprocess/README.md) -- gcc attributes a consumed directive's entering marker
    # to its last physical line, not its first.
    it "reports the ending physical line as a 3rd yielded value, distinct from the start for a continuation" do
      file_contents = "one\ntwo \\\nthree\nfour\n"
      got = []

      @parsing_parcels.code_lines_with_num( StringIO.new( file_contents ) ) do |line, start_num, end_num|
        got << [line.strip, start_num, end_num]
      end

      expect( got ).to eq( [['one', 1, 1], ['two three', 2, 3], ['four', 4, 4]] )
    end

    it "reports the ending physical line across a 3-physical-line continuation" do
      file_contents = "a\nb \\\nc \\\nd\ne\n"
      got = []

      @parsing_parcels.code_lines_with_num( StringIO.new( file_contents ) ) do |line, start_num, end_num|
        got << [line.strip, start_num, end_num]
      end

      expect( got ).to eq( [['a', 1, 1], ['b c d', 2, 4], ['e', 5, 5]] )
    end

    it "reports a line that starts with a lone backslash by that line's number" do
      expect( numbered( "\\\nint x;\nint y;\n" ) ).to eq( [['int x;', 1, 2, false], ['int y;', 3, 3, false]] )
    end

    it "reports a last line that ends in a backslash" do
      expect( numbered( "int x;\nint \\\ny; \\\n" ) ).to eq( [['int x;', 1, 1, false], ['int y;', 2, 3, false]] )
    end

    it "gives a line for each one within a comment block, and says which start in one" do
      expect( numbered( "int x; /* a\n\n b \\\n c\n*/ int y;\nint z;\n" ) ).to eq(
        [['int x;', 1, 1, false], ['', 2, 2, true], ['', 3, 4, true], ['int y;', 5, 5, true], ['int z;', 6, 6, false]]
      )
    end
  end

  # Texts put together from pieces that each have a known reading. Each piece ends in a line
  # break, so none runs into the next.
  context "with random text" do
    let(:fuzz)   { Fuzz.new( seed_var: 'PARSING_PARCELS_FUZZ_SEED', seed: 20_318, runs_var: 'PARSING_PARCELS_FUZZ_RUNS', runs: 400 ) }
    let(:random) { fuzz.random }

    # Each piece, with its lines of code and how many lines of the text each takes
    let(:pieces) do
      {
        "int x;\n"                      => [['int x;', 1]],
        "char* a = \"http://b/*c\";\n"   => [['char* a = "http://b/*c";', 1]],
        "char q = '\"'; // \"\n"         => [["char q = '\"';", 1]],
        "int n = 1'000; // it's\n"      => [["int n = 1'000;", 1]],
        "#error Don't /* a\nint y;\n"   => [["#error Don't /* a", 1], ['int y;', 1]],
        "/* http://a.b */ int y;\n"     => [['int y;', 1]],
        "//* a */ int y;\n"             => [['', 1]],
        "// a \\\nint y;\n"             => [['', 2]],
        "#define A \\\n  1 /* a */\n"   => [['#define A   1', 2]],
        "/* a\n// b */ int y; /* c */\n" => [['', 1], ['int y;', 1]],
        "/*\n#if 0\n*/\n"               => [['', 1], ['', 1], ['', 1]],
        "#include \"a.h\" /* \"b\" */\n" => [['#include "a.h"', 1]],
        "#include <a//b.h>\n"           => [['#include <a//b.h>', 1]],
        "\n"                            => [['', 1]]
      }
    end

    it "gives each line of code at its number, with no comment" do
      fuzz.each_run do
        drawn    = Array.new( random.rand( 1..10 ) ) { pieces.to_a.sample( random: random ) }
        ending   = ["\n", "\r\n"].sample( random: random )
        number   = 1
        expected = drawn.flat_map( &:last ).map do |line, count|
          from = number
          number += count
          [line, from, number - 1]
        end

        text = drawn.map( &:first ).join.gsub( "\n", ending )
        expect( numbered( text ).map { |values| values.first( 3 ) } ).to eq( expected ), text.inspect
      end
    end
  end
end
