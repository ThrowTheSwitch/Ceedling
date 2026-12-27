# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/constants'
require 'ceedling/diagnostics/build_step_doctor'
require 'ceedling/diagnostics/missing_symbol_specialist'

describe MissingSymbolSpecialist do
  before(:each) do
    @configurator = double( 'configurator' )
    allow( @configurator ).to receive( :project_use_mocks ).and_return( false )
    allow( @configurator ).to receive( :project_use_partials ).and_return( false )
    allow( @configurator ).to receive( :project_use_test_preprocessor_tests ).and_return( false )

    @files = {}
    @file_wrapper = double( 'file_wrapper' )
    allow( @file_wrapper ).to receive( :exist? ) { |path| @files.key?( path ) }
    allow( @file_wrapper ).to receive( :read_binary ) { |path| @files.fetch( path ).b }

    @loginator = double( 'loginator' )
    allow( @loginator ).to receive( :log )

    nobody = double( 'specialist', diagnoses: [] )

    @doctor = BuildStepDoctor.new(
      loginator: @loginator, header_collision_specialist: nobody,
      missing_symbol_specialist: described_class.new( configurator: @configurator, file_wrapper: @file_wrapper ), duplicate_symbol_specialist: nobody,
      partial_name_specialist: nobody,
      include_depth_specialist: nobody,
      prerequisite_header_specialist: nobody, assembly_header_specialist: nobody, untested_source_specialist: nobody
    ).tap( &:setup )
  end

  def prescriptions(output, step: :link, **inputs)
    @doctor.diagnose( step: step, output: output, inputs: inputs )
  end

  it 'prescribes missing-symbols guidance for an undefined reference' do
    notices = prescriptions( "undefined reference to `foo'" )

    expect( notices.size ).to eq( 1 )
    expect( notices.first ).to match( /missing symbols/i )
  end

  it 'prescribes nothing for an unrelated linker failure' do
    expect( prescriptions( 'some unrelated linker failure' ) ).to eq( [] )
  end

  {
    'GNU ld and Microchip XC16/XC32' => "/usr/bin/ld: build/a_test.o: in function `test_f':\na_test.c:(.text+0x9): undefined reference to `gpio_init'\n",
    'LLD'                            => "ld.lld: error: undefined symbol: gpio_init\n>>> referenced by a_test.c\n",
    'Apple ld'                       => "Undefined symbols for architecture arm64:\n  \"_gpio_init\", referenced from:\nld: symbol(s) not found for architecture arm64\n",
    'MSVC'                           => "a_test.obj : error LNK2019: unresolved external symbol gpio_init referenced in function test_f\n",
    'MSVC, unreferenced by function' => "a_test.obj : error LNK2001: unresolved external symbol gpio_state\n",
    'IAR ILINK'                      => "Error[Li005]: no definition for \"gpio_init\" [referenced from a_test.o]\n",
    'Arm armlink'                    => "Error: L6218E: Undefined symbol gpio_init (referred from a_test.o).\n",
    'TI'                             => " undefined   first referenced\n  symbol         in file\n gpio_init     a_test.obj\nerror #10234-D: unresolved symbols remain\n",
    'other linkers, generically'     => "?ASlink-Warning-Undefined Global '_gpio_init' referenced by module 'a_test'\n"
  }.each do |family, output|
    it "recognizes #{family}" do
      expect( prescriptions( output ).size ).to eq( 1 )
    end
  end

  {
    'GNU ld'   => "a.o: in function `f': multiple definition of `f'; b.o:(.text+0x0): first defined here\n",
    'Apple ld' => "duplicate symbol '_f' in:\n    a.o\n    b.o\nld: 1 duplicate symbol for architecture arm64\n",
    'Arm armlink' => "Error: L6200E: Symbol f multiply defined (by a.o and b.o).\n"
  }.each do |family, output|
    it "leaves duplicate symbols reported by #{family} to their own diagnosis" do
      expect( prescriptions( output ) ).to eq( [] )
    end
  end

  it 'covers only linking' do
    expect( prescriptions( "undefined reference to `foo'", step: :compile ) ).to eq( [] )
  end

  it 'includes mock-specific guidance only when the project uses mocks' do
    expect( prescriptions( "undefined reference to `foo'" ).first ).not_to match( /needed mocks/i )

    allow( @configurator ).to receive( :project_use_mocks ).and_return( true )

    expect( prescriptions( "undefined reference to `foo'" ).first ).to match( /needed mocks/i )
  end

  it 'logs at ERRORS as a notice' do
    prescriptions( "undefined reference to `foo'" )

    expect( @loginator ).to have_received( :log ).with( a_string_matching( /missing symbols/i ), Verbosity::ERRORS, LogLabels::NOTICE )
  end

  def notice
    prescriptions( "undefined reference to `foo'" ).first
  end

  # The approved text for a project with mocks on, test preprocessing off, and Partials off
  APPROVED_MISSING_SYMBOLS = <<~TEXT.freeze
    The linker output appears to report missing symbols.

    POSSIBLE CAUSES:
    • This test lacks #include statements corresponding to needed source files (see notes below).
    • Project file paths omit source files corresponding to #include statements in this test.
    • Complex macros, #ifdefs, etc. have obscured correct #include statements in this test.
    • This test does not #include needed mocks (that triggers their generation).

    NOTES:
    • A test file directs the build of a test executable with #include statements.
    • By convention, Ceedling assumes header filenames correspond to source filenames.
    • Which code files to compile and link are determined by #include statements.
    • An #include statement convention directs the generation of mocks from header files.

    OPTIONS:
    1. Doublecheck this test's #include statements.
    2. Simplify complex macros or fully specify symbols for this test in :project ↳ :defines.
    3. Enable test preprocessing with :project ↳ :use_test_preprocessor, so macros and #ifdefs decide which #include statements count.
    4. If no header file corresponds to the needed source file, use the TEST_SOURCE_FILE() build directive macro in this test to inject a source file into the build.
    5. Mock the header that declares a missing function, so the mock supplies it.

    See the docs on conventions, paths, preprocessing, compilation symbols, and build directive macros.
  TEXT

  it 'gives the approved text with mocks on' do
    allow( @configurator ).to receive( :project_use_mocks ).and_return( true )

    expect( notice ).to eq( APPROVED_MISSING_SYMBOLS )
  end

  it 'gives every block left-justified, one blank line apart' do
    allow( @configurator ).to receive( :project_use_mocks ).and_return( true )

    expect( notice.lines.grep( /\A\s/ ) ).to all( eq( "\n" ) )
    expect( notice ).not_to include( "\n\n\n" )
  end

  it 'drops the mock cause and the mock note with mocks off, and names the setting a mock remedy needs' do
    expected = APPROVED_MISSING_SYMBOLS
      .sub( "• This test does not #include needed mocks (that triggers their generation).\n", '' )
      .sub( "• An #include statement convention directs the generation of mocks from header files.\n", '' )
      .sub( "supplies it.\n", "supplies it. Mocking requires :project ↳ :use_mocks.\n" )

    expect( notice ).to eq( expected )
  end

  it 'opens with a lead that no longer hedges' do
    expect( notice ).to start_with( "The linker output appears to report missing symbols.\n\nPOSSIBLE CAUSES:\n" )
    expect( notice ).not_to include( 'the following may be to blame' )
  end

  it 'gives the notes as bullets under a plural heading, not a NOTE: line' do
    expect( notice ).to include( "\n\nNOTES:\n• A test file directs the build of a test executable with #include statements.\n" )
    expect( notice ).not_to include( 'NOTE:' )
  end

  it 'no longer blames mixed C and C++ file extensions' do
    expect( notice ).not_to include( 'C++' )
  end

  context 'without test preprocessing' do
    it 'blames macros obscuring #include statements read as text, and offers to enable preprocessing' do
      expect( notice ).to include(
        "• Complex macros, #ifdefs, etc. have obscured correct #include statements in this test.\n",
        "3. Enable test preprocessing with :project ↳ :use_test_preprocessor, so macros and #ifdefs decide which #include statements count.\n"
      )
    end
  end

  context 'with test preprocessing' do
    before(:each) { allow( @configurator ).to receive( :project_use_test_preprocessor_tests ).and_return( true ) }

    it 'blames macros as the preprocessor evaluates them, and offers no preprocessing option' do
      expect( notice ).to include( "• Macros or #ifdefs, evaluated with this test's defines, leave out an #include statement the test needs.\n" )
      expect( notice ).not_to include( 'Enable test preprocessing' )
    end
  end

  it 'offers a mock as a remedy, naming the setting when mocks are off' do
    expect( notice ).to include( "Mock the header that declares a missing function, so the mock supplies it. Mocking requires :project ↳ :use_mocks.\n" )
  end

  context 'with Partials enabled' do
    before(:each) { allow( @configurator ).to receive( :project_use_partials ).and_return( true ) }

    it 'blames a function a Partial left out, and offers to select it' do
      expect( notice ).to include(
        "• A Partial in this test leaves out a function the test or the Partial's code calls. A Partial carries only the functions its directive selects.\n",
        "6. Select a function a Partial left out with +name in its directive, or select the whole module with TEST_PARTIAL_ALL_MODULE.\n"
      )
    end
  end

  context 'with Partials and test preprocessing both enabled' do
    before(:each) do
      allow( @configurator ).to receive( :project_use_partials ).and_return( true )
      allow( @configurator ).to receive( :project_use_test_preprocessor_tests ).and_return( true )
    end

    it 'numbers only the options present' do
      expect( notice ).to include(
        "\n\nOPTIONS:\n1. Doublecheck this test's #include statements.\n",
        "3. If no header file corresponds to the needed source file, use the TEST_SOURCE_FILE() build directive macro in this test to inject a source file into the build.\n",
        "5. Select a function a Partial left out with +name in its directive, or select the whole module with TEST_PARTIAL_ALL_MODULE.\n\nSee the docs on"
      )
    end
  end

  it 'says nothing of Partials when they are off' do
    expect( notice ).not_to include( 'Partial' )
  end

  # CMock takes the body out of its copy of an `extern inline` function, and mocks none
  context 'with a mocked header whose copy lacks a function body' do
    before(:each) do
      @files['./src/gpio.h'] = "extern inline int gpio_read(int pin) { return pin; }\nextern inline int gpio(void) { return 1; }\n"
      @files['mocks/gpio.h'] = "extern int gpio_read(int pin);\nextern int gpio(void);\n"
      @files['mocks/mock_gpio.c'] = "#include \"mock_gpio.h\"\n"
    end

    # A project's paths can start with ./, which messages leave out
    let(:mocked) { { './src/gpio.h' => %w[mocks/gpio.h mocks/mock_gpio.c] } }

    def notice(output) = prescriptions( output, mocked_headers: mocked ).first

    it 'leads with that function, and with the two ways to have it mocked' do
      expect( notice( "app.c:(.text+0x9): undefined reference to `gpio_read'\n" ) ).to include(
        "missing symbols.\n\nPOSSIBLE CAUSES:\n• This test mocks 'src/gpio.h', and CMock left its inline function gpio_read() out of the mock.\n• This test lacks",
        "\nOPTIONS:\n1. Declare gpio_read() `static inline` in 'src/gpio.h', so that CMock mocks it.\n" \
        "2. Set :cmock ↳ :treat_externs to `:include`, so that CMock mocks functions declared `extern`.\n3. Doublecheck",
        'Mock the header that declares any other missing function,'
      )
    end

    it 'names each such function that is missing, and gives the setting once' do
      text = notice( "  \"_gpio\", referenced from:\n  \"_gpio_read\", referenced from:\nld: symbol(s) not found for architecture arm64\n" )

      expect( text ).to include( 'its inline function gpio_read() out', 'its inline function gpio() out', "\n3. Set :cmock ↳ :treat_externs to" )
      expect( text.scan( ':treat_externs' ).size ).to eq( 1 )
    end

    it 'names no function that only starts or ends like a missing one, or that makes the call' do
      ["undefined reference to `gpio_reader'\n", "undefined reference to `my_gpio_read'\n",
       "app.o: in function `gpio_read':\napp.c:(.text+0x9): undefined reference to `uart_send'\n",
       "app.obj : error LNK2019: unresolved external symbol uart_send referenced in function gpio_read\n"].each do |output|
        expect( notice( output ) ).to include( 'Mock the header that declares a missing function,' ), output
        expect( notice( output ) ).not_to include( 'CMock left' ), output
      end
    end

    # GNU ld names each caller once, ahead of what it lacks
    it 'names none of several functions that make calls' do
      output = "app.o: in function `ugpio':\napp.c:(.text+0x9): undefined reference to `uart_send'\n" \
               "pin.o: in function `gpio_read':\npin.c:(.text+0x9): undefined reference to `uart_send'\n"

      expect( notice( output ) ).not_to include( 'CMock left' )
    end

    # 64-bit PowerPC names a function's code so
    it 'names a missing function that a linker writes with a dot' do
      expect( notice( "app.o: undefined reference to `.gpio_read'\n" ) ).to include( 'its inline function gpio_read() out' )
    end

    # LLD and Apple's name the caller below the function it lacks
    it 'names no function that makes the call, in any place a linker names it' do
      ["ld.lld: error: undefined symbol: uart_send\n>>> referenced by app.c:3\n>>>               app.o:(gpio_read)\n",
       "Undefined symbols for architecture arm64:\n  \"_uart_send\", referenced from:\n      _gpio_read in app.o\n",
       "app.c:(.text.gpio_read+0x9): undefined reference to `uart_send'\n",
       "app.c:(.gpio_read+0x9): undefined reference to `uart_send'\n",
       "app.o: In function `gpio_read':\napp.c:3: undefined reference to `uart_send'\n"].each do |output|
        expect( notice( output ) ).not_to include( 'CMock left' ), output
        expect( notice( output.sub( 'uart_send', 'gpio_read' ) ) ).to include( 'its inline function gpio_read() out' ), output
      end
    end

    it 'names no function whose body the copy keeps' do
      @files['mocks/gpio.h'] = @files['./src/gpio.h']
      expect( notice( "undefined reference to `gpio_read'" ) ).not_to include( 'CMock left' )
    end

    it 'gives its other guidance where only the header is not on the disk' do
      @files.delete( './src/gpio.h' )
      expect( notice( "undefined reference to `gpio_read'" ) ).to include( "POSSIBLE CAUSES:\n• This test lacks" )
    end

    it 'names no function that the mock defines' do
      @files['mocks/mock_gpio.c'] = "int gpio_read(int pin)\n{\n}\n"
      expect( notice( "undefined reference to `gpio_read'" ) ).not_to include( 'CMock left' )
    end

    # GNU ld and MSVC name the files that lack a symbol
    it 'names no function whose name is only part of a path' do
      ["src/gpio/app.o: in function `run':\nsrc/gpio/app.c:3: undefined reference to `uart_send'\n",
       "gpio.o: undefined reference to `uart_send'\n",
       "build\\gpio\\app.obj : error LNK2019: unresolved external symbol uart_send\n"].each do |output|
        expect( notice( output ) ).not_to include( 'CMock left' ), output
      end
      expect( notice( "Error: L6218E: Undefined symbol gpio (referred from gpio.o).\n" ) ).to include( 'its inline function gpio() out' )
    end

    it "names no function where a header, its copy or its mock's source is not on the disk" do
      ['mocks/gpio.h', './src/gpio.h', 'mocks/mock_gpio.c'].each do |gone|
        @files.delete( gone )
        expect( notice( "undefined reference to `gpio_read'" ) ).not_to include( 'CMock left' )
      end
    end
  end
end
