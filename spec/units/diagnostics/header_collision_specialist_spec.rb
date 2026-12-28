# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/dependencies/gcc_dependency_parser'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/header_collision_specialist'
require 'ceedling/paths/listed_path'

describe HeaderCollisionSpecialist do
  before(:each) do
    @testable = TestInvokerTypes::Testable.new( name: 'a_test', paths: {} )

    @test_substitutions = double( 'test_substitutions' )
    substitutes( '/project/library/gpio.h' )
    allow( @test_substitutions ).to receive( :partialized? ).and_return( false )
    allow( @test_substitutions ).to receive( :generated_dirs ).with( @testable ).and_return( ['build/test/mocks/a_test', 'build/vendor/unity'] )

    # No .d file unless an example writes one
    @file_wrapper = double( 'file_wrapper' )
    allow( @file_wrapper ).to receive( :exist? ).and_return( false )
    allow( @file_wrapper ).to receive( :directory? ).and_return( false )

    @loginator = double( 'loginator' )
    allow( @loginator ).to receive( :log )

    @configurator = double( 'configurator' )
    allow( @configurator ).to receive( :project_use_mocks ).and_return( true )
    allow( @configurator ).to receive( :project_use_partials ).and_return( true )

    specialist = described_class.new(
      configurator: @configurator, test_substitutions: @test_substitutions, gcc_dependency_parser: GccDependencyParser.new, file_wrapper: @file_wrapper
    )
    nobody = double( 'specialist', diagnoses: [] )

    @doctor = BuildStepDoctor.new(
      loginator: @loginator, header_collision_specialist: specialist,
      missing_symbol_specialist: nobody, duplicate_symbol_specialist: nobody, partial_name_specialist: nobody,
      include_depth_specialist: nobody,
      prerequisite_header_specialist: nobody, assembly_header_specialist: nobody, untested_source_specialist: nobody
    ).tap( &:setup )
  end

  # The real headers this test mocks or Partializes, by place
  def substitutes(*paths)
    headers = paths.to_h { |path| [ListedPath.place( path ), path] }
    allow( @test_substitutions ).to receive( :real_headers ).with( @testable ).and_return( headers )
  end

  def prescriptions(output, step: :compile, source: 'test/a_test.c')
    @doctor.diagnose( step: step, output: output, inputs: { testable: @testable, source: source, dependencies: 'build/deps' } )
  end

  # The text of the substituted header, which the examination reads for its include guard
  def gpio_header(text)
    allow( @file_wrapper ).to receive( :exist? ).with( '/project/library/gpio.h' ).and_return( true )
    allow( @file_wrapper ).to receive( :read ).with( '/project/library/gpio.h' ).and_return( text )
  end

  GUARD_OPTION = "If the real header defines no variables or function bodies, give it its own include guard: #ifndef, #define on the next line, and #endif at the end of the file. #pragma once alone isn't enough."

  # The first compilation attempt's .d file, listing what the test file reached
  def reached(*files)
    allow( @file_wrapper ).to receive( :exist? ).with( 'build/deps' ).and_return( true )
    allow( @file_wrapper ).to receive( :read ).with( 'build/deps' ).and_return( "build/a_test.o: test/a_test.c #{files.join( ' ' )}\n" )
  end

  describe 'a substituted header colliding with its real content' do
    it 'prescribes nothing for output with no redeclaration-family error' do
      expect( prescriptions( "/project/library/gpio.h:12:8: error: some unrelated compiler error\n" ) ).to eq( [] )
    end

    it 'prescribes nothing when the error names no header this test mocks or Partializes' do
      expect( prescriptions( "/project/library/other.h:10:5: error: redeclaration of 'struct other'\n" ) ).to eq( [] )
    end

    it 'names the substituted header and its real path when a redeclaration error mentions it' do
      notices = prescriptions( "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n" )

      expect( notices.size ).to eq( 1 )
      expect( notices.first ).to start_with(
        "'test/a_test.c' did not compile. The compiler output appears to report a redeclaration or conflicting types in 'gpio.h'. If so, this test's " \
        "mock of 'gpio.h' may be colliding with its real content ('/project/library/gpio.h'), which can reach " \
        "this compilation through a second #include chain that bypasses the mock.\n\nHOW THIS HAPPENS:\n• A mock replaces"
      )
      expect( notices.first ).to include(
        "• Ceedling isolates the real header's direct neighbors, one level deep.",
        "\n\nOPTIONS:\n1. Trace the #include chain that brings in the real header.\n",
        "2. Change the source's #include so it reaches the header the way the test does.\n",
        "3. #{GUARD_OPTION}\n"
      )
      expect( notices.first.lines.grep( /\A\s/ ) ).to eq( ["\n", "\n"] )
    end

    it 'names the one of two same-named substituted headers that the output names' do
      substitutes( '/project/x/gpio.h', '/project/y/gpio.h' )

      notice = prescriptions( "/project/y/gpio.h:12:8: error: redeclaration of 'struct gpio'\n" ).first

      expect( notice ).to include( "its real content ('/project/y/gpio.h')" )
    end

    it 'speaks of a Partial when the test Partializes the header' do
      allow( @test_substitutions ).to receive( :partialized? ).with( @testable, '/project/library/gpio.h' ).and_return( true )

      notice = prescriptions( "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n" ).first

      expect( notice ).to include( "this test's Partial of 'gpio.h'", 'bypasses the Partial.', '• A Partial replaces a header' )
    end

    it 'finds the substituted header in an include chain line' do
      output = "In file included from /project/library/gpio.h:3,\n                 from test/a_test.c:1:\n" \
               "/project/library/pins.h:2:5: error: redefinition of 'pin'\n"

      expect( prescriptions( output ).first ).to include( "'/project/library/gpio.h'" )
    end

    {
      'GCC conflicting types'           => "/project/library/gpio.h:12:8: error: conflicting types for 'gpio_init'\n",
      'GCC previous definition'         => "/project/library/gpio.h:12:8: note: previous definition of 'gpio_init' was here\n",
      'Clang redefinition'              => "/project/library/gpio.h:8:5: error: redefinition of enumerator 'GPIO_DIR_MODE_IN'\n",
      'Clang previous definition'       => "/project/library/gpio.h:8:5: note: previous definition is here\n",
      'conflicting types with a reason' => "/project/library/gpio.h:8:5: error: conflicting types for 'gpio_init', different types\n",
      'GCC previous declaration'        => "/project/library/gpio.h:8:5: note: previous declaration of 'gpio_t' with type 'int'\n",
      'GCC different kind of symbol'    => "/project/library/gpio.h:8:5: error: 'gpio' redeclared as different kind of symbol\n",
      'Clang typedef redefinition'      => "/project/library/gpio.h:8:5: error: typedef redefinition with different types\n",
      'IAR'                             => "\"/project/library/gpio.h\",8  Error[Pe101]: \"GPIO_A\" has already been declared in the current scope\n",
      'IAR incompatible declaration'    => "\"/project/library/gpio.h\",8  Error[Pe147]: declaration is incompatible with \"int g(void)\"\n",
      'Arm armcc'                       => "\"/project/library/gpio.h\", line 8: Error:  #101: \"GPIO_A\" has already been declared in the current scope\n",
      'TI'                              => "\"/project/library/gpio.h\", line 8: error #256: invalid redeclaration of type name \"gpio_t\"\n",
      'MSVC'                            => "/project/library/gpio.h(8): error C2011: 'gpio': 'struct' type redefinition\n",
      'MSVC different basic types'      => "/project/library/gpio.h(8): error C2371: 'gpio_t': redefinition; different basic types\n",
      'other compilers, generically'    => "E 249: [\"/project/library/gpio.h\" 8] duplicate declaration of \"gpio_t\"\n"
    }.each do |wording, output|
      it "recognizes #{wording}" do
        expect( prescriptions( output ).size ).to eq( 1 )
      end
    end

    describe 'the include guard option' do
      let(:collision) { "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n" }

      {
        'no guard'                                  => "int gpio_read(void);\n",
        '#pragma once alone'                        => "#pragma once\nint gpio_read(void);\n",
        'a guard written with #if !defined'         => "#if !defined(GPIO_H)\n#define GPIO_H\n#endif\n",
        'an #include ahead of the guard\'s #define'  => "#ifndef GPIO_H\n#include <stdint.h>\n#define GPIO_H\n#endif\n",
        'a guard that is only in a comment'         => "/*\n#ifndef GPIO_H\n#define GPIO_H\n*/\nint x;\n#endif\n",
        'a #pragma inside its guard, ahead of the #define' => "#ifndef GPIO_H\n#pragma once\n#define GPIO_H\n#endif\n",
        'a #define of a longer name'                => "#ifndef GPIO_H\n#define GPIO_H_VERSION 2\n#endif\n",
        'a #define of another name'                 => "#ifndef GPIO_H\n#define PINS_H\n#endif\n",
        'a default for a setting below other code'  => "#pragma once\nint x;\n#ifndef GPIO_MAX\n#define GPIO_MAX 4\n#endif\n",
        'code after the guard\'s #endif'             => "#ifndef GPIO_H\n#define GPIO_H\n#endif\nint x;\n",
        'a default ahead of another conditional'    => "#ifndef GPIO_MAX\n#define GPIO_MAX 4\n#endif\n#ifdef WIDE\nlong x;\n#endif\n",
        'other code ahead of its #ifndef'           => "int x;\n#ifndef GPIO_H\n#define GPIO_H\n#endif\n",
        'no #endif'                                 => "#ifndef GPIO_H\n#define GPIO_H\n"
      }.each do |shape, text|
        it "is given for a header with #{shape}" do
          gpio_header( text )

          expect( prescriptions( collision ).first ).to include( "3. #{GUARD_OPTION}\n" )
        end
      end

      {
        'a plain guard'                          => "#ifndef GPIO_H\n#define GPIO_H\nint x;\n#endif\n",
        'conditionals inside its guard'          => "#ifndef GPIO_H\n#define GPIO_H\n#ifdef A\n#if B\n#endif\n#endif\n#ifndef C\n#endif\n#endif\n",
        'comments around its guard'              => "/* (c)\n */\n\n// gpio\n#ifndef GPIO_H // guard\n#define GPIO_H\nint x;\n#endif /* GPIO_H */\n// end\n",
        'a guard under #pragma once'             => "#pragma once\n#ifndef GPIO_H\n#define GPIO_H\n#endif\n",
        'a guard macro that has a value'         => "#ifndef GPIO_H\n#define GPIO_H 1\n#endif\n",
        'spaced directives and Windows newlines' => "  #  ifndef GPIO_H\r\n  #  define GPIO_H\r\nint x;\r\n  #  endif\r\n",
        'a byte order mark'                      => "\xEF\xBB\xBF#ifndef GPIO_H\n#define GPIO_H\n#endif\n",
        'a byte that is no UTF-8'                => "// \xB0C\n#ifndef GPIO_H\n#define GPIO_H\n#endif\n"
      }.each do |shape, text|
        it "is left out for a header with #{shape}" do
          gpio_header( text )

          notices = prescriptions( collision )

          expect( notices.size ).to eq( 1 )
          expect( notices.first ).to end_with( "2. Change the source's #include so it reaches the header the way the test does.\n" )
        end
      end

      it 'is given for a header that can\'t be read' do
        expect( prescriptions( collision ).first ).to include( GUARD_OPTION )
      end

      it 'is given for a Partial as for a mock' do
        allow( @test_substitutions ).to receive( :partialized? ).with( @testable, '/project/library/gpio.h' ).and_return( true )
        gpio_header( "#pragma once\n" )

        expect( prescriptions( collision ).first ).to include( "this test's Partial of 'gpio.h'", GUARD_OPTION )
      end
    end

    it 'names the file the compile was given, which may be a generated one' do
      notices = prescriptions(
        "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n",
        source: 'build/test/partials/a_test/ceedling_partial_app_impl.c'
      )

      expect( notices.first ).to start_with( "'build/test/partials/a_test/ceedling_partial_app_impl.c' did not compile. The compiler output" )
    end

    it 'does not match a header of the same basename at a different real path' do
      expect( prescriptions( "/some/other/place/gpio.h:12:8: error: redeclaration of 'struct gpio'\n" ) ).to eq( [] )
    end

    it 'covers only compilation' do
      expect( prescriptions( "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n", step: :link ) ).to eq( [] )
    end
  end

  describe 'a header colliding in a directory it shares with unsubstituted headers' do
    let(:collision) do
      "In file included from test/a_test.c:3:\n" \
      "/project/include/ifx_core.h:20:16: error: conflicting types for 'ifx_t'\n" \
      "/project/include/tle9974.h:11:16: note: previous declaration of 'ifx_t' with type 'int'\n"
    end

    it 'prescribes once for the directory, naming only the headers the output names' do
      reached( '/project/include/ifx_core.h', '/project/include/tle9974.h', '/project/include/ifx_mem.h' )

      notices = prescriptions( collision )

      expect( notices.size ).to eq( 1 )
      expect( notices.first ).to start_with(
        "'test/a_test.c' did not compile. The compiler output appears to report a redeclaration or conflicting types involving 'ifx_core.h' and 'tle9974.h'. " \
        "If so, the cause may lie in how headers reach this compilation. Each of these headers shares the directory " \
        "'/project/include/' with other headers this test's compilation reaches.\n\n"
      )
      expect( notices.first ).not_to include( 'ifx_mem.h' )
    end

    it 'names the file the compile was given, which may be a generated one' do
      reached( '/project/include/ifx_core.h', '/project/include/tle9974.h' )

      notices = prescriptions( collision, source: 'build/test/mocks/a_test/mock_ifx.c' )

      expect( notices.first ).to start_with( "'build/test/mocks/a_test/mock_ifx.c' did not compile. The compiler output" )
    end

    it 'gives every block of guidance, left-justified' do
      reached( '/project/include/ifx_core.h', '/project/include/tle9974.h' )

      notice = prescriptions( collision ).first

      expect( notice ).to include(
        "\n\nHOW THIS HAPPENS:\n" \
        "• One translation unit may define a type, a tag, or an enum value only once, and every declaration of a name must agree.\n",
        "• Isolation reaches only one level: a neighbor that #includes a substituted header directly. " \
        "A chain that passes through further headers or directories is beyond this isolation.\n",
        "\n\nOPTIONS:\n1. Trace the #include chains into this directory",
        "2. Mock or Partialize the header whose content should be substituted so that Ceedling isolates its neighbors.\n",
        "4. Add or fix the include guard of a header that arrives twice.\n"
      )
      expect( notice.lines.grep( /\A\s/ ) ).to eq( ["\n", "\n"] )
    end

    it 'names both settings when the project neither mocks nor Partializes' do
      allow( @configurator ).to receive( :project_use_mocks ).and_return( false )
      allow( @configurator ).to receive( :project_use_partials ).and_return( false )
      reached( '/project/include/ifx_core.h', '/project/include/tle9974.h' )

      expect( prescriptions( collision ).first ).to include(
        "neighbors. Mocking requires :project ↳ :use_mocks. Partializing requires :project ↳ :use_partials.\n"
      )
    end

    it 'prescribes once for each directory that holds a named header' do
      reached( '/project/include/a.h', '/project/include/b.h', '/project/ip/c.h', '/project/ip/d.h' )

      notices = prescriptions( "/project/include/a.h:1:1: error: redefinition of 'x'\n/project/ip/c.h:2:2: note: previous definition is here\n" )

      expect( notices.size ).to eq( 2 )
      expect( notices[0] ).to include( "involving 'a.h'.", "This header shares the directory '/project/include/'" )
      expect( notices[1] ).to include( "involving 'c.h'.", "'/project/ip/'" )
    end

    it 'prescribes nothing when the named header has no neighbor this test reaches' do
      reached( '/project/include/ifx_core.h', '/project/other/x.h' )

      expect( prescriptions( "/project/include/ifx_core.h:20:16: error: conflicting types for 'ifx_t'\n" ) ).to eq( [] )
    end

    it 'counts only headers among a directory\'s reached files' do
      reached( '/project/test/support/helper.c', '/project/test/support/helper.h' )

      expect( prescriptions( "/project/test/support/helper.h:3:3: error: redefinition of 'h'\n" ) ).to eq( [] )
    end

    it 'leaves a substituted header\'s directory to the substituted-header diagnosis and to isolation' do
      reached( '/project/library/gpio.h', '/project/library/driverlib.h' )

      expect( prescriptions( "/project/library/driverlib.h:4:4: error: redefinition of 'pin'\n" ) ).to eq( [] )
    end

    it 'leaves out Ceedling\'s generated directories' do
      reached(
        'build/test/mocks/a_test/mock_a.h', 'build/test/mocks/a_test/mock_b.h',
        'build/vendor/unity/src/unity.h', 'build/vendor/unity/src/unity_internals.h'
      )

      output = "build/test/mocks/a_test/mock_a.h:1:1: error: redefinition of 'x'\n" \
               "build/vendor/unity/src/unity.h:2:2: error: redefinition of 'y'\n"

      expect( prescriptions( output ) ).to eq( [] )
    end

    it 'prescribes for a directory whose name only begins with a generated directory\'s' do
      reached( 'build/vendor/unity2/a.h', 'build/vendor/unity2/b.h' )

      notices = prescriptions( "build/vendor/unity2/a.h:1:1: error: redefinition of 'x'\n" )

      expect( notices ).to match( [include( "This header shares the directory 'build/vendor/unity2/'" )] )
    end

    it 'prescribes nothing for output with no collision wording' do
      reached( '/project/include/ifx_core.h', '/project/include/tle9974.h' )

      expect( prescriptions( "/project/include/ifx_core.h:20:16: error: unknown type name 'ifx_t'\n" ) ).to eq( [] )
    end

    context 'without a .d file' do
      before(:each) do
        allow( @file_wrapper ).to receive( :directory? ).with( File.expand_path( '/project/include' ) ).and_return( true )
      end

      it 'falls back to the named header\'s own directory listing' do
        allow( @file_wrapper ).to receive( :directory_entries ).with( File.expand_path( '/project/include' ) ).and_return( ['ifx_core.h', 'notes.txt', 'tle9974.h'] )

        notices = prescriptions( "/project/include/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" )

        expect( notices.size ).to eq( 1 )
        expect( notices.first ).to include( "This header shares the directory '/project/include/' with other headers.\n" )
      end

      it 'prescribes nothing when the listing holds no other header' do
        allow( @file_wrapper ).to receive( :directory_entries ).with( File.expand_path( '/project/include' ) ).and_return( ['ifx_core.h', 'ifx_core.c'] )

        expect( prescriptions( "/project/include/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" ) ).to eq( [] )
      end
    end

    it 'prescribes beside the substituted-header diagnosis when one failure shows both' do
      reached( '/project/library/gpio.h', '/project/include/a.h', '/project/include/b.h' )

      notices = prescriptions( "/project/library/gpio.h:1:1: error: redefinition of 'g'\n/project/include/a.h:2:2: note: previous definition is here\n" )

      expect( notices.size ).to eq( 2 )
      expect( notices[0] ).to include( "'/project/library/gpio.h'" )
      expect( notices[1] ).to include( "'/project/include/'" )
    end
  end

  # The compiler prints a header as the #include reached it, so one directory has many texts
  it 'draws one notice for two headers whose directory the output spells two ways' do
    notices = prescriptions(
      "test/../inc/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" \
      "inc/tle9974.h:11:16: note: previous definition is here\n"
    )

    expect( notices.size ).to eq( 1 )
  end

  # A compiler may print a drive letter in lower case where Ceedling spells it in upper case.
  # Off Windows a drive reads as a directory's name, so these examples run on every host.
  describe 'a compiler that prints paths in another letter case on Windows' do
    before(:each) do
      stub_const( 'ProjectPaths::WINDOWS', true )
      substitutes( 'C:/project/library/gpio.h' )
      allow( @test_substitutions ).to receive( :generated_dirs ).with( @testable ).and_return( ['C:/project/build/test/mocks/a_test'] )
    end

    # A directory listing, for a compilation that wrote no .d file
    def listed(*names)
      allow( @file_wrapper ).to receive( :directory? ).and_return( true )
      allow( @file_wrapper ).to receive( :directory_entries ).and_return( names )
    end

    it 'draws only the substituted-header notice for a substituted header' do
      reached( 'C:/project/library/gpio.h', 'C:/project/library/driverlib.h' )

      notices = prescriptions(
        "c:/project/library/gpio.h:12:8: error: redefinition of 'struct gpio'\n" \
        "c:/project/library/driverlib.h:4:4: note: previous definition is here\n"
      )

      expect( notices ).to match( [include( "this test's mock of 'gpio.h' may be colliding with its real content ('C:/project/library/gpio.h')" )] )
    end

    it 'draws the shared-directory notice for a neighbor the .d file lists' do
      reached( 'C:/project/include/ifx_core.h', 'C:/project/include/tle9974.h' )

      notices = prescriptions( "c:/project/include/ifx_core.h:20:16: error: conflicting types for 'ifx_t'\n" )

      expect( notices ).to match( [include( "This header shares the directory 'c:/project/include/' with other headers this test's compilation reaches.\n" )] )
    end

    it 'draws nothing for Ceedling\'s own mock directory' do
      reached( 'C:/project/build/test/mocks/a_test/mock_a.h', 'C:/project/build/test/mocks/a_test/mock_b.h' )

      output = "c:/project/build/test/mocks/a_test/mock_a.h:1:1: error: redefinition of 'x'\n" \
               "c:/project/build/test/mocks/a_test/mock_b.h:2:2: note: previous definition is here\n"

      expect( prescriptions( output ) ).to eq( [] )
    end

    it 'draws nothing for a lone header the .d file lists' do
      reached( 'C:/project/include/ifx_core.h' )

      expect( prescriptions( "c:/Project/Include/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" ) ).to eq( [] )
    end

    it 'draws nothing for a lone header its directory lists' do
      listed( 'Ifx_Core.h' )

      expect( prescriptions( "c:/Project/Include/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" ) ).to eq( [] )
    end

    it 'draws one notice for a header the output spells two ways' do
      listed( 'ifx_core.h', 'tle9974.h' )

      notices = prescriptions(
        "c:/project/include/ifx_core.h:20:16: error: redefinition of 'ifx_t'\n" \
        "C:/project/include/ifx_core.h:11:16: note: previous definition is here\n"
      )

      expect( notices ).to match( [include( "involving 'ifx_core.h'.", "This header shares the directory 'c:/project/include/'" )] )
    end
  end

  # A compile that failed with header copies and that the build got past without them
  describe 'a compile repaired without its header copies' do
    ADVICE = "Give 'src/drivers/helper.h' an include guard:".freeze
    TWICE  = 'one header read twice'.freeze

    before(:each) do
      @testable.filepath = 'test/a_test.c'
      header( 'src/drivers/helper.h', "#pragma once\n#include \"foo.h\"\nstruct helper { int x; };\n" )
    end

    let(:redefinition) { "src/drivers/helper.h:3:8: error: redefinition of 'struct helper'\n" }

    def header(path, text)
      allow( @file_wrapper ).to receive( :exist? ).with( path ).and_return( true )
      allow( @file_wrapper ).to receive( :read ).with( path ).and_return( text )
    end

    def repaired(output, source: 'src/app.c', copied: { 'src/drivers/helper.h' => 'drivers/helper.h' }, copies_kept: false)
      return @doctor.diagnose(
        step: :compile, outcome: :repaired, output: output,
        inputs: { testable: @testable, source: source, dependencies: 'build/deps', copied: copied, copies_kept: copies_kept }
      )
    end

    it 'warns once of a header read twice, naming the test, the file, the first error and the header' do
      warnings = repaired( redefinition )

      expect( warnings ).to eq( [
        "'test/a_test.c' may call real inline functions in place of their mocks. 'src/app.c' does not compile with the header copies " \
        "that keep them out of this test, so Ceedling built it without the copies.\n\n" \
        "HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. Its output appears to report one header read twice, " \
        "as a copy and as the original. Its first error was: src/drivers/helper.h:3:8: error: redefinition of 'struct helper'\n\n" \
        "Give 'src/drivers/helper.h' an include guard: #ifndef, #define on the next line, and #endif at the end of the file. " \
        "'#pragma once' does not match a copy with its original. The guard keeps the one read first, and only the copy reaches the mock. " \
        "In the file that did not compile, #include this header as <drivers/helper.h>, ahead of any header that includes it.\n"
      ] )
      expect( @loginator ).to have_received( :log ).once.with( warnings.first, Verbosity::COMPLAIN )
    end

    it 'warns of any other error with no advice' do
      expect( repaired( "src/drivers/helper.h:3:10: fatal error: 'limits.h' file not found\n" ) ).to eq( [
        "'test/a_test.c' may call real inline functions in place of their mocks. 'src/app.c' does not compile with the header copies " \
        "that keep them out of this test, so Ceedling built it without the copies.\n\n" \
        "HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals. " \
        "Its first error was: src/drivers/helper.h:3:10: fatal error: 'limits.h' file not found\n"
      ] )
    end

    it 'warns where the output is empty' do
      expect( repaired( '' ) ).to match( [include( "HOW THIS HAPPENS: The compiler rejects the copies and accepts the originals.\n\nIf the source is not at fault," )] )
    end

    it 'quotes the first line of output that names no error in a file' do
      expect( repaired( "\nserver: connection refused\nretrying\n" ).first ).to include( 'The failed one reported no error at a line of a file. It said: server: connection refused', '`ceedling clobber`' )
    end

    it 'says where the build kept some of the copies' do
      expect( repaired( redefinition, copies_kept: true ).first ).to include( 'built it without some of the copies.', ADVICE )
      expect( repaired( '', copies_kept: true ).first ).to include( 'built it without some of the copies.' )
    end

    # Each other diagnosis explains a failure that stops the build
    it 'draws nothing from the diagnoses of a failed compile, and answers no failure itself' do
      gpio = "/project/library/gpio.h:12:8: error: redeclaration of 'struct gpio'\n"

      expect( prescriptions( gpio ) ).to match( [include( 'did not compile' )] )
      expect( repaired( gpio ) ).to match( [include( 'may call real inline functions' )] )
    end

    it 'covers compilation alone' do
      expect( @doctor.diagnose( step: :link, outcome: :repaired, output: '', inputs: { testable: @testable } ) ).to eq( [] )
    end

    it 'names the header by its path as copied, however the output spells it' do
      expect( repaired( redefinition.sub( 'src/', "#{Dir.pwd}/test/../src/" ) ).first ).to include( ADVICE )
    end

    # The error is where the mocked header's real text meets the mock's copy of it
    it 'names the header that includes the one the first error names, in a GCC chain' do
      header( 'src/drivers/a.h', "#pragma once\n" )
      output = "In file included from src/drivers/helper.h:2,\n                 from src/util.h:2,\n                 from src/drivers/a.h:3,\n                 from src/app.c:1:\n" \
               "src/drivers/foo.h:2:19: error: static declaration of 'foo' follows non-static declaration\n" \
               "src/drivers/foo.h:2:5: note: previous declaration of 'foo'\n"

      expect( repaired( output, copied: { 'src/drivers/a.h' => 'a.h', 'src/drivers/helper.h' => 'drivers/helper.h' } ).first ).to include( ADVICE )
    end

    it 'names the header that includes the one the first error names, in a Clang chain' do
      header( 'src/drivers/a.h', "#pragma once\n" )
      output = "In file included from src/app.c:1:\nIn file included from src/drivers/a.h:3:\nIn file included from src/util.h:2:\nIn file included from src/drivers/helper.h:2:\n" \
               "src/drivers/foo.h:2:19: error: static declaration of 'foo' follows non-static declaration\n" \
               "src/drivers/foo.h:2:5: note: previous declaration is here\n"

      expect( repaired( output, copied: { 'src/drivers/a.h' => 'a.h', 'src/drivers/helper.h' => 'drivers/helper.h' } ).first ).to include( ADVICE )
    end

    it 'names the header the first error names ahead of one that includes it' do
      header( 'src/drivers/a.h', "#pragma once\n" )
      output = "In file included from src/drivers/a.h:2,\n                 from src/app.c:3:\n#{redefinition}"

      expect( repaired( output, copied: { 'src/drivers/a.h' => 'a.h', 'src/drivers/helper.h' => 'drivers/helper.h' } ).first ).to include( ADVICE )
    end

    # Compilers such as IAR print no chain
    it 'names a header that only a later error names' do
      output = "\"src/drivers/foo.h\",2  Error[Pe147]: declaration is incompatible with \"int foo(int)\"\n" \
               "\"src/drivers/helper.h\",3  Error[Pe101]: \"helper\" has already been declared in the current scope\n"

      expect( repaired( output ).first ).to include( TWICE, ADVICE, 'Its first error was: "src/drivers/foo.h",2  Error[Pe147]' )
    end

    # Its only text is its own, so it was not read as a copy and as the original
    it 'gives no advice for a collision in a header that was never copied' do
      header( 'src/drivers/other.h', "#pragma once\nstruct other { int x; };\n" )
      warning = repaired( "src/drivers/other.h:3:8: error: redefinition of 'struct other'\n" ).first

      expect( warning ).to end_with( "accepts the originals. Its first error was: src/drivers/other.h:3:8: error: redefinition of 'struct other'\n" )
    end

    it 'gives no advice where a copied header reports another kind of error' do
      expect( repaired( "src/drivers/helper.h:3:8: error: unknown type name 'x'\n" ).first ).not_to include( TWICE, 'Give' )
    end

    it 'gives no advice for a header that has an include guard' do
      header( 'src/drivers/helper.h', "#pragma once\n#ifndef HELPER_H\n#define HELPER_H\nstruct helper { int x; };\n#endif\n" )

      expect( repaired( redefinition ).first ).to end_with( "originals. Its first error was: #{redefinition}" )
    end

    # Such a header may be a list its includers read again on purpose, which a guard would break
    it 'gives no advice for a header with no #pragma once' do
      ["struct helper { int x; };\n", "// #pragma once\nstruct helper { int x; };\n"].each do |text|
        header( 'src/drivers/helper.h', text )

        expect( repaired( redefinition ).first ).not_to include( TWICE, 'Give' )
      end
    end

    it 'reads #pragma once in any spacing, in a header of any encoding' do
      header( 'src/drivers/helper.h', "// \xB0C\r\n  #  pragma  once // mine\r\nstruct helper { int x; };\r\n" )

      expect( repaired( redefinition ).first ).to include( ADVICE )
    end

    it 'gives no advice for a header that can\'t be read' do
      allow( @file_wrapper ).to receive( :exist? ).with( 'src/drivers/helper.h' ).and_return( false )

      expect( repaired( redefinition ).first ).not_to include( TWICE, 'Give' )
    end

    # A quoted path that starts from the file's own directory reads the original
    it 'gives the bracketed path that finds the copy from any file' do
      ['src/drivers/app.c', 'src/x/app.c', 'test/test_helper.c'].each do |source|
        expect( repaired( redefinition, source: source ).first ).to include( '#include this header as <drivers/helper.h>, ahead of any' )
      end
    end

    it 'keeps the warning where the output holds a byte of another encoding' do
      expect( repaired( "#{redefinition}    3 | struct helper { int x; }; // \xB0C\n" ).first ).to include( ADVICE )
    end
  end

  # The build tells which copies such a failure may come from
  describe 'a failed compile that had header copies' do
    let(:redefinition) { "src/drivers/helper.h:3:8: error: redefinition of 'struct helper'\n" }

    before(:each) do
      allow( @file_wrapper ).to receive( :exist? ).with( 'src/drivers/helper.h' ).and_return( true )
      allow( @file_wrapper ).to receive( :read ).with( 'src/drivers/helper.h' ).and_return( "#pragma once\nstruct helper { int x; };\n" )
    end

    def failed(output, copied: { 'src/drivers/helper.h' => 'drivers/helper.h' })
      return @doctor.diagnose( step: :compile, output: output, inputs: { testable: @testable, source: 'src/app.c', dependencies: 'build/deps', copied: copied } )
    end

    it 'names the header read twice, and how to include it' do
      expect( failed( redefinition ) ).to match( [start_with(
        "'src/app.c' did not compile. The compiler output appears to report 'src/drivers/helper.h' read twice, as a copy and as the original.\n"
      ).and( include( "Give 'src/drivers/helper.h' an include guard:", '#include this header as <drivers/helper.h>, ahead of any' ) )] )
      expect( @loginator ).to have_received( :log ).with( anything, Verbosity::ERRORS, LogLabels::NOTICE ).once
    end

    # The disk can't be asked of a header that has no copy
    it 'passes over a header that was never copied, though the first error names it' do
      allow( @file_wrapper ).to receive( :exist? ).with( nil ).and_raise( TypeError )
      output = "\"src/drivers/foo.h\",2  Error[Pe147]: declaration is incompatible with \"int foo(int)\"\n" \
               "\"src/drivers/helper.h\",3  Error[Pe101]: \"helper\" has already been declared in the current scope\n"

      expect( failed( output ) ).to match( [include( "report 'src/drivers/helper.h' read twice" )] )
    end

    # A user's own second declaration needs no guard
    it 'says nothing of a second read where the two declarations are in two files' do
      ["test/a_test.c:5:28: error: conflicting types for 'util_t'\nsrc/drivers/helper.h:3:27: note: previous declaration of 'util_t'\n",
       "src/drivers/helper.h:3:27: error: conflicting types for 'util_t'\ntest/a_test.c:5:28: note: previous declaration of 'util_t'\n",
       "src/drivers/helper.h:3:8: error: redefinition of 'helper'\nsrc/net/other.h:3:8: note: previous definition is here\n",
       "test/a_test.c:5:8: error: redefinition of 'helper'\nIn file included from src/drivers/helper.h:2:\n"].each do |output|
        expect( failed( output ).join ).not_to include( 'read twice' ), output
        expect( failed( output ) ).to eq( failed( output, copied: {} ) ), output
      end
    end

    # Two headers can share a name, and one can declare a name twice by itself. No guard mends either.
    it 'says nothing of a second read where two headers of one name clash, or two lines of one header' do
      output = "src/drivers/helper.h:3:8: error: redefinition of 'helper'\n%s:%d:8: note: previous definition is here\n"
      [['src/net/helper.h', 3], ['src/drivers/app_helper.h', 3], ['src/drivers/helper.h', 2]].each do |file, line|
        expect( failed( format( output, file, line ) ).join ).not_to include( 'read twice' ), file
      end
      expect( failed( format( output, 'src/drivers/helper.h', 3 ) ) ).to match( [include( 'read twice' )] )
      expect( failed( format( output, './src/net/../drivers/helper.h', 3 ) ) ).to match( [include( 'read twice' )] )
    end

    it "takes a mocked header, its copy, and an FFF fake's header for one" do
      substitutes( 'src/drivers/foo.h' )
      %w[src/drivers/foo.h build/test/mocks/a_test/drivers/foo.h build/test/mocks/a_test/drivers/mock_Foo.h].each do |place|
        output = "In file included from src/drivers/helper.h:2,\n                 from test/a_test.c:1:\n" \
                 "src/drivers/foo.h:3:19: error: conflicting types for 'foo'\n#{place}:3:5: note: previous declaration of 'foo'\n"
        expect( failed( output ) ).to match( [include( "report 'src/drivers/helper.h' read twice" )] ), output
      end
    end

    # MSVC and others print backslashes, and a compiler can come to the mock's header first
    it 'takes such headers for one in either order, by any separator' do
      substitutes( 'src/drivers/foo.h' )
      [%w[src/drivers/foo.h build/test/mocks/a_test/drivers/mock_foo.h], %w[src\\drivers\\foo.h build\\test\\mocks\\a_test\\drivers\\foo.h]].each do |places|
        places.permutation do |first, second|
          output = "In file included from src/drivers/helper.h:2,\n                 from test/a_test.c:1:\n" \
                   "#{first}:3:19: error: conflicting types for 'foo'\n#{second}:3:5: note: previous declaration of 'foo'\n"
          expect( failed( output ) ).to match( [include( "report 'src/drivers/helper.h' read twice" )] ), output
        end
      end
    end

    # A mock declares what its header does, so another header can clash with it too
    it "says nothing of a second read where a mock's header clashes with one it does not stand for" do
      substitutes( 'src/drivers/foo.h', 'src/net/bar.h' )
      ['src/net/app_config.h', 'src/net/bar.h', 'src/drivers/helper.h', 'build/test/mocks/a_test/net/bar.h'].each do |other|
        output = "In file included from src/drivers/helper.h:2,\n                 from test/a_test.c:1:\n" \
                 "build/test/mocks/a_test/drivers/foo.h:4:27: error: conflicting types for 'cfg_t'\n#{other}:2:28: note: previous declaration of 'cfg_t'\n"
        expect( failed( output ).join ).not_to include( 'read twice' ), other
      end
    end

    # Its filename then ends as that of a fake's own header does
    it 'says nothing of a second read where the mock is of a header with a longer name' do
      substitutes( 'src/drivers/foo.h', 'src/net/hal_foo.h' )
      output = "In file included from src/drivers/helper.h:2,\n                 from test/a_test.c:1:\n" \
               "src/drivers/foo.h:2:28: error: conflicting types for 'cfg_t'\nbuild/test/mocks/a_test/net/hal_foo.h:2:27: note: previous declaration of 'cfg_t'\n"
      expect( failed( output ).join ).not_to include( 'read twice' )
    end

    # A fake's own header holds what its header does, under a filename that no mocked header has
    it 'says nothing of a second read where the header is not the one that every such mock is of' do
      substitutes( 'src/drivers/foo.h', 'src/net/bar.h' )
      copy, fake = %w[build/test/mocks/a_test/drivers/foo.h build/test/mocks/a_test/net/mock_bar.h]
      [['src/other/foo.h', copy], ['src/drivers/foo.h', fake], ['src/drivers/foo.h', copy, fake]].each do |header, *mocks|
        output = "In file included from src/drivers/helper.h:2,\n                 from test/a_test.c:1:\n" \
                 "#{header}:4:27: error: conflicting types for 'cfg_t'\n" + mocks.map { |mock| "#{mock}:2:28: note: previous declaration of 'cfg_t'\n" }.join
        expect( failed( output ).join ).not_to include( 'read twice' ), output
      end
    end

    # A warning, or an error that follows from the first, can tell of a collision
    it 'says nothing of a second read where the first error is of another kind' do
      ["build/test/mocks/a_test/drivers/foo.h:4: warning: \"BUF\" redefined\nsrc/drivers/helper.h:3:18: error: unknown type name 'uint8_t'\n",
       "src/drivers/helper.h:2:18: error: unknown type name 'uint8_t'\n#{redefinition}"].each do |output|
        expect( failed( output ).join ).not_to include( 'read twice' ), output
      end
    end

    # GCC words such an error by what the declarations are, and its note by their order
    it 'reads the note of the first error for a collision' do
      output = "src/drivers/helper.h:3:19: error: static declaration of 'f' follows non-static declaration\nsrc/drivers/helper.h:3:19: note: previous declaration of 'f'\n"
      expect( failed( output ) ).to match( [include( 'read twice' )] )
    end

    it 'names the header where the output gives no place for the collision' do
      expect( failed( "cc: redefinition of 'struct helper' in src/drivers/helper.h\n" ) ).to match( [include( "report 'src/drivers/helper.h' read twice" )] )
    end

    it 'still names a header that the search paths do not find' do
      expect( failed( redefinition, copied: { 'src/drivers/helper.h' => nil } ) ).to match( [include( 'an include guard:' ).and( end_with( "only the copy reaches the mock.\n" ) )] )
    end

    # Each would explain the same error by another cause
    it 'takes the place of the other collision diagnoses' do
      substitutes( 'src/drivers/helper.h' )
      output = "#{redefinition}src/drivers/other.h:9:8: note: in definition of macro 'HELPER'\n"

      expect( failed( output, copied: {} ) ).to match( [include( "this test's mock of 'helper.h'" )] )
      expect( failed( output ) ).to match( [include( 'read twice' )] )

      substitutes( '/project/library/gpio.h' )
      expect( failed( output, copied: {} ) ).to match( [include( "the directory 'src/drivers/'" )] )
      expect( failed( output ) ).to match( [include( 'read twice' )] )
    end

    # The error is then the source's own, or one that no copy caused
    it 'leaves any other collision to those diagnoses' do
      allow( @file_wrapper ).to receive( :read ).with( 'src/drivers/helper.h' ).and_return( "#ifndef HELPER_H\n#define HELPER_H\nstruct helper { int x; };\n#endif\n" )
      substitutes( 'src/drivers/helper.h' )

      expect( failed( redefinition ) ).to match( [include( "this test's mock of 'helper.h'" )] )
    end

    it 'says nothing of a failure of another kind, or of a compile that had no copies' do
      expect( failed( "src/drivers/helper.h:3:8: error: unknown type name 'x'\n" ) ).to eq( [] )
      expect( failed( redefinition, copied: nil ) ).to eq( [] )
    end
  end
end
