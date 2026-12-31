# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'timeout'
require 'support/fuzz'
require 'ceedling/c_comments'

# Most examples write a comment's whole text, so the C reads as C and none counts offsets
describe CComments do
  def comments(text)
    found = []
    described_class.each( text ) { |from, to, _closed| found << text.byteslice( from, to - from ) }
    return found
  end

  def self.finds(description, text, *expected)
    it( "finds #{description}" ) { expect( comments( text ) ).to eq( expected ) }
  end

  context 'with comments alone' do
    finds 'nothing in empty text', ''
    finds 'nothing in a division', "int x = a / b;\n"
    finds 'a // comment up to its line break', "int x; // a\nint y;\n", '// a'
    finds 'a // comment that ends the text', 'int x; // a', '// a'
    finds 'a // comment holding /*', "// src/*.c\nint y; /* b */\n", '// src/*.c', '/* b */'
    finds 'a // comment opening with //*', "//* a */ int x;\nint y;\n", '//* a */ int x;'
    finds 'a /* */ comment holding //', "/* http://a.b */ int y;\n", '/* http://a.b */'
    finds 'a /* */ comment over several lines', "int x; /* a\n// b\n*/ int y;\n", "/* a\n// b\n*/"
    finds 'two comments with code between them', "/* a */ int x; /* b */\n", '/* a */', '/* b */'
    finds 'two comments that touch', '/* a *//* b */', '/* a */', '/* b */'
    finds 'no end in the /*/ that opens a comment', "/*/ int x; */ int y;\n", '/*/ int x; */'
    finds 'the end of a comment of asterisks', "/*****/ int y; /**/\n", '/*****/', '/**/'
    finds 'a comment beside a slash', "a / /* b */ c\n", '/* b */'
  end

  context 'with a comment that never ends' do
    it 'reports it open, up to the end of the text' do
      expect { |block| described_class.each( "int x; /* a\nb", &block ) }.to yield_with_args( 7, 13, false )
    end

    it 'reports each other comment closed' do
      expect { |block| described_class.each( "/* a */ // b\n", &block ) }.to yield_successive_args( [0, 7, true], [8, 12, true] )
    end
  end

  context 'with strings and characters' do
    finds 'nothing in a string', %(char* a = "http://a.b"; char* b = "/* c */";\n)
    finds 'nothing between /* and */ in two strings', %(f( "/*" ); g( "*/" );\n)
    finds 'the comment between two strings', %(#include "a.h" /* the "real" one */\n), '/* the "real" one */'
    finds 'the comment after an escaped quote', %(char* a = "\\"//"; // b\n), '// b'
    finds 'the comment after an escaped backslash', %(char* a = "\\\\"; // b\n), '// b'
    finds 'the comments around a quote character', %(char q = '"'; /* a */ int x; /* " */\n), '/* a */', '/* " */'
    finds 'the comment after an apostrophe character', %(char q = '\\''; // a\n), '// a'
    finds 'nothing in a character constant of several', %(int q = '//'; int r = '/*';\n)
    finds 'the comments around a prefixed character', %(int q = u8'"'; /* a */ int r = L'"'; /* b */\n), '/* a */', '/* b */'
    finds 'the comment after a character that a slash touches', %(int a = b/'"'; /* c */ int d; // "\n), '/* c */', '// "'
    finds 'the comments around a u8 letter', %(int q = u8'a'; /* ' */ int r; /* b */\n), "/* ' */", '/* b */'
  end

  # The words of an #error, and text a condition leaves out, can hold one. GCC and Clang take
  # the rest of its line as text.
  context 'with a quote that its line leaves unpaired' do
    finds 'nothing up to the end of the line after an apostrophe', "#error Don't // a\nchar q = 'b'; // c\n", '// c'
    finds 'nothing up to the end of the line after a quotation mark', %(#error 5" /* a\nchar* b = "//"; // c\n), '// c'
    finds 'nothing after one that an escape leaves unpaired', %(#error " \\" // a\nint x; // b\n), '// b'
    finds 'nothing on the line that a backslash joins', %(#error 5" a \\\n// b\nint x; // c\n), '// c'
    finds 'the comment ahead of it', "/* it's */ don't /* a\nint x; // b\n", "/* it's */", '// b'
  end

  context 'with numbers' do
    finds 'the comments after one digit separator', "int a = 1'000; // it\nint b; /* c */\n", '// it', '/* c */'
    finds 'the comment holding an apostrophe', "int a = 1'000; // it's\n", "// it's"
    finds 'the comment after hexadecimal digits', "int a = 0xA'B; /* ' */ int b;\n", "/* ' */"
    finds 'the comments after a fraction with a digit separator', "double a = 0x1.F'FAp0; /* ' */ int b; // c\n", "/* ' */", '// c'
    finds 'nothing after an apostrophe that separates no digits', "#error 5' // a\nint x; // b\n", '// b'
    finds 'the comment touching a number', "int a = 1/* ' */;\n", "/* ' */"
  end

  context 'with raw strings' do
    finds 'nothing in a raw string over several lines', %{char* a = R"(\nhttp://b "c"\n/* d */)";\n}
    finds 'nothing ahead of a raw string\'s own delimiter', %{char* a = LR"x(b)" // c)x"; // d\n}, '// d'
    finds 'nothing in a raw string whose delimiter is quotation marks', %{char* a = R"""(b "c // d)"""; // e\n}, '// e'
    finds 'the comment between two raw strings', %{f( R"(b)", /* c */ R"(e)" );\n}, '/* c */'
    finds 'nothing in a second raw string', %{f( R"(b)", R"(// c " d)" ); // e\n}, '// e'
    finds 'nothing in a u8 raw string', %{char* a = u8R"(")"; // b\n}, '// b'
    finds 'the comment after a name ending in R', %{char* a = STR"(" // b\n;}, '// b'
    finds 'the comment after a raw string that never ends', %{char* a = R"(b"; // c\n}, '// c'
  end

  context 'with the header an #include names in <>' do
    finds 'nothing in its path', "#include <a//b.h>\n  # include_next <c/*d.h>\n#embed <e//f>\n"
    finds 'nothing in its path without a blank ahead of it', "#include<a//b.h>\n"
    finds 'the comments that name a header too', "#include <a.h> // see <b.h>\n#include <c.h> /* not <d.h> */\n", '// see <b.h>', '/* not <d.h> */'
    finds 'nothing in its path after a comment', "/* a */ #include <a//b.h> // c\n", '/* a */', '// c'
    finds 'nothing in its path after the digraph for #', "%:import <a//b.h>\n"
    finds 'the comment in any other line with <>', "if (a <b//c>\n", '//c>'
  end

  context 'with lines joined by a final backslash' do
    finds 'the whole // comment', "// a \\\nint x;\nint y;\n", "// a \\\nint x;"
    finds 'the whole // comment with blanks after the backslash', "// a \\ \t\nint x;\nint y;\n", "// a \\ \t\nint x;"
    finds 'the whole // comment with Windows line breaks', "// a \\\r\nint x;\r\nint y;\r\n", "// a \\\r\nint x;\r"
    finds 'no join at a backslash within a comment', "// a \\ b\nint x;\n", "// a \\ b"
    finds 'a comment whose opening is split', "/\\\n/ a\nint x; /\\\r\n* b */\n", "/\\\n/ a", "/\\\r\n* b */"
    finds 'a comment whose end is split', "/* a *\\\n/ int x;\n", "/* a *\\\n/"
    finds 'nothing in a string that is split', %(char* a = "b\\\n// c"; // d\n), '// d'
    finds 'nothing in a string that is split with a blank after the backslash', %(char* a = "b\\ \n// c"; // d\n), '// d'
    finds 'nothing in a string split within an escape', %(char* a = "b\\\\\nt//c"; // d\n), '// d'
    finds 'nothing in a character split within an escape', %(int a = '\\\\ \r\n\\\nt//'; // b\n), '// b'
    finds 'nothing in a character that is split', %(int a = 'b\\\n//'; // d\n), '// d'
  end

  context 'with text in other encodings' do
    it 'gives positions in bytes' do
      text = "int \u00e9; /* \u4f60 */ // \u00e9\n"

      expect( comments( text ) ).to eq( ["/* \u4f60 */", "// \u00e9"] )
      expect( comments( text.b ) ).to eq( ["/* \u4f60 */".b, "// \u00e9".b] )
    end

    it 'reads bytes that are no text at all' do
      expect( comments( "\xFF\xFE // a\xE4\n".b ) ).to eq( ["// a\xE4".b] )
    end
  end

  # Text that opens the same thing over and over must not have its rest read each time, which
  # would take minutes here
  context 'with one very long line' do
    {
      'unpaired apostrophes'     => "'\\" * 250_000,
      'unpaired quotation marks' => '"\\' * 250_000,
      'raw strings without end'  => 'R"(' * 150_000,
      'slashes'                  => '/ ' * 250_000,
      'backslashes'              => '\\ ' * 250_000,
      'comment openings'         => '/*' * 250_000,
    }.each do |what, line|
      it "reads #{what} in one pass" do
        expect { Timeout.timeout( 5 ) { described_class.each( line ) {} } }.not_to raise_error
      end
    end
  end

  # Texts put together from pieces whose reading is known by hand. Each piece is whole, and a
  # blank or a line break stands between two, so no piece changes what another is.
  context 'with random text' do
    let(:fuzz)   { Fuzz.new( seed_var: 'C_COMMENTS_FUZZ_SEED', seed: 20_318, runs_var: 'C_COMMENTS_FUZZ_RUNS', runs: 400 ) }
    let(:random) { fuzz.random }

    let(:code) do
      ['int x;', '"//"', '"/*"', '"*/"', '"\\""', "'\"'", "'\\''", "u8'a'", "1'000", "0xF'F", 'a / b', '* /', '\\', 'R"(// " /*)"', '"a\\\n//"', '<b.h>']
    end
    let(:blocks)   { ['/* a */', '/**/', '/***/', '/*/ */', "/* a\nb */", "/* it's */", '/* "b */', '/* // */', "/* 1'0 \\\n*/", "/*\n#if 0\n*/"] }
    let(:line_ends) { ["// a\n", "//* a */\n", "// it's\n", "// \"b\n", "// a \\\nb\n", "//\n", "// src/*.c\n", "\n", " it's // a\n", " 5\" /* a\n"] }

    it 'finds every comment and nothing else' do
      fuzz.each_run do
        pieces   = Array.new( random.rand( 1..10 ) ) { [code, blocks, line_ends].sample( random: random ).sample( random: random ) }
        expected = pieces.select { |piece| piece.start_with?( '/' ) }.map { |piece| piece.start_with?( '//' ) ? piece.chomp : piece }

        # An unpaired quote gets a line to itself, since it would pair with one ahead of it
        text = pieces.map { |piece| piece.start_with?( ' ' ) ? "\n#{piece}" : "#{piece} " }.join

        expect( comments( text ) ).to eq( expected ), "#{text.inspect} gave #{comments( text )}"
      end
    end
  end
end
