# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/diagnostics/header_collision_guidance'
require 'ceedling/test_invoker/lost_settings'

describe HeaderCollisionGuidance do
  SUBSTITUTED_HEADER_TEXT = <<~TEXT.freeze
    HOW THIS HAPPENS:
    • A mock replaces a header only where an #include names it and the search paths find the substitute first.
    • A quoted #include looks in the including file's own directory before any search path, so a neighbor of the real header reaches it directly.
    • A substitute is usually a separate file with its own include guard; the guard does not keep the real header out.
    • Ceedling isolates the real header's direct neighbors, one level deep. A chain that passes through further headers or directories is beyond that isolation.

    OPTIONS:
    1. Trace the #include chain that brings in the real header.
    2. Change the source's #include so it reaches the header the way the test does.
    3. If the real header defines no variables or function bodies, give it its own include guard: #ifndef, #define on the next line, and #endif at the end of the file. #pragma once alone isn't enough.
  TEXT

  SHARED_DIRECTORY_TEXT = <<~TEXT.freeze
    HOW THIS HAPPENS:
    • One translation unit may define a type, a tag, or an enum value only once, and every declaration of a name must agree.
    • An include guard keeps a header out the second time only when both arrivals are the same file. Two copies of a header, or two headers that declare one name, pass every guard.
    • A quoted #include looks in the including file's own directory before any search path. A header there reaches its neighbor directly, whatever order the search paths set.
    • Ceedling isolates a header's neighbors only when the header is mocked or Partialized. No header in this directory is, so no isolation applies here.
    • Isolation reaches only one level: a neighbor that #includes a substituted header directly. A chain that passes through further headers or directories is beyond this isolation.

    OPTIONS:
    1. Trace the #include chains into this directory to the declaration that arrives twice or to the two declarations that disagree.
    2. Mock or Partialize the header whose content should be substituted so that Ceedling isolates its neighbors.
    3. Change the #include or the search path that brings in the second copy.
    4. Add or fix the include guard of a header that arrives twice.
  TEXT

  NEEDS_SETTINGS = ' Mocking requires :project ↳ :use_mocks. Partializing requires :project ↳ :use_partials.'.freeze

  it 'gives the exact text of a substituted-header collision' do
    expect( described_class.substituted_header( substitute: 'mock', guarded: false ) ).to eq( SUBSTITUTED_HEADER_TEXT )
  end

  it 'names a Partial as the substitute' do
    text = described_class.substituted_header( substitute: 'Partial', guarded: false )

    expect( text ).to eq( SUBSTITUTED_HEADER_TEXT.sub( 'A mock replaces', 'A Partial replaces' ) )
  end

  it 'leaves out the include guard option for a header that has a guard' do
    text = described_class.substituted_header( substitute: 'mock', guarded: true )

    expect( text ).to eq( SUBSTITUTED_HEADER_TEXT.sub( /^3\. .*\n/, '' ) )
  end

  it 'gives the exact text of a shared-directory collision when both features are on' do
    expect( described_class.shared_directory( mocks: true, partials: true ) ).to eq( SHARED_DIRECTORY_TEXT )
  end

  it 'names the settings a disabled feature needs in a shared-directory collision' do
    expect( described_class.shared_directory( mocks: false, partials: false ) ).to eq(
      SHARED_DIRECTORY_TEXT.sub( "neighbors.\n", "neighbors.#{NEEDS_SETTINGS}\n" )
    )
  end

  describe '.rejected_copies' do
    COLLISION_TEXT = <<~TEXT.freeze
      'test/test_helper.c' may call real inline functions in place of their mocks. 'src/app.c' does not compile with the header copies that keep them out of this test, so Ceedling built it without the copies.

      HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. Its output appears to report one header read twice, as a copy and as the original. Its first error was: src/drivers/helper.h:3:8: error: redefinition of 'struct helper'

      Give 'src/drivers/helper.h' an include guard: #ifndef, #define on the next line, and #endif at the end of the file. '#pragma once' does not match a copy with its original. The guard keeps the one read first, and only the copy reaches the mock. In the file that did not compile, #include this header as <drivers/helper.h>, ahead of any header that includes it.
    TEXT

    OTHER_ERROR_TEXT = <<~TEXT.freeze
      'test/test_helper.c' may call real inline functions in place of their mocks. 'src/app.c' does not compile with the header copies that keep them out of this test, so Ceedling built it without the copies.

      HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. Its first error was: src/drivers/helper.h:3:10: error: 'limits.h' file not found
    TEXT

    CLEAN_BUILD_ADVICE = "\nIf the source is not at fault, as when a compile server was down, fix that, run `ceedling clobber` and build again.\n".freeze

    def text(**fields)
      return described_class.rejected_copies( test: 'test/test_helper.c', source: 'src/app.c', copies_kept: false, first_error: nil, **fields )
    end

    let(:redefinition) { "src/drivers/helper.h:3:8: error: redefinition of 'struct helper'" }

    it 'gives the exact text of a header read twice' do
      expect( text( header: 'src/drivers/helper.h', searched: 'drivers/helper.h', first_error: redefinition ) ).to eq( COLLISION_TEXT )
    end

    it 'gives the exact text of any other error, with no advice' do
      expect( text( first_error: "src/drivers/helper.h:3:10: error: 'limits.h' file not found" ) ).to eq( OTHER_ERROR_TEXT )
    end

    # No bracketed path could name it
    it 'gives no advice for a header that the search paths do not find' do
      expect( text( header: 'src/drivers/helper.h' ) ).to eq(
        COLLISION_TEXT.sub( / Its first error was: .*$/, '' ).sub( /\n\nGive 'src.*\z/m, "\n" )
      )
    end

    it 'says that some copies are left out where the others stay, in both texts' do
      some = [COLLISION_TEXT, OTHER_ERROR_TEXT].map { |whole| whole.sub( 'built it without the copies.', 'built it without some of the copies.' ) }

      expect( text( copies_kept: true, header: 'src/drivers/helper.h', searched: 'drivers/helper.h', first_error: redefinition ) ).to eq( some[0] )
      expect( text( copies_kept: true, first_error: "src/drivers/helper.h:3:10: error: 'limits.h' file not found" ) ).to eq( some[1] )
    end

    it 'leaves out the first error where none is known, in both texts' do
      expect( text( header: 'src/drivers/helper.h', searched: 'drivers/helper.h' ) ).to eq( COLLISION_TEXT.sub( / Its first error was: .*$/, '' ) )
      expect( text ).to eq( OTHER_ERROR_TEXT.sub( / Its first error was: .*$/, '' ) + CLEAN_BUILD_ADVICE )
    end

    # A compiler that stopped for its own reasons may have found no fault in the source
    it 'quotes output that names no error in a file, and gives the way back to the copies' do
      expect( text( said: 'server: connection refused' ) ).to eq(
        OTHER_ERROR_TEXT.sub( /(?<=HAPPENS: ).*$/, 'The compile with the copies failed, and the one without them worked. ' \
                                                   'The failed one reported no error at a line of a file. It said: server: connection refused' ) + CLEAN_BUILD_ADVICE
      )
    end

    it 'gives a header read twice its own advice alone' do
      expect( text( header: 'src/drivers/helper.h', searched: 'drivers/helper.h', said: 'duplicate definition' ) ).not_to include( 'clobber' )
    end

    it 'describes the include guard in the words of a substituted-header collision' do
      shape = '#ifndef, #define on the next line, and #endif at the end of the file.'

      expect( [COLLISION_TEXT, SUBSTITUTED_HEADER_TEXT] ).to all( include( "include guard: #{shape}" ) )
    end
  end

  describe '.header_read_twice' do
    READ_TWICE_TEXT = <<~TEXT.freeze
      'src/app.c' did not compile. The compiler output appears to report 'src/drivers/helper.h' read twice, as a copy and as the original.

      HOW THIS HAPPENS: Ceedling compiles this test with copies of the headers that would reach a mocked header's real inline functions. Two files with one text define the same names twice.

      Give 'src/drivers/helper.h' an include guard: #ifndef, #define on the next line, and #endif at the end of the file. '#pragma once' does not match a copy with its original. The guard keeps the one read first, and only the copy reaches the mock. In the file that did not compile, #include this header as <drivers/helper.h>, ahead of any header that includes it.
    TEXT

    it 'gives the exact text' do
      expect( described_class.header_read_twice( source: 'src/app.c', header: 'src/drivers/helper.h', searched: 'drivers/helper.h' ) ).to eq( READ_TWICE_TEXT )
    end

    # The guard still makes the file compile
    it 'leaves out the bracketed path of a header that the search paths do not find' do
      expect( described_class.header_read_twice( source: 'src/app.c', header: 'src/drivers/helper.h', searched: nil ) ).to eq(
        READ_TWICE_TEXT.sub( / In the file that did not compile.*$/, '' )
      )
    end
  end

  describe '.lost_setting' do
    LOST_SETTING_TEXT = <<~TEXT.freeze
      'test/test_app.c' may use the wrong value of BUFFER_SIZE.

      HOW THIS HAPPENS: 'src/uart.h' sets BUFFER_SIZE to `16` by default, and 'src/config.h' sets it to `64`. 'test/test_app.c' mocks 'src/uart.h', and test preprocessing wrote the default into the mock's version of that header.

      Add `BUFFER_SIZE=64` to :defines ↳ :test. If your project has :defines ↳ :preprocess, add it there too. Every file of a test then gets this value, its sources included.
    TEXT

    def text(value, kept: '16', source: 'test/test_app.c')
      loss = LostSettings::Loss.new( macro: 'BUFFER_SIZE', header: 'src/uart.h', kept: kept, setter: 'src/config.h', value: value )
      return described_class.lost_setting( source: source, test: 'test/test_app.c', loss: loss )
    end

    it 'gives the exact text' do
      expect( text( '64' ) ).to eq( LOST_SETTING_TEXT )
    end

    it 'names the file that the value is wrong in, and the test with the mock' do
      expect( text( '64', source: 'src/app.c' ) ).to eq( LOST_SETTING_TEXT.sub( "'test/test_app.c' may", "'src/app.c' may" ) )
    end

    # A header can choose among values
    it 'names no value where there is more than one' do
      expect( text( nil ) ).to eq( LOST_SETTING_TEXT.sub( 'sets it to `64`', 'defines it otherwise' ).sub( '`BUFFER_SIZE=64`', 'BUFFER_SIZE, with the value it needs,' ) )
    end

    # A compiler gives a macro that is named alone the value 1
    it 'says that a macro is defined as nothing' do
      expect( text( '' ) ).to include( "'src/config.h' defines it as nothing.", 'Add `BUFFER_SIZE=` to :defines' )
      expect( text( '64', kept: '' ) ).to include( "'src/uart.h' defines BUFFER_SIZE as nothing by default," )
    end

    # Ceedling writes each entry between double quotes in a command
    it 'escapes the quotes of a string, and gives no entry for what a shell would change' do
      expect( text( '"a b"' ) ).to include( 'sets it to `"a b"`', 'Add `BUFFER_SIZE=\\"a b\\"` to :defines' )
      ['$HOME', '`x`', '"a\\n"', 'A ? 1 : 2', '100 % 3', '#x', '!X', "\"\uFFFDC\""].each { |value| expect( text( value ) ).to include( 'Add BUFFER_SIZE, with the value it needs, to' ) }
    end

    # Not every file of a test may have such a name
    it 'gives no entry for a value that uses another name, but for the words of C' do
      ['(RX * 2)', 'uint8_t', '"a" TAIL'].each do |value|
        expect( text( value ) ).to include(
          "Add BUFFER_SIZE to :defines ↳ :test, with a value that every file of the test can use. Some files may not know the names in `#{value}`, so write out what they stand for. If"
        ), value
      end
      ['static inline', '(16U * 0x2)', '"RX a"', 'sizeof(int)', "'A'", "L'a'", '1.f', 'u8"RX"', '_Bool'].each { |value| expect( text( value ) ).to include( 'Add `BUFFER_SIZE=' ), value }
    end

    # An empty string's quotes can seem to close the string after it, and C allows more than one letter
    # between single quotes
    it 'tells a name of one letter from what several strings or characters hold' do
      ['(N * 2)', '"RX" "TX" N'].each { |value| expect( text( value ) ).to include( "the names in `#{value}`" ), value }
      ['"RX" "TX"', '"" "RX"', "'RX'"].each { |value| expect( text( value ) ).to include( 'Add `BUFFER_SIZE=' ), value }
    end
  end
end
