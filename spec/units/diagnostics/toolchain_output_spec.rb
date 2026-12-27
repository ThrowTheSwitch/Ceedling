# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/diagnostics/toolchain_output'

describe ToolchainOutput do
  describe '.headers' do
    {
      'GCC and Clang'                => "src/a.h:12:3: error: redefinition of 'struct s'",
      'GCC include chains'           => "In file included from src/a.h:2,\n                 from test.c:1:",
      'IAR'                          => "\"src/a.h\",12  Error[Pe101]: \"s\" has already been declared",
      'Arm armcc, TI, Green Hills'   => "\"src/a.h\", line 12: error #101: \"s\" has already been declared",
      'MSVC'                         => "src/a.h(12): error C2011: 's': 'struct' type redefinition",
      'EDG declared-at notes'        => "declaration is incompatible (declared at line 5 of \"src/a.h\")",
      'quoted in prose'              => "previous definition of 'x' in 'src/a.h' was here",
      'backquoted'                   => "`src/a.h' line 3"
    }.each do |family, output|
      it "reads a header path in #{family} output" do
        expect( described_class.headers( output ) ).to eq( ['src/a.h'] )
      end
    end

    it 'reads C++ header extensions' do
      expect( described_class.headers( 'a.hh:1:1 b.hpp:1:1 c.hxx(1)' ) ).to eq( ['a.hh', 'b.hpp', 'c.hxx'] )
    end

    it 'reads Windows paths, drive letter and backslashes included' do
      expect( described_class.headers( "C:\\proj\\inc\\a.h(12): error C2011" ) ).to eq( ["C:\\proj\\inc\\a.h"] )
      expect( described_class.headers( "\"C:\\proj\\inc\\a.h\",12  Error[Pe101]" ) ).to eq( ["C:\\proj\\inc\\a.h"] )
    end

    it 'reads paths with spaces only when quoted' do
      expect( described_class.headers( '"my dir/a.h", line 3: error' ) ).to eq( ['my dir/a.h'] )
    end

    it 'lists each header once, in order of first mention' do
      expect( described_class.headers( "b.h:1:1 a.h:2:2\nb.h:3:3" ) ).to eq( ['b.h', 'a.h'] )
    end

    it 'ignores a source file and a word that only starts like a header' do
      expect( described_class.headers( 'test.c:1:1: in a.html and x.hint' ) ).to eq( [] )
    end

    it 'reads nothing from missing output' do
      expect( described_class.headers( nil ) ).to eq( [] )
    end

    it 'reads a path among color codes' do
      expect( described_class.headers( "\e[01m\e[Ksrc/a.h:3:8:\e[m\e[K" ) ).to eq( ['src/a.h'] )
    end

    it 'reads a megabyte-long token in linear time' do
      started = Process.clock_gettime( Process::CLOCK_MONOTONIC )
      expect( described_class.headers( 'a' * 1_000_000 ) ).to eq( [] )
      expect( Process.clock_gettime( Process::CLOCK_MONOTONIC ) - started ).to be < 1.0
    end
  end

  describe '.blames_source?' do
    it 'takes an error at a line of the source for one that stays' do
      expect( described_class.blames_source?( "a.c:1: warning: x\nsrc/a.h:3:8: error: redefinition of 'struct a'\n" ) ).to be true
    end

    [
      "src/a.h:3:10: fatal error: extra.h: No such file or directory\n",
      "src/a.h:3:10: fatal error: 'extra.h' file not found\n",
      "src\\a.h(3): fatal error C1083: Cannot open include file: 'extra.h'\n",
      %("src/a.h",3  Fatal error[Pe1696]: cannot open source file "extra.h"\n),
      "distcc: failed to connect\n", '', nil
    ].each do |output|
      it("says no of #{output.inspect}") { expect( described_class.blames_source?( output ) ).to be false }
    end
  end

  describe '.missing_file' do
    { 'GCC' => "src/a.h:3:10: fatal error: sub/b.h: No such file or directory\n",
      'Clang' => "src/a.h:3:10: fatal error: 'sub/b.h' file not found\n",
      'MSVC' => "src/a.h(3): fatal error C1083: Cannot open include file: 'sub/b.h': No such file or directory\n",
      'IAR' => %("src/a.h",3 Error[Pe1696]: cannot open source file "sub/b.h"\n) }.each do |compiler, output|
      it("reads the name from #{compiler}, and who asked") { expect( described_class.missing_file( output ) ).to eq( ['src/a.h', 'sub/b.h'] ) }
    end

    it 'is nil for any other error, and for none' do
      expect( ["src/a.h:3:8: error: bad 'b.h'\n", 'distcc: failed', nil].map { |output| described_class.missing_file( output ) } ).to eq( [nil] * 3 )
    end

    # A compiler that goes on after an error can miss a file later
    it 'reads the first error alone, whatever lines surround it' do
      missing = "src/a.h:3:10: fatal error: b.h: No such file or directory\n"

      expect( described_class.missing_file( "src/w.h:1:2: warning: w\n#{missing}" ) ).to eq( ['src/a.h', 'b.h'] )
      expect( described_class.missing_file( "src/a.h:2:8: error: redefinition of 'struct a'\n#{missing}" ) ).to be_nil
    end

    it 'is nil where the error sets the name apart in no way it knows' do
      expect( described_class.missing_file( "src/a.c(3): fatal error C1083: b.h\n" ) ).to be_nil
    end

    it 'takes any extension' do
      expect( described_class.missing_file( "src/a.c:3:10: fatal error: table.inc: No such file or directory\n" ) ).to eq( ['src/a.c', 'table.inc'] )
    end

    { "my src/a:3:10: fatal error: my table: No such file or directory\n" => ['my src/a', 'my table'],
      "C:\\Program Files (x86)\\a.h(3,4) : fatal error C1083: Cannot open include file: 'my b.h': No such file or directory\n" => ['C:\\Program Files (x86)\\a.h', 'my b.h'],
      %("my src/a", line 3: fatal error #1965: cannot open source file "my table"\n) => ['my src/a', 'my table'],
      # Clang, with advice after the name
      %(src/a.c:3:10: error: 'foo.h' file not found with <angled> include; use "quotes" instead\n) => ['src/a.c', 'foo.h'],
      "src/a.c:3:10: fatal error: 'foo.h.' file not found, did you mean 'foo.h'?\n" => ['src/a.c', 'foo.h.'],
      # Arm armcc, and MSVC in a language with an apostrophe ahead of the name
      %("src/a.c", line 3: Error:  #5: cannot open source input file "foo.h": No such file or directory\n) => ['src/a.c', 'foo.h'],
      "src/a.c(3) : fatal error C1083: Impossible d'ouvrir le fichier include : 'foo.h' : No such file or directory\n" => ['src/a.c', 'foo.h'] }.each do |output, read|
      it("takes a name with a space or without an extension, as in #{output.strip}") { expect( described_class.missing_file( output ) ).to eq( read ) }
    end
  end

  describe '.first_words' do
    it 'gives the first line that says anything, trimmed and without colors' do
      expect( described_class.first_words( "\n \t\n\e[1mserver: refused\e[0m \nretrying\n" ) ).to eq( 'server: refused' )
    end

    # GCC puts a warning about a file ahead of what stopped it
    it 'prefers a line that the tool says of itself' do
      warned = "In file included from src/a.c:2:\nsrc/a.h: In function 'f':\nsrc/a.h:3:8: warning: unused\n    3 | int a;\n"

      expect( described_class.first_words( "#{warned}cc: failed to connect to server\n" ) ).to eq( 'cc: failed to connect to server' )
      expect( described_class.first_words( warned ) ).to eq( 'In file included from src/a.c:2:' )
    end

    # GCC ends every line of a longer chain but the last with a comma
    it 'passes over an #include chain of several files' do
      output = "In file included from src/a.h:2,\n                 from src/a.c:3:\nsrc/b.h:3:8: warning: unused\ncc: failed to connect\n"
      expect( described_class.first_words( output ) ).to eq( 'cc: failed to connect' )
    end

    it 'trims a line that opens with space where no other says anything' do
      expect( described_class.first_words( "\n    out of licenses\n" ) ).to eq( 'out of licenses' )
    end

    it 'gives nothing for output that is missing or blank' do
      expect( [nil, '', " \n\n"].map { |output| described_class.first_words( output ) } ).to eq( [nil, nil, nil] )
    end
  end

  describe '.clashing_places' do
    {
      'GCC'        => "src/a.h:3:8: error: redefinition of 'struct a'\nsrc/b.h:2:8: note: originally defined here\n",
      'older GCC'  => "src/a.h:3:5: error: conflicting types for 'a'\nsrc/b.h:2:5: note: previous declaration of 'a' was here\n",
      'Clang'      => "src/a.h:3:8: error: redefinition of 'a'\n    3 | struct a {\nsrc/b.h:2:8: note: previous definition is here\n",
      'MSVC'       => "src/a.h(3): error C2011: 'a': 'struct' type redefinition\nsrc/b.h(2): note: see declaration of 'a'\n",
      'EDG'        => "\"src/a.h\", line 3: error #147: declaration is incompatible with \"int a(int)\" (declared at line 2 of \"src/b.h\")\n",
      'EDG, later' => "\"src/a.h\",3  Error[Pe147]: declaration is incompatible with\n          \"int a(int)\" (declared at line 2 of \"src/b.h\")\n"
    }.each do |family, output|
      it "gives the place of the first error and of the earlier declaration, for #{family}" do
        expect( described_class.clashing_places( output ) ).to eq( [['src/a.h', 3], ['src/b.h', 2]] )
      end
    end

    it 'takes an EDG message that names no file to mean the file it is about' do
      output = "\"src/a.h\",7  Error[Pe101]: \"a\" has already been declared in the current scope (declared at line 3)\n"
      expect( described_class.clashing_places( output ) ).to eq( [['src/a.h', 7], ['src/a.h', 3]] )
    end

    # IAR breaks a long message at a blank
    it 'finds the file of an EDG message on the next line' do
      ["(declared at line 2 of\n          \"src/b.h\")", "(declared at line\n          2 of \"src/b.h\")", "(declared\n          at line 2 of \"src/b.h\")", '(at line 2 of "src/b.h")'].each do |place|
        output = "\"src/a.h\",3  Error[Pe256]: invalid redeclaration of type name \"a\" #{place}\n"
        expect( described_class.clashing_places( output ) ).to eq( [['src/a.h', 3], ['src/b.h', 2]] ), place
      end
    end

    # A drive letter's colon and a digit in the path are no line number
    it 'reads the line number after the path' do
      output = "C:\\v2(1)\\a.h(31,5): error C2011: 'a': 'struct' type redefinition\nC:\\v2(1)\\b.h(4): note: see declaration of 'a'\n"
      expect( described_class.clashing_places( output ) ).to eq( [['C:\\v2(1)\\a.h', 31], ['C:\\v2(1)\\b.h', 4]] )
    end

    it 'passes over a note that belongs to a later warning or error, or that tells of no earlier declaration' do
      error = "src/a.h:3:8: error: redefinition of 'a'\nsrc/c.h:1:1: note: in definition of macro 'A'\n"
      %w[warning error].each do |kind|
        expect( described_class.clashing_places( "#{error}src/a.h:9:1: #{kind}: b\nsrc/b.h:2:5: note: previous declaration is here\n" ) ).to eq( [['src/a.h', 3]] )
      end
    end

    it 'gives nothing without an error at a line' do
      expect( described_class.clashing_places( "cc: failed\nsrc/b.h:3:8: note: previous definition is here\n" ) ).to eq( [] )
    end
  end

  describe '.first_clash' do
    it 'gives the first error with the notes that place an earlier declaration' do
      error = "src/a.h:3:5: error: conflicting types for 'a'\n"
      note  = "src/b.h:2:5: note: previous declaration of 'a'\n"
      expect( described_class.first_clash( "src/c.h:1:1: warning: \"C\" redefined\n#{error}    3 | int a;\n#{note}src/c.h:4:1: error: redefinition of 'c'\n" ) ).to eq( error + note )
    end

    it 'gives nothing without an error at a line' do
      expect( described_class.first_clash( "cc: redefinition of 'a'\n" ) ).to eq( '' )
    end
  end

  describe '.first_error' do
    # GCC writes a second sequence after each color, and Clang none
    it 'reads past the colors of a compiler asked for them, and leaves them out' do
      expect( described_class.first_error( "\e[01m\e[Ksrc/a.h:3:8:\e[m\e[K \e[01;31m\e[Kerror: \e[m\e[Kbad '\e[01m\e[Ka\e[m\e[K'\n" ) ).to eq( "src/a.h:3:8: error: bad 'a'" )
      expect( described_class.first_error( "\e[1msrc/a.h:3:8: \e[0m\e[0;1;31merror: \e[0m\e[1mbad\e[0m\n" ) ).to eq( 'src/a.h:3:8: error: bad' )
    end

    # Green Hills
    it 'knows a location that gives its column in words' do
      expect( described_class.first_error( %("src/a.h", line 3 (col. 27): error #256: bad\n) ) ).to eq( %("src/a.h", line 3 (col. 27): error #256: bad) )
    end

    {
      'GCC'                         => "src/a.h:12:3: error: redefinition of 'struct s'",
      'GCC without a column'        => 'src/a.h:12: error: expected identifier',
      'a GCC fatal error'           => 'src/a.c:1:10: fatal error: limits.h: No such file or directory',
      'a GCC internal error'        => 'src/a.c:1:10: internal compiler error: Segmentation fault',
      'a warning -Werror promotes'  => "src/a.c:3:7: error: unused variable 'x' [-Werror=unused-variable]",
      'Clang'                       => "src/a.h:12:8: error: redefinition of 's'",
      'a Clang fatal error'         => "src/a.c:1:10: fatal error: 'limits.h' file not found",
      'a Windows path from GCC'     => "C:\\proj\\a.h:12:3: error: redefinition of 'struct s'",
      'a path with a space'         => "my dir/a.h:12:3: error: redefinition of 'struct s'",
      'a path with parentheses'     => "C:\\Program Files (x86)\\a.h:12:3: error: redefinition of 'struct s'",
      'IAR'                         => '"src/a.h",12  Error[Pe101]: "s" has already been declared in the current scope',
      'an IAR fatal error'          => '"src/a.c",1  Fatal error[Pe1696]: cannot open source file "limits.h"',
      'Arm armcc'                   => '"src/a.h", line 12: Error:  #101: "s" has already been declared in the current scope',
      'an Arm armcc fatal error'    => '"src/a.c", line 1: Fatal error:  #5: cannot open source input file "limits.h"',
      'TI'                          => '"src/a.h", line 12: error #256: invalid redeclaration of type name "s"',
      'a TI fatal error'            => '"src/a.c", line 1: fatal error #1965: cannot open source file "limits.h"',
      'Green Hills'                 => '"src/a.h", line 12: error #101: "s" has already been declared in the current scope',
      'MSVC'                        => "src/a.h(12): error C2011: 's': 'struct' type redefinition",
      'MSVC with a column'          => "C:\\proj\\a.h(12,8): error C2011: 's': 'struct' type redefinition",
      'MSVC with a spaced colon'    => "C:\\proj\\a.h(12) : error C2011: 's' : 'struct' type redefinition",
      'MSVC and parentheses'        => "C:\\Program Files (x86)\\a.h(12): error C2011: 's': 'struct' type redefinition",
      'an MSVC fatal error'         => "src/a.c(1): fatal error C1083: Cannot open include file: 'limits.h'"
    }.each do |family, line|
      it "reads the error line of #{family}" do
        expect( described_class.first_error( "Building\n#{line}\n    3 | int x;\n" ) ).to eq( line )
      end
    end

    {
      'a GCC warning'                        => 'src/a.c:3:7: warning: unused variable',
      'a GCC note'                           => "src/a.c:3:7: note: previous definition of 's' was here",
      'an include chain'                     => "In file included from src/a.h:2,\n                 from src/a.c:1:",
      'an IAR warning'                       => '"src/a.c",3  Warning[Pe177]: variable "x" was declared but never referenced',
      'an Arm armcc warning'                 => '"src/a.c", line 3: Warning:  #177-D: variable "x" was declared but never referenced',
      'an MSVC warning'                      => "src/a.c(3): warning C4101: 'x': unreferenced local variable",
      'a path that holds the word'           => 'src/error.h:3:7: warning: unused variable',
      'a path that ends in the word'         => 'src/error:3:7: note: here',
      'a function that holds the word'       => "src/a.c: In function 'error':",
      'a name that starts with the word'     => 'src/a.c:3: error_handler is deprecated',
      'a warning that quotes an error'       => 'src/a.c:3:2: warning: #warning "a.h:1:2: error: bad"',
      'a warning that quotes a call'         => 'src/a.c:3:2: warning: report(3): error C1 is reserved',
      'an echoed source line'                => '    3 | #error: unsupported',
      'an echoed line that quotes an error'  => '    3 | // a.h:1:2: error: bad',
      'an echoed line without a gutter'      => "  a.h:1:2: error: bad\nprintf(\"a.h:1:2: error: bad\");\n// a.h:1:2: error: bad\n/* a.h:1:2: error: bad */",
      'the count of errors'                  => '2 errors generated.',
      'the note that -Werror is on'          => 'cc1: all warnings being treated as errors'
    }.each do |kind, output|
      it "reads no error in #{kind}" do
        expect( described_class.first_error( output ) ).to be_nil
      end
    end

    it 'reads the first of several errors, past what comes ahead of it' do
      output = "In file included from src/a.c:1:\nsrc/a.h:1:1: warning: odd\n    1 | int error: 3;\n" \
               "src/a.h:2:2: error: first\nsrc/a.h:3:3: error: second\n"

      expect( described_class.first_error( output ) ).to eq( 'src/a.h:2:2: error: first' )
    end

    it 'trims the line, a Windows newline included' do
      expect( described_class.first_error( "src/a.h:2:2: error: first  \r\nsrc/a.h:3:3: error: second\r\n" ) ).to eq( 'src/a.h:2:2: error: first' )
    end

    it 'reads a line that holds a byte of another encoding' do
      expect( described_class.first_error( "src/a.h:2:2: error: \xB0C\n" ) ).to eq( "src/a.h:2:2: error: \uFFFDC" )
    end

    it 'reads nothing from empty or missing output' do
      expect( described_class.first_error( '' ) ).to be_nil
      expect( described_class.first_error( nil ) ).to be_nil
    end

    it 'reads a megabyte-long line in linear time' do
      started = Process.clock_gettime( Process::CLOCK_MONOTONIC )
      expect( described_class.first_error( 'a(1' * 350_000 ) ).to be_nil
      expect( Process.clock_gettime( Process::CLOCK_MONOTONIC ) - started ).to be < 1.0
    end
  end

  # GCC lists a chain from the inside out, and Clang from the outside in
  describe '.including_headers' do
    it 'reads a GCC chain, innermost first' do
      output = "In file included from src/b.h:2,\n                 from src/a.h:2,\n                 from test.c:3:\nsrc/foo.h:2:19: error: bad\n"

      expect( described_class.including_headers( output ) ).to eq( ['src/b.h', 'src/a.h'] )
    end

    it 'reads a Clang chain, innermost first' do
      output = "In file included from test.c:3:\nIn file included from src/a.h:2:\nIn file included from src/b.h:2:\nsrc/foo.h:2:19: error: bad\n"

      expect( described_class.including_headers( output ) ).to eq( ['src/b.h', 'src/a.h'] )
    end

    it 'reads the chain nearest ahead of the first error alone' do
      output = "In file included from src/x.h:1,\n                 from test.c:1:\nsrc/y.h:1:1: warning: odd\n" \
               "In file included from src/a.h:2,\n                 from test.c:3:\nsrc/foo.h: In function 'f':\nsrc/foo.h:2:19: error: bad\n" \
               "In file included from src/z.h:2,\n                 from test.c:4:\nsrc/foo.h:2:19: error: bad\n"

      expect( described_class.including_headers( output ) ).to eq( ['src/a.h'] )
    end

    it 'reads nothing where no error or no chain is reported' do
      expect( described_class.including_headers( "In file included from src/a.h:2:\nsrc/foo.h:2:19: warning: odd\n" ) ).to eq( [] )
      expect( described_class.including_headers( "src/foo.h:2:19: error: bad\n" ) ).to eq( [] )
      expect( described_class.including_headers( nil ) ).to eq( [] )
    end
  end

  describe '.objects' do
    it 'reads object paths with the given extension in every location format' do
      output = "/usr/bin/ld: build/out/gpio.o: in function `f':\n" \
               "multiple definition of `f'; build/out/mock_gpio.o:(.text+0x0): first defined here\n" \
               "\"build/out/x.o\" and build\\out\\y.o"

      expect( described_class.objects( output, extension: '.o' ) ).to eq(
        ['build/out/gpio.o', 'build/out/mock_gpio.o', 'build/out/x.o', "build\\out\\y.o"]
      )
    end

    it 'reads an Arm armlink object list' do
      output = 'Error: L6200E: Symbol f multiply defined (by mock_gpio.o and gpio.o).'

      expect( described_class.objects( output, extension: '.o' ) ).to eq( ['mock_gpio.o', 'gpio.o'] )
    end

    it 'honors another object extension' do
      expect( described_class.objects( 'LNK2005: f already defined in gpio.obj', extension: '.obj' ) ).to eq( ['gpio.obj'] )
      expect( described_class.objects( 'gpio.o and gpio.obj', extension: '.obj' ) ).to eq( ['gpio.obj'] )
    end

    it 'reads nothing from missing output' do
      expect( described_class.objects( nil, extension: '.o' ) ).to eq( [] )
    end
  end
end
