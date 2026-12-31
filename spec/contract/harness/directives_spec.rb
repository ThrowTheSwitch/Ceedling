# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'contract/directives'

describe Contract::Directives do

  def keys( text, path = 'src/a.c' )
    return described_class.in_file( path, text ).map( &:key )
  end

  it 'finds quoted, angle and Partials directives in line order' do
    text = "#include \"a.h\"\n  #  include <b.h>\n#include TEST_PARTIAL_PUBLIC_MODULE(m)\n"

    expect( keys( text ) ).to eq( ['src/a.c "a.h"', 'src/a.c <b.h>', 'src/a.c TEST_PARTIAL_PUBLIC_MODULE(m)'] )
  end

  it 'leaves out an #include inside a block comment, on one line or across lines' do
    text = "/* #include \"gone1.h\" */\n/*\n#include \"gone2.h\"\n*/\n#include \"kept.h\"\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'reads an #include that follows a block comment closing on its line' do
    expect( keys( "/* a\n b */ #include \"kept.h\"\n" ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'leaves out an #include after a line comment' do
    expect( keys( "// #include \"gone.h\"\n#include \"kept.h\" // trailing\n" ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'keeps a spelling that holds comment markers inside its quotes or brackets' do
    expect( keys( "#include \"a//b.h\"\n#include <c/*d.h>\n#include \"kept.h\"\n" ) ).to eq( ['src/a.c "a//b.h"', 'src/a.c <c/*d.h>', 'src/a.c "kept.h"'] )
  end

  it 'leaves out the #include lines of an #if 0 block, nested conditionals included' do
    text = "#if 0\n#include \"gone1.h\"\n#ifdef X\n#include \"gone2.h\"\n#endif\n#include \"gone3.h\"\n#endif\n#include \"kept.h\"\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'reads the #else and #elif branches of an #if 0 block' do
    text = "#if 0\n#include \"gone.h\"\n#else\n#include \"kept1.h\"\n#endif\n" \
           "#if 0\n#include \"gone.h\"\n#elif defined(X)\n#include \"kept2.h\"\n#endif\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept1.h"', 'src/a.c "kept2.h"'] )
  end

  it 'reads every branch of a conditional other than #if 0' do
    text = "#ifdef X\n#include \"a.h\"\n#else\n#include \"b.h\"\n#endif\n#if 1\n#include \"c.h\"\n#endif\n"

    expect( keys( text ) ).to eq( ['src/a.c "a.h"', 'src/a.c "b.h"', 'src/a.c "c.h"'] )
  end

  it 'leaves out an #if 0 opened inside a comment' do
    expect( keys( "/* #if 0 */\n#include \"kept.h\"\n" ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'ends a string or character literal only at an unescaped quote' do
    text = "const char *s = \"\\\"/*\";\n#include \"kept1.h\"\n" \
           "char c = '\\''; /* open\n#include \"gone.h\"\n*/\n#include \"kept2.h\"\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept1.h"', 'src/a.c "kept2.h"'] )
  end

  it 'reads the #elifdef and #elifndef branches of an #if 0 block' do
    text = "#if 0\n#include \"gone.h\"\n#elifdef X\n#include \"kept1.h\"\n#endif\n" \
           "#if 0\n#include \"gone.h\"\n#elifndef Y\n#include \"kept2.h\"\n#endif\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept1.h"', 'src/a.c "kept2.h"'] )
  end

  it 'joins a line that ends in a backslash with the next, before reading comments' do
    text = "// note \\\n#include \"gone.h\"\n#include \\\n\"kept.h\"\n"

    expect( keys( text ) ).to eq( ['src/a.c "kept.h"'] )
  end

  it 'keeps an angle header name as written after a comment closing on its line' do
    expect( keys( "/* x */ #include <a//b.h>\n" ) ).to eq( ['src/a.c <a//b.h>'] )
  end

  it 'scans only C files, without the framework headers' do
    tree = { 'test/test_a.c' => "#include \"unity.h\"\n#include \"a.h\"\n", 'notes.txt' => "#include \"x.h\"\n" }

    expect( described_class.scan( tree ).map( &:key ) ).to eq( ['test/test_a.c "a.h"'] )
  end

  it 'reads TEST_INCLUDE_PATH() only from live code, not from comments or an #if 0 block' do
    text = <<~C
      // TEST_INCLUDE_PATH("line")
      /* TEST_INCLUDE_PATH("block") */
      #if 0
      TEST_INCLUDE_PATH("dead")
      #endif
      TEST_INCLUDE_PATH("live")
    C
    tree = { 'test/test_a.c' => text, 'test/test_b.c' => "// TEST_INCLUDE_PATH(\"x\")\n" }

    expect( described_class.include_paths( tree ) ).to eq( 'test/test_a.c' => ['live'] )
  end

  # Retained fuzz group: whatever comments and dead blocks surround them, the scanner
  # finds exactly the live #include lines, in order.
  describe 'under fuzzed layouts' do
    let(:fuzz) { Fuzz.new( seed_var: 'CONTRACT_DIRECTIVES_FUZZ_SEED', seed: 1488, runs_var: 'CONTRACT_DIRECTIVES_FUZZ_RUNS', runs: 200 ) }

    it 'finds every live #include and no dead one' do
      random = fuzz.random

      fuzz.each_run do
        lines = []
        live  = []
        random.rand( 1..12 ).times do |n|
          case random.rand( 5 )
          when 0 then lines << "#include \"live#{n}.h\""; live << "live#{n}.h"
          when 1 then lines << "/* #include \"dead#{n}.h\""; lines << '#include "deadx.h" */'
          when 2 then lines << "// #include \"dead#{n}.h\""
          when 3 then lines.push( '#if 0', "#include \"dead#{n}.h\"", '#ifndef Y', '#include "deady.h"', '#endif', '#endif' )
          else        lines << "int x#{n}; /* note */ // more"
          end
        end

        found = described_class.in_file( 'src/f.c', lines.join( "\n" ) + "\n" ).map( &:spelling )
        expect( found ).to eq( live ), "for the layout:\n#{lines.join( "\n" )}"
      end
    end
  end

end
