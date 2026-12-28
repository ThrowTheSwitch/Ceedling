
# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/includes/includes'
require 'ceedling/partials/partializer'
require 'ceedling/partials/partials'
require 'ceedling/partials/partializer_config'
require 'ceedling/includes/header_search'
require 'ceedling/includes/prioritized_headers'
require 'ceedling/paths/collection_index'
require 'ceedling/filename_extension'
require 'ceedling/reportinator'
require 'ceedling/c_extractor/c_extractor_types'
require 'ceedling/c_extractor/c_extractor_defined_type'
require 'ostruct'

describe Partializer do
  before(:each) do
    @partializer_helper = double("PartializerHelper")
    @file_finder        = double("FileFinder")
    @c_extractor        = double("CExtractor")
    @file_path_utils    = double("FilePathUtils")
    @reportinator       = Reportinator.new
    @loginator          = double("Loginator").as_null_object

    # Guard extraction reads the module's own header text through these two.
    @preprocessinator_reconstructor = double("PreprocessinatorReconstructor")
    @file_wrapper                   = double("FileWrapper")
    @partializer_reconciler         = double("PartializerReconciler")

    @configurator = double( "Configurator" )
    allow(@configurator).to receive(:paths_test).and_return( ['test'] )
    allow(@configurator).to receive(:paths_support).and_return( [] )
    allow(@configurator).to receive(:paths_include).and_return( ['include'] )
    allow(@configurator).to receive(:collection_mirror_roots_headers).and_return( ['test', 'include'] )

    @partializer = described_class.new(
      {
        :configurator                   => @configurator,
        :partializer_helper             => @partializer_helper,
        :partializer_reconciler         => @partializer_reconciler,
        :file_finder                    => @file_finder,
        :c_extractor                    => @c_extractor,
        :file_path_utils                => @file_path_utils,
        :preprocessinator_reconstructor => @preprocessinator_reconstructor,
        :file_wrapper                   => @file_wrapper,
        :reportinator                   => @reportinator,
        :loginator                      => @loginator
      }
    )

    # Logging happens in production use only and is not directly tested.
    # Silence all private logging helpers so that test doubles for extracted
    # functions and variable declarations do not need .signature / .text stubs.
    allow(@partializer).to receive(:_log_module_contents)
    allow(@partializer).to receive(:_log_impl_functions)
    allow(@partializer).to receive(:_log_interface_functions)
  end

  # A stand-in for another partialized module's config. Only the two visibility types matter to
  # include remapping: a non-nil mocks type means that module has a generated interface header
  # to redirect to.
  def make_partial_config(mocks_type: nil, tests_type: nil, header: nil)
    OpenStruct.new(
      mocks: OpenStruct.new(type: mocks_type),
      tests: OpenStruct.new(type: tests_type),
      header: OpenStruct.new(filepath: header)
    )
  end

  ###
  ### populate_filepaths()
  ###

  context "#populate_filepaths" do
    def make_tests(present:)
      OpenStruct.new(present?: present)
    end

    def make_mocks(present:, type: nil)
      OpenStruct.new(present?: present, type: type)
    end

    def make_config(tests:, mocks:)
      OpenStruct.new(
        tests:  tests,
        mocks:  mocks,
        header: OpenStruct.new(filepath: nil),
        source: OpenStruct.new(filepath: nil)
      )
    end

    it "returns the configs hash unchanged when empty" do
      result = @partializer.populate_filepaths({})
      expect(result).to eq({})
    end

    # --- Resolution against this test's own search paths ---
    #
    # A module's header is resolved against the ordered collection its own test would
    # search, so a TEST_INCLUDE_PATH() in that test decides the outcome. Resolving
    # against one project-wide collection instead lets two modules sharing a basename
    # collapse to whichever appears first, regardless of which test asked.
    context "resolving against a caller's collection" do
      it "forwards the collection it is given to the header lookup" do
        configs = { 'config' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }
        ordered = ['include/drivers/uart/config.h']

        expect(@file_finder).to receive(:find_header_file)
          .with('config', :ignore, collection: ordered)
          .and_return('include/drivers/uart/config.h')
        allow(@file_finder).to receive(:find_source_file).and_return('src/drivers/uart/config.c')
        allow(PathMirror).to receive(:relative_subdir).and_return('drivers/uart')

        @partializer.populate_filepaths(configs, collection: ordered)
      end
    end

    # A bare module name says nothing about which directory it meant, so pairing one
    # module's header with another module's source is possible. Narrowing the source
    # lookup by the resolved header's own directory removes that mismatch.
    context "a bare module name whose header resolved under a directory" do
      before(:each) do
        @configs = { 'config' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }
        allow(@file_finder).to receive(:find_header_file).and_return('include/drivers/uart/config.h')
        allow(PathMirror).to receive(:relative_subdir).and_return('drivers/uart')
      end

      it "looks the source up under that same directory" do
        expect(@file_finder).to receive(:find_source_file)
          .with('drivers/uart/config', :ignore)
          .and_return('src/drivers/uart/config.c')

        @partializer.populate_filepaths(@configs)

        expect(@configs['config'].source.filepath).to eq('src/drivers/uart/config.c')
      end

      # A project whose source and include trees do not mirror one another has a
      # header under a directory and a source that is not. The bare name still has to
      # work there.
      it "falls back to the bare name when nothing sits under that directory" do
        allow(@file_finder).to receive(:find_source_file).with('drivers/uart/config', :ignore).and_return(nil)
        expect(@file_finder).to receive(:find_source_file).with('config', :ignore).and_return('src/config.c')

        @partializer.populate_filepaths(@configs)

        expect(@configs['config'].source.filepath).to eq('src/config.c')
      end
    end

    context "a bare module name whose header resolved directly in a root" do
      it "looks the source up by the bare name alone" do
        configs = { 'config' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }
        allow(@file_finder).to receive(:find_header_file).and_return('include/config.h')
        allow(PathMirror).to receive(:relative_subdir).and_return('')

        expect(@file_finder).to receive(:find_source_file).with('config', :ignore).once.and_return('src/config.c')

        @partializer.populate_filepaths(configs)
      end
    end

    # A module named by directory was spelled out by its author, so both lookups use it
    # verbatim and neither falls back to a bare name. Falling back would defeat the
    # point of naming the directory.
    context "a module named by directory" do
      it "looks both the header and the source up verbatim" do
        configs = { 'drivers/uart/config' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }

        allow(@file_finder).to receive(:find_header_file).and_return('include/drivers/uart/config.h')
        expect(@file_finder).to receive(:find_source_file)
          .with('drivers/uart/config', :ignore).once
          .and_return('src/drivers/uart/config.c')

        @partializer.populate_filepaths(configs)
      end

      # A module is a source, a header, or both
      it "resolves a module with a source and no header" do
        configs = { 'drivers/calc' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }

        allow(@file_finder).to receive(:find_header_file).and_return(nil)
        allow(@file_finder).to receive(:find_source_file).with('drivers/calc', :ignore).and_return('src/drivers/calc.c')

        @partializer.populate_filepaths(configs)

        expect(configs['drivers/calc'].source.filepath).to eq('src/drivers/calc.c')
      end

      # A bare name names no directory, so matching nothing keeps the older degenerate Partial
      it "doesn't raise for a bare module name that matches no file" do
        configs = { 'confg' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }

        allow(@file_finder).to receive(:find_header_file).and_return(nil)
        allow(@file_finder).to receive(:find_source_file).and_return(nil)

        expect { @partializer.populate_filepaths(configs) }.to_not raise_error
      end

      it "raises when it names no file, neither a header nor a source" do
        allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( '.h' ) )
        configs = { 'drivers/uart/confg' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }

        allow(@file_finder).to receive(:find_header_file).and_return(nil)
        allow(@file_finder).to receive(:find_source_file).and_return(nil)

        expect {
          @partializer.populate_filepaths(configs)
        }.to raise_error( CeedlingException, /drivers\/uart\/confg/ )
      end
    end

    context "a Partial that only mocks public functions" do
      it "never looks up a source when a header declares its functions, whichever way its module was named" do
        ['config', 'drivers/uart/config'].each do |name|
          configs = { name => make_config( tests: make_tests(present: false), mocks: make_mocks(present: true, type: Partials::PUBLIC) ) }

          allow(@file_finder).to receive(:find_header_file).and_return('include/drivers/uart/config.h')
          expect(@file_finder).to_not receive(:find_source_file)

          @partializer.populate_filepaths(configs)
        end
      end

      # Without a header, the source holds the module's public functions
      it "looks up the source of a module with no header, whichever way its module was named" do
        ['calc', 'drivers/calc'].each do |name|
          configs = { name => make_config( tests: make_tests(present: false), mocks: make_mocks(present: true, type: Partials::PUBLIC) ) }

          allow(@file_finder).to receive(:find_header_file).and_return(nil)
          allow(@file_finder).to receive(:find_source_file).with(name, :ignore).and_return('src/drivers/calc.c')

          @partializer.populate_filepaths(configs)

          expect(configs[name].source.filepath).to eq('src/drivers/calc.c')
        end
      end
    end

    # A module's real files, looked up through the search its test's compiler makes
    context "with the test's header search" do
      before(:each) do
        allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( ['.h', '.hpp'] ) )
        # No symlinks, so a path's one spelling comes from its text
        allow(ProjectPaths).to receive(:canonical) { |path| ProjectPaths.relative( ProjectPaths.absolute( path ) ) }
      end

      # A search of `paths` over a project holding only `headers`
      def search_of(paths, headers)
        lister = lambda do |dir|
          headers.select { |header| ProjectPaths.absolute( File.dirname( header ) ) == ProjectPaths.absolute( dir ) }
                 .map { |header| File.join( dir, File.basename( header ) ) }
        end
        return HeaderSearch.new( paths, lister )
      end

      # The header lookup's own collection, in the order given
      def ranked(headers)
        return PrioritizedHeaders.new( CollectionIndex.new( PathList.new( headers ) ) ) { |found| found }
      end

      def config_of(name, tests: nil, mocks: nil)
        return PartializerConfig::Config.new(
          module: name,
          tests:  PartializerConfig::PartialFunctions.new( type: tests ),
          mocks:  PartializerConfig::PartialFunctions.new( type: mocks )
        )
      end

      # One module's config after its files are found. `header` and `source` are what the lookups give.
      def populate(name, header:, source:, search:, headers: [], tests: Partials::PUBLIC, mocks: nil, defines: [])
        config = config_of( name, tests: tests, mocks: mocks )
        allow(@file_finder).to receive(:find_header_file).and_return( header )
        allow(@file_finder).to receive(:find_source_file).and_return( source )
        @partializer.populate_filepaths( { name => config }, collection: ranked( headers ), search: search, test_filepath: 'test/test_a.c', defines: defines )
        return config
      end

      context "where the lookup finds no header" do
        it "keeps the header the search finds apart from a Partial built from its source" do
          config = populate( 'src/drivers/uart', header: nil, source: 'src/drivers/uart.c', search: search_of( ['.'], ['src/drivers/uart.h'] ) )

          expect(config.header.filepath).to be_nil
          expect(config.header.searched_filepath).to eq( 'src/drivers/uart.h' )
        end

        it "takes the header the search finds for a module named by directory with no source" do
          config = populate( 'src/drivers/uart', header: nil, source: nil, search: search_of( ['.'], ['src/drivers/uart.h'] ) )

          expect(config.header.filepath).to eq( 'src/drivers/uart.h' )
          expect(config.header.searched_filepath).to be_nil
        end

        # Such a Partial builds with nothing in it, so the header can only be an addition
        it "keeps the header the search finds apart for a bare name with no source" do
          config = populate( 'uart', header: nil, source: nil, search: search_of( ['src'], ['src/uart.h'] ) )

          expect(config.header.filepath).to be_nil
          expect(config.header.searched_filepath).to eq( 'src/uart.h' )
        end

        it "looks for each header extension" do
          config = populate( 'drivers/uart', header: nil, source: 'src/drivers/uart.c', search: search_of( ['src'], ['src/drivers/uart.hpp'] ) )

          expect(config.header.searched_filepath).to eq( 'src/drivers/uart.hpp' )
        end

        # The search also matches the end of a path, which no compiler does
        it "records no header that only the end of its path matches" do
          config = populate( 'drivers/uart', header: nil, source: 'src/drivers/uart.c', search: search_of( ['src/drivers'], ['src/drivers/uart.h'] ) )

          expect(config.header.searched_filepath).to be_nil
        end
      end

      it "takes the first header extension configured where the search finds more than one" do
        config = populate( 'drivers/uart', header: nil, source: 'src/drivers/uart.c', search: search_of( ['src'], ['src/drivers/uart.hpp', 'src/drivers/uart.h'] ) )

        expect(config.header.searched_filepath).to eq( 'src/drivers/uart.h' )
      end

      it "finds the source of a module both tested and mocked by its public functions" do
        config = populate( 'drivers/uart', header: 'src/drivers/uart.h', source: 'src/drivers/uart.c', search: search_of( ['src'], ['src/drivers/uart.h'] ),
                           tests: Partials::PUBLIC, mocks: Partials::PUBLIC )

        expect(config.source.filepath).to eq( 'src/drivers/uart.c' )
      end

      it "records no searched header beside one the lookup finds" do
        config = populate( 'drivers/uart', header: 'src/drivers/uart.h', source: 'src/drivers/uart.c', search: search_of( ['src'], ['src/drivers/uart.h'] ) )

        expect(config.header.filepath).to eq( 'src/drivers/uart.h' )
        expect(config.header.searched_filepath).to be_nil
      end

      context "where the compiler would read another header" do
        before(:each) do
          @headers = ['lib/drivers/sensor.h', 'src/drivers/sensor.h']
          @logged  = []
          allow(@loginator).to receive(:log_once) { |message, *how, cause:| @logged << [message, how, cause] }
        end

        def message
          expect(@logged.length).to eq( 1 )
          return @logged.first.first
        end

        def explain(name = 'drivers/sensor', paths: ['lib/drivers', 'src'], header: 'lib/drivers/sensor.h', **options)
          return populate( name, header: header, source: 'lib/drivers/sensor.c', headers: @headers, search: search_of( paths, @headers ), **options )
        end

        it "keeps the header it found and says which one the compiler reads" do
          config = explain( tests: Partials::ACCUMULATE )

          expect(config.header.filepath).to eq( 'lib/drivers/sensor.h' )
          expect(message).to eq( <<~TEXT )
            'test/test_a.c' may test a Partial of the wrong module. TEST_PARTIAL_MODULE_AT(drivers, sensor) uses 'lib/drivers/sensor.h', but the compiler would read 'src/drivers/sensor.h' for #include "drivers/sensor.h".

            HOW THIS HAPPENS: Ceedling matched the end of the header's path, as earlier releases do, and 'lib/drivers/' comes first.

            NOTE: A future release will use the header the compiler reads.

            To use 'src/drivers/sensor.h' now, write 'src/drivers' for 'drivers' in each Partial directive for this module, and add '.' to :paths ↳ :include.
          TEXT
        end

        it "says nothing where the header it found is itself a symlink to the other" do
          allow(ProjectPaths).to receive(:canonical) { |path| path.sub( 'lib/', 'src/' ) }
          explain

          expect(@logged).to be_empty
        end

        # One change settles the cause for every test, so the test takes no part in it
        it "logs a notice once for its cause, which leaves out the test" do
          explain

          _, how, cause = @logged.first
          expect(how).to eq( [Verbosity::COMPLAIN, LogLabels::NOTICE] )
          expect(cause).to eq( [:partial_header, 'drivers/sensor.h', 'lib/drivers/sensor.h', 'src/drivers/sensor.h'] )
        end

        it "says a Mock Partial may mock the wrong module" do
          explain( tests: nil, mocks: Partials::PUBLIC )

          expect(message).to start_with( "'test/test_a.c' may mock the wrong module. MOCK_PARTIAL_PUBLIC_MODULE_AT(drivers, sensor) uses" )
        end

        it "names a module both tested and mocked by its test directive" do
          explain( tests: Partials::PRIVATE, mocks: Partials::PUBLIC )

          expect(message).to start_with( "'test/test_a.c' may test a Partial of the wrong module. TEST_PARTIAL_PRIVATE_MODULE_AT(drivers, sensor) uses" )
        end

        it "names the directive each choice of functions comes from" do
          { Partials::PUBLIC => 'PUBLIC_', Partials::PRIVATE => 'PRIVATE_', Partials::DEDUCT => 'ALL_', Partials::ACCUMULATE => '' }.each do |type, scope|
            @logged.clear
            explain( tests: type )
            expect(message).to include( " TEST_PARTIAL_#{scope}MODULE_AT(drivers, sensor) uses" )
          end
        end

        # A search path listed alone collects only the headers directly in it
        it "offers the longer name of a header the lookup's collection doesn't hold" do
          populate( 'drivers/sensor', header: 'lib/drivers/sensor.h', source: 'lib/drivers/sensor.c', headers: ['lib/drivers/sensor.h'],
                                      search: search_of( ['lib/drivers', 'src'], @headers ) )

          expect(message).to include( "write 'src/drivers' for 'drivers' in each Partial directive for this module, and add '.' to" )
        end

        it "asks for the text with the extension of the header it found" do
          @headers = ['lib/drivers/sensor.hpp', 'src/drivers/sensor.hpp']
          explain( header: 'lib/drivers/sensor.hpp' )

          expect(message).to include( 'for #include "drivers/sensor.hpp"' )
        end

        it "names the earlier search path from the project's directory" do
          explain( paths: ['./lib/drivers', 'src'] )

          expect(message).to include( "and 'lib/drivers/' comes first" )
        end

        it "leaves search order out where the header's search path comes later" do
          explain( paths: ['src', 'lib/drivers'] )

          expect(message).to include( "as earlier releases do.\n" )
        end

        it "leaves search order out where it didn't decide" do
          explain( paths: ['.', 'src'] )

          expect(message).to include( "as earlier releases do.\n" )
        end

        it "leaves search order out for a header below no search path" do
          @headers = ['extra/drivers/sensor.h', 'src/drivers/sensor.h']
          explain( paths: ['test', 'src'], header: 'extra/drivers/sensor.h' )

          expect(message).to include( "as earlier releases do.\n" )
        end

        it "leaves '.' out of its advice where the new text joins a search path already" do
          explain( paths: ['lib/drivers', 'src', '.'] )

          expect(message).to end_with( "in each Partial directive for this module.\n" )
        end

        it "offers a bare name the directive that takes a directory" do
          explain( 'sensor', paths: ['src/drivers', 'lib/drivers'] )

          expect(message).to include( ' TEST_PARTIAL_PUBLIC_MODULE(sensor) uses' )
          expect(message).to include( 'write the `_AT` form of each Partial directive for this module, as in TEST_PARTIAL_PUBLIC_MODULE_AT(src/drivers, sensor), and add' )
        end

        # The directive's macro would replace part of such a name, or break on it
        ['src/STM32F4', 'src/linux', 'src/unix', 'src/i386', 'src/_ARM_', 'src/HAL/f4', 'src/stm32 f4', "src/o'brien", 'src/a,b'].each do |directory|
          it "gives no advice for a header in #{directory}/, which no directive can name" do
            @headers = ['lib/drivers/sensor.h', "#{directory}/drivers/sensor.h"]
            explain( paths: ['lib/drivers', directory] )

            expect(message).to end_with( "NOTE: A future release will use the header the compiler reads.\n" )
          end
        end

        # Chip makers' own defines end in small letters, and a board's directory is often named for one
        ['STM32F407xx', 'nrf52=1', 'SIM(x)=x'].each do |define|
          it "gives no advice for a header in a directory the test defines by #{define}" do
            directory = "src/#{define[/\A\w+/]}"
            @headers  = ['lib/drivers/sensor.h', "#{directory}/drivers/sensor.h"]
            explain( paths: ['lib/drivers', directory], defines: ['TEST', define] )

            expect(message).to end_with( "NOTE: A future release will use the header the compiler reads.\n" )
          end
        end

        it "names a header in a directory whose name only holds a define's" do
          @headers = ['lib/drivers/sensor.h', 'src/nrf52840/drivers/sensor.h']
          explain( paths: ['lib/drivers', 'src/nrf52840'], defines: ['nrf52'] )

          expect(message).to include( "write 'src/nrf52840/drivers' for 'drivers'" )
        end

        it "names a header in a directory whose name only begins in capitals" do
          @headers = ['lib/drivers/sensor.h', 'src/STM32F4xx-v1.2/drivers/sensor.h']
          explain( paths: ['lib/drivers', 'src/STM32F4xx-v1.2'] )

          expect(message).to include( "write 'src/STM32F4xx-v1.2/drivers' for 'drivers'" )
        end

        # A mock of public functions reads its header alone
        it "offers the longer name where the module needs no source" do
          expect(@file_finder).to_not receive(:find_source_file)
          explain( tests: nil, mocks: Partials::PUBLIC )

          expect(message).to include( "To use 'src/drivers/sensor.h' now" )
        end

        it "says nothing where both are one file spelled two ways" do
          explain( paths: ['./lib'] )

          expect(@logged).to be_empty
        end

        it "says nothing where both are one file through a symlink" do
          allow(ProjectPaths).to receive(:canonical).and_return( 'lib/drivers/sensor.h' )
          explain

          expect(@logged).to be_empty
        end

        it "says nothing where the compiler finds only a header of another extension" do
          @headers = ['lib/drivers/sensor.h', 'src/drivers/sensor.hpp']
          explain

          expect(@logged).to be_empty
        end

        context "with no advice that works" do
          def expect_no_advice
            expect(message).to end_with( "NOTE: A future release will use the header the compiler reads.\n" )
          end

          it "offers none for a header beside the project's directory" do
            @headers = ['lib/drivers/sensor.h', '../shared/drivers/sensor.h']
            explain( paths: ['lib/drivers', '../shared'] )

            expect_no_advice
          end

          it "offers none for a header on another drive" do
            allow(ProjectPaths).to receive(:canonical) { |path| path.start_with?( 'src/' ) ? "D:/#{path}" : path }
            explain

            expect_no_advice
          end

          it "offers none for a header directly in the project's directory" do
            @headers = ['lib/sensor.h', 'sensor.h']
            explain( 'sensor', paths: ['.'], header: 'lib/sensor.h' )

            expect_no_advice
          end

          it "offers none where the longer name would find another header" do
            @headers = ['lib/src/drivers/sensor.h', 'src/drivers/sensor.h']
            explain( paths: ['lib/src/drivers', 'src'], header: 'lib/src/drivers/sensor.h' )

            expect_no_advice
          end

          it "offers none where the compiler would read another header for the longer text" do
            @headers = ['lib/drivers/sensor.h', 'src/drivers/sensor.h', 'lib/src/drivers/sensor.h']
            populate( 'drivers/sensor', header: 'lib/drivers/sensor.h', source: 'lib/drivers/sensor.c', headers: @headers.first( 2 ),
                                        search: search_of( ['src', 'lib'], @headers ) )

            expect_no_advice
          end

          it "offers none where the longer name would find no source" do
            allow(@file_finder).to receive(:find_header_file).and_return( 'lib/drivers/sensor.h' )
            allow(@file_finder).to receive(:find_source_file).with( 'drivers/sensor', :ignore ).and_return( 'code/drivers/sensor.c' )
            allow(@file_finder).to receive(:find_source_file).with( 'src/drivers/sensor', :silent ).and_return( nil )
            @partializer.populate_filepaths(
              { 'drivers/sensor' => config_of( 'drivers/sensor', tests: Partials::PUBLIC ) },
              collection: ranked( @headers ), search: search_of( ['lib/drivers', 'src'], @headers ), test_filepath: 'test/test_a.c'
            )

            expect_no_advice
          end
        end
      end

      context "where a module named by directory has neither file" do
        def refusal(name, **types)
          populate( name, header: nil, source: nil, search: search_of( ['src'], [] ), **types )
          return nil
        rescue CeedlingException => e
          return e.message
        end

        it "names the test and its directive, what was looked for, and what to change" do
          expect(refusal( 'drivers/sensor', tests: Partials::ACCUMULATE )).to eq( <<~TEXT )
            'test/test_a.c' can't be built. TEST_PARTIAL_MODULE_AT(drivers, sensor) names no header or source file.

            HOW THIS HAPPENS: Ceedling looked for 'drivers/sensor.h' or 'drivers/sensor.hpp' in each of this test's search paths, then for a header or source file whose path ends with 'drivers/sensor'.

            OPTIONS:
            1. Check the spelling of the module and its directory.
            2. List the module's own directory in :paths ↳ :include, and in :paths ↳ :source too if it holds a source file.
          TEXT
        end

        it "names a Mock Partial's own directive" do
          expect(refusal( 'src/hal/sensor', tests: nil, mocks: Partials::PRIVATE )).to include( 'MOCK_PARTIAL_PRIVATE_MODULE_AT(src/hal, sensor) names no' )
        end

        it "lets a bare name with no files pass" do
          expect(refusal( 'sensor' )).to be_nil
        end
      end
    end

    it "populates header and source for a test config" do
      configs = { 'mod' => make_config(tests: make_tests(present: true), mocks: make_mocks(present: false)) }

      allow(@file_finder).to receive(:find_header_file).with('mod', :ignore, collection: nil).and_return('mod.h')
      allow(@file_finder).to receive(:find_source_file).with('mod', :ignore).and_return('mod.c')

      @partializer.populate_filepaths(configs)

      expect(configs['mod'].header.filepath).to eq('mod.h')
      expect(configs['mod'].source.filepath).to eq('mod.c')
    end

    it "populates header only for mock-public config" do
      configs = { 'mod' => make_config(tests: make_tests(present: false), mocks: make_mocks(present: true, type: Partials::PUBLIC)) }

      allow(@file_finder).to receive(:find_header_file).with('mod', :ignore, collection: nil).and_return('mod.h')
      expect(@file_finder).not_to receive(:find_source_file)

      @partializer.populate_filepaths(configs)

      expect(configs['mod'].header.filepath).to eq('mod.h')
      expect(configs['mod'].source.filepath).to be_nil
    end

    it "populates header and source for mock-private config" do
      configs = { 'mod' => make_config(tests: make_tests(present: false), mocks: make_mocks(present: true, type: Partials::PRIVATE)) }

      allow(@file_finder).to receive(:find_header_file).with('mod', :ignore, collection: nil).and_return('mod.h')
      allow(@file_finder).to receive(:find_source_file).with('mod', :ignore).and_return('mod.c')

      @partializer.populate_filepaths(configs)

      expect(configs['mod'].header.filepath).to eq('mod.h')
      expect(configs['mod'].source.filepath).to eq('mod.c')
    end

    it "populates header and source when mocks.type is nil" do
      configs = { 'mod' => make_config(tests: make_tests(present: false), mocks: make_mocks(present: true, type: nil)) }

      allow(@file_finder).to receive(:find_header_file).with('mod', :ignore, collection: nil).and_return('mod.h')
      allow(@file_finder).to receive(:find_source_file).with('mod', :ignore).and_return('mod.c')

      @partializer.populate_filepaths(configs)

      expect(configs['mod'].header.filepath).to eq('mod.h')
      expect(configs['mod'].source.filepath).to eq('mod.c')
    end

    it "records the test file in every Partial's configuration" do
      configs = %w[a b].to_h { |name| [name, PartializerConfig::Config.new( module: name )] }
      allow(@file_finder).to receive(:find_header_file).and_return( 'x.h' )
      allow(@file_finder).to receive(:find_source_file).and_return( 'x.c' )

      @partializer.populate_filepaths( configs, test_filepath: 'test/test_a.c' )

      expect( configs.values.map( &:test_filepath ) ).to eq( ['test/test_a.c', 'test/test_a.c'] )
    end

    it "handles multiple modules independently" do
      configs = {
        'a' => make_config(tests: make_tests(present: true),  mocks: make_mocks(present: false)),
        'b' => make_config(tests: make_tests(present: false), mocks: make_mocks(present: true, type: Partials::PUBLIC))
      }

      allow(@file_finder).to receive(:find_header_file).with('a', :ignore, collection: nil).and_return('a.h')
      allow(@file_finder).to receive(:find_source_file).with('a', :ignore).and_return('a.c')
      allow(@file_finder).to receive(:find_header_file).with('b', :ignore, collection: nil).and_return('b.h')
      expect(@file_finder).not_to receive(:find_source_file).with('b', :ignore)

      @partializer.populate_filepaths(configs)

      expect(configs['a'].header.filepath).to eq('a.h')
      expect(configs['a'].source.filepath).to eq('a.c')
      expect(configs['b'].header.filepath).to eq('b.h')
      expect(configs['b'].source.filepath).to be_nil
    end
  end

  ###
  ### validate_config()
  ###

  context "#validate_config" do
    it "delegates to three validation helpers in order" do
      c_module = double("CModule")
      config   = double("Config", fallback?: false)
      name     = "test_foo"

      expect(@partializer_helper).to receive(:validate_function_names_exist)
        .with(c_module, config, name).ordered
      expect(@partializer_helper).to receive(:validate_no_additions_subtractions_overlap)
        .with(config, name).ordered
      expect(@partializer_helper).to receive(:validate_additions_subtractions_visibility)
        .with(c_module, config, name).ordered

      @partializer.validate_config(c_module: c_module, config: config, name: name)
    end

    # The fourth check only applies where preprocessing resolved less than it could, so the
    # accurate path must not pay for it. The Partial's own files say which path ran.
    it "does not check fallback sufficiency when preprocessing was accurate" do
      allow(@partializer_helper).to receive(:validate_function_names_exist)
      allow(@partializer_helper).to receive(:validate_no_additions_subtractions_overlap)
      allow(@partializer_helper).to receive(:validate_additions_subtractions_visibility)

      expect(@partializer_helper).not_to receive(:validate_fallback_sufficiency)

      @partializer.validate_config(
        c_module: double("CModule"), config: double("Config", fallback?: false), name: 'test_foo'
      )
    end

    it "hands the module's own header and source text to the fallback sufficiency check" do
      allow(@partializer_helper).to receive(:validate_function_names_exist)
      allow(@partializer_helper).to receive(:validate_no_additions_subtractions_overlap)
      allow(@partializer_helper).to receive(:validate_additions_subtractions_visibility)

      config = PartializerConfig::Config.new(
        module: 'Foo',
        header: Partials::ConfigFileInfo.new( filepath: 'src/Foo.h', assembled_filepath: 'build/Foo.h', fallback: true ),
        source: Partials::ConfigFileInfo.new( filepath: 'src/Foo.c', assembled_filepath: 'build/Foo.c', fallback: true )
      )

      allow(@file_wrapper).to receive(:read).with('src/Foo.h').and_return('header text')
      allow(@file_wrapper).to receive(:read).with('src/Foo.c').and_return('source text')

      expect(@partializer_helper).to receive(:validate_fallback_sufficiency).with(
        name: 'test_foo',
        module_name: 'Foo',
        files: { 'src/Foo.h' => 'header text', 'src/Foo.c' => 'source text' }
      )

      @partializer.validate_config(
        c_module: double("CModule"), config: config, name: 'test_foo'
      )
    end

    # A declaration-only Partial is a prototype with no matching definition, which leaves its
    # source filepath legitimately nil.
    it "skips a Partial's absent source file rather than reading nil" do
      allow(@partializer_helper).to receive(:validate_function_names_exist)
      allow(@partializer_helper).to receive(:validate_no_additions_subtractions_overlap)
      allow(@partializer_helper).to receive(:validate_additions_subtractions_visibility)

      config = PartializerConfig::Config.new(
        module: 'Foo',
        header: Partials::ConfigFileInfo.new( filepath: 'src/Foo.h', assembled_filepath: 'build/Foo.h', fallback: true ),
        source: Partials::ConfigFileInfo.new( filepath: nil )
      )

      allow(@file_wrapper).to receive(:read).with('src/Foo.h').and_return('header text')

      expect(@partializer_helper).to receive(:validate_fallback_sufficiency).with(
        name: 'test_foo', module_name: 'Foo', files: { 'src/Foo.h' => 'header text' }
      )

      @partializer.validate_config(
        c_module: double("CModule"), config: config, name: 'test_foo'
      )
    end

    # Fallback's limits belong to the file that fell back, so an accurately preprocessed one is
    # never refused for a computed #include fallback can't resolve
    it "checks only the module files preprocessed in fallback" do
      allow(@partializer_helper).to receive(:validate_function_names_exist)
      allow(@partializer_helper).to receive(:validate_no_additions_subtractions_overlap)
      allow(@partializer_helper).to receive(:validate_additions_subtractions_visibility)

      config = PartializerConfig::Config.new(
        module: 'Foo',
        header: Partials::ConfigFileInfo.new( filepath: 'src/Foo.h', assembled_filepath: 'build/Foo.h', fallback: true ),
        source: Partials::ConfigFileInfo.new( filepath: 'src/Foo.c', assembled_filepath: 'build/Foo.c', fallback: false )
      )

      allow(@file_wrapper).to receive(:read).with('src/Foo.h').and_return('header text')
      expect(@file_wrapper).not_to receive(:read).with('src/Foo.c')

      expect(@partializer_helper).to receive(:validate_fallback_sufficiency).with(
        name: 'test_foo', module_name: 'Foo', files: { 'src/Foo.h' => 'header text' }
      )

      @partializer.validate_config( c_module: double("CModule"), config: config, name: 'test_foo' )
    end
  end

  ###
  ### extract_module_include_guard()
  ###

  context "#extract_module_include_guard" do
    # Read from the original header, not the reconstituted copy: that copy carries a synthetic
    # guard which #sanitize then strips, and fallback preprocessing excludes a guard from the
    # macros it recovers. Neither is a dependable source for the name to spoof.
    it "reads the module's own header and returns the guard found" do
      expect(@file_wrapper).to receive(:read)
        .with('src/Foo.h')
        .and_return("#ifndef FOO_H\n#define FOO_H\n")
      allow(@preprocessinator_reconstructor).to receive(:extract_include_guard)
        .with("#ifndef FOO_H\n#define FOO_H\n")
        .and_return('FOO_H')

      expect( @partializer.extract_module_include_guard('src/Foo.h') ).to eq('FOO_H')
    end

    # A `#pragma once` header offers no macro any generated file could define, which is what a
    # nil return means to every caller.
    it "returns nil when the header carries no guard macro" do
      allow(@file_wrapper).to receive(:read).and_return("#pragma once\n")
      allow(@preprocessinator_reconstructor).to receive(:extract_include_guard).and_return(nil)

      expect( @partializer.extract_module_include_guard('src/Foo.h') ).to be_nil
    end

    it "returns nil for an absent filepath without reading anything" do
      expect(@file_wrapper).not_to receive(:read)

      expect( @partializer.extract_module_include_guard(nil) ).to be_nil
    end
  end

  ###
  ### sanitize()
  ###

  context "#sanitize" do
    def make_macro(text)
      CExtractorTypes::CStatement.new(text: text, line_num: 1)
    end

    def make_module(macros: [], sequence: nil)
      m = CExtractorTypes::CModule.new
      m.macro_definitions = macros.dup
      m.element_sequence  = sequence || macros.dup
      m
    end

    it "leaves macro_definitions unchanged when no macro carries a generated include guard" do
      macro = make_macro('#define MY_GUARD_H')
      mod   = make_module(macros: [macro])

      @partializer.sanitize(mod)

      expect(mod.macro_definitions).to eq([macro])
    end

    it "leaves element_sequence unchanged when no macro carries a generated include guard" do
      macro = make_macro('#define MY_GUARD_H')
      mod   = make_module(macros: [macro])

      @partializer.sanitize(mod)

      expect(mod.element_sequence).to eq([macro])
    end

    it "removes macros carrying a generated include guard from macro_definitions" do
      generated = make_macro('#ifndef GEN0123ABCD_FOO_H_CEEDLING')
      kept      = make_macro('#define MY_DEFINE 1')
      mod       = make_module(macros: [generated, kept])

      @partializer.sanitize(mod)

      expect(mod.macro_definitions).to eq([kept])
      expect(mod.macro_definitions).not_to include(generated)
    end

    it "removes the same macro objects from element_sequence" do
      generated = make_macro('#ifndef GEN0123ABCD_BAR_H_CEEDLING')
      kept      = make_macro('#define MY_DEFINE 2')
      mod       = make_module(macros: [generated, kept])

      @partializer.sanitize(mod)

      expect(mod.element_sequence).not_to include(generated)
      expect(mod.element_sequence).to include(kept)
    end

    it "removes all macros when every macro carries a generated include guard" do
      m1  = make_macro('#ifndef GEN0123ABCD_A_H_CEEDLING')
      m2  = make_macro('#define GEN0123ABCD_A_H_CEEDLING')
      mod = make_module(macros: [m1, m2])

      @partializer.sanitize(mod)

      expect(mod.macro_definitions).to be_empty
      expect(mod.element_sequence).to be_empty
    end

    # A generated guard opens with GEN and eight hex digits and closes with _CEEDLING, each
    # at an identifier boundary, so a macro merely resembling one stays
    it "keeps macros whose names only resemble a generated include guard" do
      lookalikes = [
        make_macro('#define MY_GEN0123ABCD_FOO_H_CEEDLING 1'),
        make_macro('#define GEN0123ABCD_FOO_H_CEEDLING_LIMIT 2'),
        make_macro('#define GEN0123ABC_FOO_H_CEEDLING 3'),
        make_macro('#define GEN0123ABCD_CEEDLING 4')
      ]
      mod = make_module(macros: lookalikes)

      @partializer.sanitize(mod)

      expect(mod.macro_definitions).to eq(lookalikes)
    end

    # The real header's own guard survives preprocessing too, and every generated file states it
    # deliberately. A carried copy would only repeat it.
    it "removes the real header's own guard when given it" do
      guard = make_macro('#define MY_MODULE_H')
      kept  = make_macro('#define MY_DEFINE 1')
      mod   = make_module(macros: [guard, kept])

      @partializer.sanitize(mod, include_guard: 'MY_MODULE_H')

      expect(mod.macro_definitions).to eq([kept])
      expect(mod.element_sequence).to eq([kept])
    end

    # A macro whose name merely begins with the guard's, and a guard-named macro carrying a
    # value, are neither of them the guard statement
    it "keeps a macro whose name only resembles the real header's guard" do
      lookalikes = [make_macro('#define MY_MODULE_H_LIMIT 8'), make_macro('#define MY_MODULE_H 2')]
      mod        = make_module(macros: lookalikes)

      @partializer.sanitize(mod, include_guard: 'MY_MODULE_H')

      expect(mod.macro_definitions).to eq(lookalikes)
    end

    it "does not remove non-macro elements from element_sequence" do
      generated  = make_macro('#ifndef GEN0123ABCD_C_H_CEEDLING')
      other_elem = double('CFunction', text: 'void foo(void){}')
      mod = CExtractorTypes::CModule.new
      mod.macro_definitions = [generated]
      mod.element_sequence  = [generated, other_elem]

      @partializer.sanitize(mod)

      expect(mod.element_sequence).to include(other_elem)
      expect(mod.element_sequence).not_to include(generated)
    end

    it "handles empty macro_definitions without error" do
      mod = make_module(macros: [])

      expect { @partializer.sanitize(mod) }.not_to raise_error
      expect(mod.macro_definitions).to be_empty
      expect(mod.element_sequence).to be_empty
    end
  end

  ###
  ### validate_extracted_functions()
  ###

  context "#plan_carry" do
    before(:each) do
      allow(@file_wrapper).to receive(:read).with( 'src/engine.h' ).and_return( "int engine_get(void);\n" )
    end

    it "returns the helper's plan for the module and both selections" do
      c_module = CExtractorTypes::CModule.new
      impl     = [Partials.manufacture_function_definition( name: 'get', signature: 'int get(void)', code_block: '' )]
      plan     = Partials::CarryPlan.new

      expect(@partializer_helper).to receive(:plan_carry).with(
        c_module: c_module, impl: impl, interface: nil, fallback: false, header_guarded: true
      ).and_return( plan )

      result = @partializer.plan_carry(
        test: 'test_foo', c_module: c_module, impl: impl, interface: nil, header_guarded: true, config: carry_config( 'Foo' )
      )

      expect( result ).to equal( plan )
    end

    # Fallback can keep two copies of one function from a file it read without resolving it
    it "plans for fallback when any file the module is extracted from fell back" do
      config = carry_config( 'Foo' )
      config.source.fallback = true

      expect(@partializer_helper).to receive(:plan_carry).with( hash_including( fallback: true ) ).and_return( Partials::CarryPlan.new )

      @partializer.plan_carry( test: 'test_foo', c_module: CExtractorTypes::CModule.new, impl: [], interface: nil, header_guarded: true, config: config )
    end

    def plan_for(prototypes: [], helpers: [], skipped: [])
      plan = Partials::CarryPlan.new
      prototypes.each { |sig, reason| plan.add_prototype( CExtractorTypes::CFunctionDeclaration.new( name: sig[/(\w+)\(/, 1], signature: sig ), reason ) }
      helpers.each do |name, reason|
        plan.add_helper( Partials.manufacture_function_definition( name: name, signature: "int #{name}(int v)", code_block: '' ), reason )
      end
      skipped.each { |name, kind| plan.skip( name, kind ) }
      plan
    end

    def carry_with(plan, pragma_once: false)
      allow(@partializer_helper).to receive(:plan_carry).and_return( plan )
      allow(@preprocessinator_reconstructor).to receive(:pragma_once?).and_return( pragma_once )
      @partializer.plan_carry(
        test: 'test_engine', c_module: CExtractorTypes::CModule.new, impl: [], interface: nil, header_guarded: true,
        config: carry_config( 'engine' )
      )
    end

    # A Partial whose files were preprocessed accurately, as stages 6 and 7 record them
    def carry_config(name, raw: {})
      PartializerConfig::Config.new(
        module: name, test_filepath: "test/test_#{name}.c",
        header: Partials::ConfigFileInfo.new( filepath: "src/#{name}.h", assembled_filepath: "build/#{name}.h", raw_directives_only_filepath: raw[:header] ),
        source: Partials::ConfigFileInfo.new( filepath: "src/#{name}.c", assembled_filepath: "build/#{name}.c", raw_directives_only_filepath: raw[:source] )
      )
    end

    # A match in the original file can't belong to a header that file includes
    it "locates each carried prototype in the text of the file it came from" do
      header_proto = CExtractorTypes::CFunctionDeclaration.new( name: 'tick', signature: 'int tick(void);', origin: :header )
      source_proto = CExtractorTypes::CFunctionDeclaration.new( name: 'twice', signature: 'extern inline int twice(void);', origin: :source )
      plan = Partials::CarryPlan.new
      plan.add_prototype( header_proto, 'external: no body in module' )
      plan.add_prototype( source_proto, 'external: no body in module' )
      allow(@partializer_helper).to receive(:plan_carry).and_return( plan )
      allow(@file_wrapper).to receive(:read).with('src/engine.h').and_return('header text')
      allow(@file_wrapper).to receive(:read).with('src/engine.c').and_return('source text')

      expect(@partializer_helper).to receive(:associate_declaration_line_numbers).with(
        decls: [header_proto], filepath: 'src/engine.h', text: 'header text'
      )
      expect(@partializer_helper).to receive(:associate_declaration_line_numbers).with(
        decls: [source_proto], filepath: 'src/engine.c', text: 'source text'
      )

      carry_with( plan )
    end

    # A prototype with no known file, or from a file the module lacks, is written without a #line
    it "searches no file for a prototype whose file is unknown" do
      unknown = CExtractorTypes::CFunctionDeclaration.new( name: 'tick', signature: 'int tick(void);', origin: nil )
      source  = CExtractorTypes::CFunctionDeclaration.new( name: 'twice', signature: 'int twice(void);', origin: :source )
      plan    = Partials::CarryPlan.new
      plan.add_prototype( unknown, 'external: no body in module' )
      plan.add_prototype( source, 'external: no body in module' )
      allow(@partializer_helper).to receive(:plan_carry).and_return( plan )

      expect(@file_wrapper).not_to receive(:read)
      expect(@partializer_helper).not_to receive(:associate_declaration_line_numbers)

      config = carry_config( 'engine' )
      config.source = Partials::ConfigFileInfo.new
      @partializer.plan_carry(
        test: 'test_engine', c_module: CExtractorTypes::CModule.new, impl: [], interface: nil, header_guarded: true, config: config
      )
    end

    it "reads no file when nothing is carried" do
      expect(@file_wrapper).not_to receive(:read)

      carry_with( Partials::CarryPlan.new )
    end

    it "lists everything carried, with reasons, at debug verbosity" do
      plan = plan_for(
        prototypes: [['int board_tick(void);', 'external: no body in module'], ['int engine_poll(void);', 'left out: body not selected']],
        helpers:    [['clamp', 'helper: referenced by `engine_get`']]
      )

      expect(@loginator).to receive(:log_list).with(
        ['`int board_tick(void);` (external: no body in module)',
         '`int engine_poll(void);` (left out: body not selected)',
         '`clamp()` (helper: referenced by `engine_get`)'],
        'Carried into Partial test_engine::engine implementation:',
        Verbosity::DEBUG
      )

      carry_with( plan )
    end

    it "lists nothing when nothing is carried" do
      expect(@loginator).not_to receive(:log_list)

      carry_with( Partials::CarryPlan.new )
    end

    it "gives notice of a helper fallback left with more than one definition" do
      plan = plan_for( skipped: [['clamp', :helper_conflict]] )

      expect(@loginator).to receive(:log).with(
        <<~NOTICE,
          'test/test_engine.c' may not build. Its Partial of 'engine' leaves out the helper `clamp()`, since fallback preprocessing found more than one definition.

          If a function under test calls it, add `+clamp` to the directive that names the module.

          See the docs on Partials conventions.
        NOTICE
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      carry_with( plan )
    end

    it "gives one notice naming every helper an unguarded module header kept out" do
      plan = plan_for( skipped: [
        ['clamp', :unguarded_helper],
        ['counter', :unguarded_helper]
      ] )

      allow(@loginator).to receive(:log)

      carry_with( plan )

      expect(@loginator).to have_received(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_engine.c' may not build. Its Partial of 'engine' leaves out the helpers `clamp()`, `counter()` from 'src/engine.h'.

        HOW THIS HAPPENS:
        • Selected functions call these helpers.
        • 'src/engine.h' has no include guard.
        • A Partial stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.
        • Without one, a carried copy could collide with the real one.

        OPTIONS:
        1. Give 'src/engine.h' an include guard so the Partial can stand in for it.
        2. Select the helpers with `+name` (for example `+clamp`). This works only when no other header this module includes pulls in 'src/engine.h'.

        See the docs on Partials conventions.
      NOTICE
      expect(@loginator).to have_received(:log).once
    end

    # Ceedling stands a Partial in for a header only by defining its include guard
    it "explains that a #pragma once module header keeps its helpers out, as the toolchain guidance does" do
      plan = plan_for( skipped: [['clamp', :unguarded_helper], ['counter', :unguarded_helper]] )

      allow(@loginator).to receive(:log)

      carry_with( plan, pragma_once: true )

      expect(@loginator).to have_received(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_engine.c' may not build. Its Partial of 'engine' leaves out the helpers `clamp()`, `counter()` from 'src/engine.h'.

        HOW THIS HAPPENS:
        • Selected functions call these helpers.
        • 'src/engine.h' uses `#pragma once`, which is not an include guard.
        • A Partial stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.
        • Without one, a carried copy could collide with the real one.

        OPTIONS:
        1. Replace `#pragma once` in 'src/engine.h' with an include guard so the Partial can stand in for it.
        2. Select the helpers with `+name` (for example `+clamp`). This works only when no other header this module includes pulls in 'src/engine.h'.

        See the docs on Partials conventions.
      NOTICE
    end

    it "words the unguarded-header notice for a single helper" do
      plan = plan_for( skipped: [['clamp', :unguarded_helper]] )

      expect(@loginator).to receive(:log).with(
        a_string_including( "leaves out the helper `clamp()` from 'src/engine.h'.", 'call this helper', 'Select the helper with' ),
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      carry_with( plan )
    end

    # Additions can't name a function the module only declares, so no `+name` hint follows
    it "gives notice of a prototype fallback left with conflicting declarations" do
      plan = plan_for( skipped: [['board_tick', :prototype_conflict]] )

      expect(@loginator).to receive(:log).with(
        <<~NOTICE,
          'test/test_engine.c' may not build. Its Partial of 'engine' leaves out the prototype of `board_tick()`, since fallback preprocessing found conflicting ones.

          See the docs on Partials conventions.
        NOTICE
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      carry_with( plan )
    end

    context "marking extern variables of incomplete types" do
      def extern_var(name, type)
        CExtractorTypes::CVariableDeclaration.new( name: name, type: type, decorators: ['extern'], text: "#{type} #{name};" )
      end

      # A typedef as the extractor records it, with the tag and the name it reads
      def typedef(text)
        CExtractorTypes::CStatement.new( text: text, kind: :typedef, **CExtractorDefinedType.names( text ) )
      end

      # Each file's raw directives-only copy, recorded only where `copies` gives its text, keyed by
      # :header or :source. Files and copies are read as bytes, since the search needs nothing more.
      def stub_texts(header:, source:, copies: {})
        allow(@file_wrapper).to receive(:read_binary).with('src/engine.h').and_return( header )
        allow(@file_wrapper).to receive(:read_binary).with('src/engine.c').and_return( source )
        @copies = copies.to_h { |file, _| [file, "raw/src/engine.#{file == :header ? 'h' : 'c'}"] }
        copies.each { |file, copy| allow(@file_wrapper).to receive(:read_binary).with( @copies[file] ).and_return( copy ) }
      end

      # A file preprocessed in fallback records no raw copy, whatever is on disk
      def incomplete_for(c_module, fallback: false)
        allow(@partializer_helper).to receive(:plan_carry).and_return( Partials::CarryPlan.new )
        config = carry_config( 'engine', raw: fallback ? {} : @copies.to_h )
        [config.header, config.source].each { |file| file.fallback = fallback }
        @partializer.plan_carry(
          test: 'test_engine', c_module: c_module, impl: [], interface: nil, header_guarded: true, config: config
        ).incomplete
      end

      it "marks a struct variable whose struct the module only declares" do
        stub_texts( header: "struct handle_s;\nextern struct handle_s handle;\n", source: "#include \"engine.h\"\n" )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'handle', 'struct handle_s' )] )

        expect( incomplete_for( c_module ) ).to eq( Set['handle'] )
      end

      # Such a keyword changes how the variable is stored or accessed, not which type it holds
      it "marks a thread-local or atomic struct variable whose struct the module only declares" do
        stub_texts( header: "struct handle_s;\ntypedef struct handle_s handle_t;\n", source: '' )
        c_module = CExtractorTypes::CModule.new(
          variable_declarations: [
            extern_var( 'local', '_Thread_local struct handle_s' ),
            extern_var( 'shared', '_Atomic struct handle_s' ),
            extern_var( 'named', '__thread _Atomic handle_t' )
          ],
          type_definitions:      [typedef( 'typedef struct handle_s handle_t;' )]
        )

        expect( incomplete_for( c_module ) ).to eq( Set['local', 'shared', 'named'] )
      end

      # A pointer is complete whatever it points to, so a function pointer can always be defined
      it "leaves alone a function pointer returning a struct the module only declares" do
        stub_texts( header: "struct handle_s;\nextern struct handle_s (*make_handle)(void);\n", source: '' )
        maker = CExtractorTypes::CVariableDeclaration.new(
          name: 'make_handle', type: 'struct handle_s', declarator: '(*make_handle)(void)',
          decorators: ['extern'], text: 'struct handle_s (*make_handle)(void);'
        )

        expect( incomplete_for( CExtractorTypes::CModule.new( variable_declarations: [maker] ) ) ).to be_empty
      end

      it "follows a typedef to the struct it names" do
        stub_texts( header: "typedef struct handle_s handle_t;\nextern handle_t handle;\n", source: '' )
        c_module = CExtractorTypes::CModule.new(
          variable_declarations: [extern_var( 'handle', 'handle_t' )],
          type_definitions:      [typedef( 'typedef struct handle_s handle_t;' )]
        )

        expect( incomplete_for( c_module ) ).to eq( Set['handle'] )
      end

      it "follows a typedef to the union it names" do
        stub_texts( header: "typedef union word_u word_t;\nextern word_t word;\n", source: '' )
        c_module = CExtractorTypes::CModule.new(
          variable_declarations: [extern_var( 'word', 'word_t' )],
          type_definitions:      [typedef( 'typedef union word_u word_t;' )]
        )

        expect( incomplete_for( c_module ) ).to eq( Set['word'] )
      end

      it "leaves alone a variable whose struct the module defines" do
        stub_texts( header: "extern struct point_s origin;\n", source: "struct point_s { int x; };\n" )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect( incomplete_for( c_module ) ).to be_empty
      end

      # A directives-only copy holds the text of every header its file includes
      it "leaves alone a variable whose struct an included header defines" do
        stub_texts(
          header: "#include \"point.h\"\nextern struct point_s origin;\n", source: '',
          copies: { header: "struct point_s {\n  int x;\n};\nextern struct point_s origin;\n" }
        )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect( incomplete_for( c_module ) ).to be_empty
      end

      # An earlier raw copy on disk says nothing about a file preprocessed in fallback
      it "reads no raw copy under fallback preprocessing" do
        stub_texts(
          header: "#include \"point.h\"\nextern struct point_s origin;\n", source: '',
          copies: { header: "struct point_s {\n  int x;\n};\n" }
        )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect(@file_wrapper).not_to receive(:read_binary).with('raw/src/engine.h')
        expect( incomplete_for( c_module, fallback: true ) ).to eq( Set['origin'] )
      end

      it "still searches the module's own files under fallback preprocessing" do
        stub_texts( header: "extern struct point_s origin;\n", source: "struct point_s { int x; };\n" )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect( incomplete_for( c_module, fallback: true ) ).to be_empty
      end

      # A file read as bytes may hold CRLF line endings and bytes no encoding accepts
      it "finds the completing definition in text read as bytes" do
        stub_texts( header: "extern struct point_s origin;\n".b, source: "/* \xFF */\r\nstruct point_s\r\n{ int x; };\r\n".b )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect( incomplete_for( c_module ) ).to be_empty
      end

      # A tag that merely ends in the variable's tag completes a different type
      it "does not take a longer tag's definition for the variable's own" do
        stub_texts( header: "extern struct point_s origin;\n", source: "struct my_point_s { int x; };\n" )
        c_module = CExtractorTypes::CModule.new( variable_declarations: [extern_var( 'origin', 'struct point_s' )] )

        expect( incomplete_for( c_module ) ).to eq( Set['origin'] )
      end

      it "reads no file when no extern variable names a struct or union" do
        expect(@file_wrapper).not_to receive(:read)
        expect(@file_wrapper).not_to receive(:read_binary)
        c_module = CExtractorTypes::CModule.new( variable_declarations: [
          extern_var( 'count', 'int' ),
          extern_var( 'next', 'struct node_s*' ),
          CExtractorTypes::CVariableDeclaration.new( name: 'own', type: 'struct node_s', text: 'struct node_s own;' )
        ] )

        expect( incomplete_for( c_module ) ).to be_empty
      end
    end
  end

  context "#validate_extracted_functions" do
    def make_impl(name)
      Partials.manufacture_function_definition(
        name: name, signature: "void #{name}(void)", code_block: "void #{name}(void) {}"
      )
    end

    def make_iface(name)
      Partials.manufacture_function_declaration(name: name, signature: "void #{name}(void)")
    end

    it "does not raise when impl is nil" do
      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: nil, interface: [make_iface('foo')]
        )
      }.not_to raise_error
    end

    it "does not raise when interface is nil" do
      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: [make_impl('foo')], interface: nil
        )
      }.not_to raise_error
    end

    it "does not raise when impl is empty" do
      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: [], interface: [make_iface('foo')]
        )
      }.not_to raise_error
    end

    it "does not raise when interface is empty" do
      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: [make_impl('foo')], interface: []
        )
      }.not_to raise_error
    end

    it "does not raise when impl and interface have no overlapping functions" do
      impl      = [make_impl('foo'), make_impl('bar')]
      interface = [make_iface('baz'), make_iface('qux')]

      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: impl, interface: interface
        )
      }.not_to raise_error
    end

    it "raises CeedlingException when one function appears in both impl and interface" do
      impl      = [make_impl('foo'), make_impl('shared')]
      interface = [make_iface('shared'), make_iface('bar')]

      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: impl, interface: interface
        )
      }.to raise_error(CeedlingException, /shared/)
    end

    # Validation aborts the build on the first overlap it finds. It reports one
    # function, not all of them, which is why this example no longer claims it
    # raises "for each" overlapping function.
    it "raises naming the first overlapping function when multiple functions overlap" do
      impl      = [make_impl('alpha'), make_impl('beta')]
      interface = [make_iface('alpha'), make_iface('beta')]

      expect {
        @partializer.validate_extracted_functions(
          name: 'test_mod', partial: 'mod', impl: impl, interface: interface
        )
      }.to raise_error(
        CeedlingException,
        "test_mod: Partial 'mod' \u23e9\ufe0f Function 'alpha' cannot be both testable and mockable"
      )
    end
  end

  ###
  ### plan_interface_extras()
  ###

  context "#plan_interface_extras" do
    before(:each) do
      @config = OpenStruct.new( module: 'sensor', test_filepath: 'test/test_sensor.c', fallback?: false, header: OpenStruct.new( filepath: 'src/sensor.h' ) )
      allow(@file_wrapper).to receive(:read).with( 'src/sensor.h' ).and_return( "int sensor_read(void);\n" )
      allow(@preprocessinator_reconstructor).to receive(:pragma_once?).with( "int sensor_read(void);\n" ).and_return( false )
    end

    def plan_with(extras)
      allow(@partializer_helper).to receive(:plan_interface_extras)
        .with( c_module: :module, interface: :interface, fallback: false, header_guarded: true ).and_return( extras )

      return @partializer.plan_interface_extras(
        test: 'test_sensor', c_module: :module, interface: :interface, header_guarded: true, config: @config
      )
    end

    it "lists what the mock keeps at DEBUG" do
      extras = Partials::InterfaceExtras.new( items: [
        CExtractorTypes::CFunctionDefinition.new( name: 'twice' ),
        CExtractorTypes::CVariableDeclaration.new( name: 'table', decorators: ['static'] ),
        CExtractorTypes::CVariableDeclaration.new( name: 'count', decorators: ['extern'] ),
        CExtractorTypes::CFunctionDeclaration.new( name: 'init' )
      ] )

      expect(@loginator).to receive(:log_list).with(
        ['`twice()` (helper)', '`table` (static variable)', '`count` (extern declaration)', '`init()` (prototype)'],
        'Kept in the mock of Partial test_sensor::sensor:', Verbosity::DEBUG
      )

      expect( plan_with( extras ) ).to equal( extras )
    end

    # The list has a line for "none", which would say nothing of use
    it "lists nothing when the mock keeps nothing" do
      expect(@loginator).not_to receive(:log_list)

      plan_with( Partials::InterfaceExtras.new( items: [] ) )
    end

    it "explains what an unguarded header's mock leaves behind" do
      extras = Partials::InterfaceExtras.new( withheld: [
        CExtractorTypes::CFunctionDefinition.new( name: 'twice' ),
        CExtractorTypes::CVariableDeclaration.new( name: 'table', decorators: ['static'] )
      ] )

      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_sensor.c' may not build. Its mock of 'sensor' leaves out helper `twice()` and variable `table` from 'src/sensor.h'.

        HOW THIS HAPPENS:
        • 'src/sensor.h' has no include guard.
        • A mock stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.
        • Without one, a kept copy could collide with the real one, so the mock leaves them out.
        • Code that uses these compiles only where another #include brings in the real header.

        Give 'src/sensor.h' an include guard so the mock keeps them.

        See the docs on Partials conventions.
      NOTICE

      plan_with( extras )
    end

    # Ceedling stands a mock in for a header only by defining its include guard
    it "explains that a #pragma once header's mock leaves items behind, since #pragma once is not an include guard" do
      allow(@preprocessinator_reconstructor).to receive(:pragma_once?).with( "int sensor_read(void);\n" ).and_return( true )
      extras = Partials::InterfaceExtras.new( withheld: [
        CExtractorTypes::CFunctionDefinition.new( name: 'twice' ),
        CExtractorTypes::CVariableDeclaration.new( name: 'table', decorators: ['static'] )
      ] )

      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_sensor.c' may not build. Its mock of 'sensor' leaves out helper `twice()` and variable `table` from 'src/sensor.h'.

        HOW THIS HAPPENS:
        • 'src/sensor.h' uses `#pragma once`, which is not an include guard.
        • A mock stands in for a header everywhere it's included by defining the header's include guard. Ceedling relies on include guards for this.
        • Without one, a kept copy could collide with the real one, so the mock leaves them out.
        • Code that uses these compiles only where another #include brings in the real header.

        Replace `#pragma once` in 'src/sensor.h' with an include guard so the mock keeps them.

        See the docs on Partials conventions.
      NOTICE

      plan_with( extras )
    end

    it "names one item it leaves behind in the singular" do
      extras = Partials::InterfaceExtras.new( withheld: [CExtractorTypes::CFunctionDefinition.new( name: 'twice' )] )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( "Its mock of 'sensor' leaves out helper `twice()` from 'src/sensor.h'." )
        expect( notice ).to include( 'Code that uses it compiles' )
        expect( notice ).to include( 'so the mock keeps it.' )
      end

      plan_with( extras )
    end

    it "names several helpers and variables in the plural" do
      extras = Partials::InterfaceExtras.new( withheld: [
        CExtractorTypes::CFunctionDefinition.new( name: 'twice' ), CExtractorTypes::CFunctionDefinition.new( name: 'half' ),
        CExtractorTypes::CVariableDeclaration.new( name: 'a' ), CExtractorTypes::CVariableDeclaration.new( name: 'b' )
      ] )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( "leaves out helpers `twice()`, `half()` and variables `a`, `b` from 'src/sensor.h'." )
      end

      plan_with( extras )
    end

    it "says nothing when the mock withholds nothing" do
      expect(@loginator).not_to receive(:log)

      plan_with( Partials::InterfaceExtras.new )
    end
  end

  ###
  ### explain_tested_mock()
  ###

  context "#explain_tested_mock" do
    before(:each) do
      @config   = OpenStruct.new( module: 'port', test_filepath: 'test/test_engine.c', fallback?: false, header: OpenStruct.new( filepath: 'src/port.h', includes: [] ),
                                  source: OpenStruct.new( includes: [UserInclude.new( 'port.h' )] ) )
      @engine   = OpenStruct.new( module: 'engine', header: OpenStruct.new( includes: [] ),
                                  source: OpenStruct.new( includes: [UserInclude.new( 'engine.h' ), UserInclude.new( 'port.h' )],
                                                          assembled_filepath: 'pp/engine.c' ) )
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( 'int engine_get(void) { return port_twice(port_read()) + port_k; }' )
      @extras   = Partials::InterfaceExtras.new( items: [
        CExtractorTypes::CFunctionDefinition.new( name: 'port_twice' ),
        CExtractorTypes::CVariableDeclaration.new( name: 'port_k', decorators: ['static'] )
      ] )
      allow(@partializer_helper).to receive(:plan_interface_extras)
        .with( c_module: :module, interface: :interface, fallback: false, header_guarded: true ).and_return( @extras )
      allow(@partializer_helper).to receive(:names_in) { |text| Set.new( text.scan( /[A-Za-z_]\w*/ ) ) }
    end

    def explain(partials)
      @partializer.explain_tested_mock(
        c_module: :module, interface: :interface, header_guarded: true, config: @config, partials: partials
      )
    end

    # A module tested and mocked in one test keeps its header's content in its own implementation
    it "explains what other Partials including a tested and mocked module's header go without" do
      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_engine.c' may not build. Other Partials in it include 'src/port.h', whose mock leaves out helper `port_twice()` and variable `port_k`.

        HOW THIS HAPPENS:
        • A module both tested and mocked in one test keeps its header's helpers and static variables in its own implementation.
        • Every other Partial that includes 'src/port.h' gets the mock's interface in its place, which declares only the mocked functions.
        • Code in those Partials that uses them fails to compile or link.

        OPTIONS:
        1. Test 'port' in a test file of its own, and only mock it in this one.
        2. Move what the other Partials use into a header that 'src/port.h' includes, which the mock keeps.

        See the docs on Partials conventions.
      NOTICE

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    it "lists helpers, variables and prototypes as one list" do
      @extras.items << CExtractorTypes::CFunctionDeclaration.new( name: 'port_scaled' )
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( 'int g(void) { return port_twice(port_k) + port_scaled(); }' )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( 'leaves out helper `port_twice()`, variable `port_k` and prototype `port_scaled()`.' )
      end

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    # Only what another Partial's code uses can fail there
    it "names only what the other Partials use, in the singular for one" do
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( 'int engine_get(void) { return port_twice(port_read()); }' )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( 'leaves out helper `port_twice()`.' )
        expect( notice ).to include( 'Code in those Partials that uses it fails to compile or link.' )
      end

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    it "says nothing when the other Partials use none of it" do
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( 'int engine_get(void) { return port_read(); }' )
      expect(@loginator).not_to receive(:log)

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    it "reads a Partial that includes the header from its own header" do
      @engine.source.includes = [UserInclude.new( 'engine.h' )]
      @engine.header          = OpenStruct.new( includes: [UserInclude.new( 'port.h' )], assembled_filepath: 'pp/engine.h' )
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( '' )
      allow(@file_wrapper).to receive(:read).with('pp/engine.h').and_return( 'static inline int e(void) { return port_k; }' )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( 'leaves out variable `port_k`.' )
      end

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    # A use through a macro shows only in the expansion
    it "reads another Partial's expansion where it has one" do
      @engine.source.expansion_filepath = 'pp/engine.expanded.c'
      allow(@file_wrapper).to receive(:read).with('pp/engine.c').and_return( 'int engine_get(void) { return PORT_TWICE(1); }' )
      allow(@file_wrapper).to receive(:read).with('pp/engine.expanded.c').and_return( 'int engine_get(void) { return port_twice(1); }' )

      expect(@loginator).to receive(:log) do |notice, *|
        expect( notice ).to include( 'leaves out helper `port_twice()`.' )
      end

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    it "never counts the module itself among the Partials including its header" do
      @config.source.assembled_filepath = 'pp/port.c'
      allow(@file_wrapper).to receive(:read).with('pp/port.c').and_return( 'int port_scaled(void) { return port_twice(port_k); }' )
      expect(@loginator).not_to receive(:log)

      explain( { 'port' => @config } )
    end

    it "says nothing when no other Partial includes the module's header" do
      @engine.source.includes = [UserInclude.new( 'engine.h' )]
      expect(@loginator).not_to receive(:log)

      explain( { 'engine' => @engine, 'port' => @config } )
    end

    it "says nothing when the mock would leave nothing out" do
      allow(@partializer_helper).to receive(:plan_interface_extras).and_return( Partials::InterfaceExtras.new )
      expect(@loginator).not_to receive(:log)

      explain( { 'engine' => @engine, 'port' => @config } )
    end
  end

  ###
  ### remap_implementation_header_includes()
  ###

  context "#remap_implementation_header_includes" do
    it "returns empty array when input is empty and no partials" do
      includes = []
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to eq([])
    end

    it "removes module's own header from includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('module.h'), UserInclude.new('header2.h')]
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('module.h'))
    end

    # A module's own header is compared by basename, since that is what an #include
    # carries. Leaving it in the generated Partial would emit an #include whose own
    # resolution depends on search path order, which is how a Partial for one module
    # ends up reading another module's header.
    it "removes the module's own header when the module is named by directory" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('config.h'), UserInclude.new('header2.h')]

      result = @partializer.remap_implementation_header_includes(
        name: 'drivers/uart/config',
        source_includes: includes,
        partials: {}
      ).to_a

      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
    end

    it "splices the types header in at the position of a directory-named module's own header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('config.h'), UserInclude.new('header2.h')]

      result = @partializer.remap_implementation_header_includes(
        name: 'drivers/uart/config',
        source_includes: includes,
        partials: {},
        types_header: 'drivers/uart/ceedling_partial_config_types.h'
      ).to_a

      expect(result.map(&:filepath)).to eq(
        ['header1.h', 'drivers/uart/ceedling_partial_config_types.h', 'header2.h']
      )
    end

    it "removes another partialized module's header when that module is named by directory" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('other.h')]

      result = @partializer.remap_implementation_header_includes(
        name: 'drivers/uart/config',
        source_includes: includes,
        partials: { 'drivers/spi/other' => nil }
      ).to_a

      expect(result).to match_array([UserInclude.new('header1.h')])
    end

    it "removes partialized module headers from includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(tests_type: :public)
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    it "removes multiple partialized module headers" do
      includes = [
        UserInclude.new('header1.h'), 
        UserInclude.new('partial1.h'), 
        UserInclude.new('partial2.h'), 
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial1' => nil,
        'partial2' => nil
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('partial1.h'))
      expect(result).not_to include(UserInclude.new('partial2.h'))
    end

    it "preserves includes that are not partialized" do
      includes = [
        UserInclude.new('header1.h'), 
        UserInclude.new('partial_module.h'), 
        UserInclude.new('header2.h'), 
        UserInclude.new('header3.h')
      ]
      partials = {
        'partial_module' => nil
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array(
        [
          UserInclude.new('header1.h'), 
          UserInclude.new('header2.h'), 
          UserInclude.new('header3.h')
        ]
      )
    end

    it "removes duplicates after removing partialized headers" do
      includes = [
        UserInclude.new('header1.h'), 
        UserInclude.new('partial_module.h'), 
        UserInclude.new('header1.h'), 
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial_module' => nil
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
    end

    it "handles case-insensitive module header removal" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('MODULE.H'),
        UserInclude.new('header2.h')
      ]
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('module.h'))
      expect(result).not_to include(UserInclude.new('MODULE.H'))
    end

    it "handles partials with different configuration types" do
      includes = [
        UserInclude.new('header1.h'), 
        UserInclude.new('partial1.h'), 
        UserInclude.new('partial2.h'), 
        UserInclude.new('partial3.h')
      ]
      partials = {
        'partial1' => nil,
        'partial2' => nil,
        'partial3' => nil
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h')])
    end

    it "handles empty partials hash" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('header2.h'), UserInclude.new('module.h')]
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
    end

    it "handles complex scenario with module header, partials, and duplicates" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('header2.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('header1.h'),
        UserInclude.new('header3.h')
      ]
      partials = {
        'partial1' => nil,
        'partial2' => nil
      }
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      
      expect(result).to match_array(
        [
          UserInclude.new('header1.h'),
          UserInclude.new('header2.h'),
          UserInclude.new('header3.h')
        ]
      )
      expect(result).not_to include(UserInclude.new('module.h'))
      expect(result).not_to include(UserInclude.new('partial1.h'))
      expect(result).not_to include(UserInclude.new('partial2.h'))
    end

    it "appends the shared types header when one was generated for this module" do
      includes = [UserInclude.new('header1.h')]
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials,
        types_header: 'ceedling_partial_module_types.h'
      ).to_a

      expect(result).to include(UserInclude.new('ceedling_partial_module_types.h'))
    end

    it "does not append a types header when the module has none" do
      includes = [UserInclude.new('header1.h')]
      partials = {}
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a

      expect(result).to match_array([UserInclude.new('header1.h')])
    end

    # The shared types header's own top-of-file guard-spoofing macro must
    # be defined before anything later in the list gets a chance to transitively
    # re-include this module's real header a second, unguarded way -- splicing the
    # types header in at the module's own original position (rather than appending it
    # after everything else) is what guarantees that ordering.
    it "splices the shared types header in at the module's own original list position, not at the end" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('header2.h')
      ]
      result = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: includes,
        partials: {},
        types_header: 'ceedling_partial_module_types.h'
      ).to_a

      expect(result).to eq([
        UserInclude.new('header1.h'),
        UserInclude.new('ceedling_partial_module_types.h'),
        UserInclude.new('header2.h')
      ])
    end

    # A source that never includes its own header leaves the header's place after its last
    # include. The types header stands there, ahead of the declarations that use its types.
    it "puts the types header after the source's includes when the source never includes the module's header" do
      groups = @partializer.remap_implementation_header_includes(
        name: 'module',
        source_includes: [UserInclude.new( 'a.h' ), UserInclude.new( 'b.h' )],
        header_includes: [UserInclude.new( 'c.h' )], partials: {}, types_header: 'module_types.h'
      )

      expect( groups.leading.map( &:filename ) ).to eq( ['a.h', 'b.h', 'module_types.h', 'c.h'] )
      expect( groups.following ).to eq( [] )
    end

    it "puts a header-only module's types header ahead of its declarations" do
      groups = @partializer.remap_implementation_header_includes(
        name: 'module', source_includes: [], header_includes: [UserInclude.new( 'base.h' )], partials: {},
        types_header: 'module_types.h'
      )

      expect( groups.leading.map( &:filename ) ).to eq( ['module_types.h', 'base.h'] )
      expect( groups.following ).to eq( [] )
    end
  end

  ###
  ### remap_interface_header_includes()
  ###

  context "#remap_interface_header_includes" do
    # The types header carries the header's own content, so it stands where the header was
    it "puts the types header where the module's header was, ahead of the following group" do
      groups = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: [UserInclude.new( 'config.h' ), UserInclude.new( 'module.h' ), UserInclude.new( 'log.h' )],
        header_includes: [UserInclude.new( 'base.h' )], partials: {}, types_header: 'module_types.h'
      )

      expect( groups.leading.map( &:filename ) ).to eq( ['config.h', 'module_types.h', 'base.h'] )
      expect( groups.following.map( &:filename ) ).to eq( ['log.h'] )
    end

    # The split comes at the module's own header, not at an unrelated header sharing its basename
    it "splits the groups at a directory-named module's own header" do
      groups = @partializer.remap_interface_header_includes(
        name: 'drivers/uart/config',
        source_includes: [UserInclude.new( 'src/config.h' ), UserInclude.new( 'a.h' ), UserInclude.new( 'include/drivers/uart/config.h' ), UserInclude.new( 'b.h' )],
        header_includes: [UserInclude.new( 'h.h' )], types_header: 'module_types.h',
        partials: { 'drivers/uart/config' => make_partial_config(mocks_type: :public, header: 'include/drivers/uart/config.h') }
      )

      expect( groups.leading.map( &:filepath ) ).to eq( ['src/config.h', 'a.h', 'module_types.h', 'h.h'] )
      expect( groups.following.map( &:filepath ) ).to eq( ['b.h'] )
    end

    # A tested Partial's header is dropped from another module's interface, and only its header
    it "keeps an unpartialized header sharing a tested Partial's basename" do
      groups = @partializer.remap_interface_header_includes(
        name: 'motor', source_includes: [UserInclude.new( 'src/motor.h' )],
        header_includes: [UserInclude.new( 'src/config.h' ), UserInclude.new( 'include/drivers/uart/config.h' )],
        partials: { 'drivers/uart/config' => make_partial_config(tests_type: :public, header: 'include/drivers/uart/config.h') }
      )

      expect( groups.leading.map( &:filepath ) ).to eq( ['src/config.h'] )
    end

    it "puts a header-only module's types header ahead of its declarations" do
      groups = @partializer.remap_interface_header_includes(
        name: 'module', source_includes: [], header_includes: [UserInclude.new( 'base.h' )], partials: {},
        types_header: 'module_types.h'
      )

      expect( groups.leading.map( &:filename ) ).to eq( ['module_types.h', 'base.h'] )
      expect( groups.following ).to eq( [] )
    end

    it "puts the types header after the source's includes when the source never includes the module's header" do
      groups = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: [UserInclude.new( 'a.h' ), UserInclude.new( 'b.h' )],
        header_includes: [UserInclude.new( 'c.h' )], partials: {}, types_header: 'module_types.h'
      )

      expect( groups.leading.map( &:filename ) ).to eq( ['a.h', 'b.h', 'module_types.h', 'c.h'] )
      expect( groups.following ).to eq( [] )
    end

    it "returns empty array when input is empty and no partials" do
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: [],
        partials: {}
      ).to_a
      expect(result).to eq([])
    end

    it "removes module's own header from includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('module.h'), UserInclude.new('header2.h')]
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: {}
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('module.h'))
    end

    it "removes partialized module headers from includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = { 'partial_module' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    it "removes multiple partialized module headers" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('header2.h')
      ]
      partials = { 'partial1' => nil, 'partial2' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('partial1.h'))
      expect(result).not_to include(UserInclude.new('partial2.h'))
    end

    it "preserves includes that are not partialized" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial_module.h'),
        UserInclude.new('header2.h'),
        UserInclude.new('header3.h')
      ]
      partials = { 'partial_module' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([
        UserInclude.new('header1.h'),
        UserInclude.new('header2.h'),
        UserInclude.new('header3.h')
      ])
    end

    it "removes duplicates after removing partialized headers" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial_module.h'),
        UserInclude.new('header1.h'),
        UserInclude.new('header2.h')
      ]
      partials = { 'partial_module' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
    end

    it "handles case-insensitive module header removal" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('MODULE.H'),
        UserInclude.new('header2.h')
      ]
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: {}
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
      expect(result).not_to include(UserInclude.new('module.h'))
      expect(result).not_to include(UserInclude.new('MODULE.H'))
    end

    it "handles partials with different configuration types" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('partial3.h')
      ]
      partials = { 'partial1' => nil, 'partial2' => nil, 'partial3' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h')])
    end

    it "handles empty partials hash" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('header2.h'), UserInclude.new('module.h')]
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: {}
      ).to_a
      expect(result).to match_array([UserInclude.new('header1.h'), UserInclude.new('header2.h')])
    end

    it "handles complex scenario with module header, partials, and duplicates" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('header2.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('header1.h'),
        UserInclude.new('header3.h')
      ]
      partials = { 'partial1' => nil, 'partial2' => nil }
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a
      expect(result).to match_array([
        UserInclude.new('header1.h'),
        UserInclude.new('header2.h'),
        UserInclude.new('header3.h')
      ])
      expect(result).not_to include(UserInclude.new('module.h'))
      expect(result).not_to include(UserInclude.new('partial1.h'))
      expect(result).not_to include(UserInclude.new('partial2.h'))
    end

    it "appends the shared types header when one was generated for this module" do
      includes = [UserInclude.new('header1.h')]
      partials = {}
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials,
        types_header: 'ceedling_partial_module_types.h'
      ).to_a

      expect(result).to include(UserInclude.new('ceedling_partial_module_types.h'))
    end

    it "does not append a types header when the module has none" do
      includes = [UserInclude.new('header1.h')]
      partials = {}
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: partials
      ).to_a

      expect(result).to match_array([UserInclude.new('header1.h')])
    end

    # See the matching example in #remap_implementation_header_includes for the full
    # rationale; the mockable interface header needs the identical ordering guarantee.
    it "splices the shared types header in at the module's own original list position, not at the end" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('header2.h')
      ]
      result = @partializer.remap_interface_header_includes(
        name: 'module',
        source_includes: includes,
        partials: {},
        types_header: 'ceedling_partial_module_types.h'
      ).to_a

      expect(result).to eq([
        UserInclude.new('header1.h'),
        UserInclude.new('ceedling_partial_module_types.h'),
        UserInclude.new('header2.h')
      ])
    end
  end

  ###
  ### remap_implementation_source_includes()
  ###

  context "#remap_implementation_source_includes" do
    # Fallback holds an #include as written beside the header it resolved to elsewhere, and
    # the two are one header
    it "drops an unresolved #include beside the resolved header of the same name" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('module.h'), UserInclude.new('config.h'), UserInclude.new('include/drivers/config.h')],
        partials: { 'module' => make_partial_config(tests_type: :public) }
      )

      expect( result.map( &:filepath ) ).to eq( ['ceedling_partial_module_impl.h', 'include/drivers/config.h'] )
    end

    # A module tested and mocked in one test file splits its own content across two generated
    # headers: the implementation carries the public bodies and the interface declares the
    # private functions those bodies call. The generated source needs both, so this module's own
    # interface header belongs in its own include list. wondrous_forest's ForestMonitor is
    # exactly this shape, and dropping the entry leaves its private transition function
    # undeclared at compile time.
    it "carries this module's own interface header when it is also mocked" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('module').and_return('ceedling_partial_module_interface.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('module.h')],
        partials: { 'module' => make_partial_config(tests_type: :public, mocks_type: :private) }
      )

      expect( result.map( &:filename ) ).to eq(
        ['ceedling_partial_module_impl.h', 'ceedling_partial_module_interface.h']
      )
    end

    # The implementation header already stands where this module's header was, so the
    # interface header follows it rather than everything else.
    it "puts this module's own interface header right after its implementation header" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('module').and_return('ceedling_partial_module_interface.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('module.h'), UserInclude.new('last.h')],
        partials: { 'module' => make_partial_config(tests_type: :public, mocks_type: :private) }
      )

      expect( result.map( &:filename ) ).to eq(
        ['ceedling_partial_module_impl.h', 'ceedling_partial_module_interface.h', 'last.h']
      )
    end

    it "puts a mocked dependency's interface header where its real header was" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('other').and_return('ceedling_partial_other_interface.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('first.h'), UserInclude.new('other.h'), UserInclude.new('module.h'), UserInclude.new('last.h')],
        partials: { 'other' => make_partial_config(mocks_type: :public) }
      )

      expect( result.map( &:filename ) ).to eq(
        ['first.h', 'ceedling_partial_other_interface.h', 'ceedling_partial_module_impl.h', 'last.h']
      )
    end

    # A source that never includes its own header is read as including it last, so the
    # interface header still follows the implementation header
    it "carries this module's own interface header when its source never includes its header" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('module').and_return('ceedling_partial_module_interface.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('first.h')],
        partials: { 'module' => make_partial_config(tests_type: :public, mocks_type: :private) }
      )

      expect( result.map( &:filename ) ).to eq(
        ['first.h', 'ceedling_partial_module_impl.h', 'ceedling_partial_module_interface.h']
      )
    end

    # A module named by directory is keyed by that directory, but its header is included by name
    it "puts the interface header of a mocked dependency named by directory where its real header was" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('hw/port').and_return('hw/ceedling_partial_port_interface.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('module.h'), UserInclude.new('port.h')],
        partials: { 'hw/port' => make_partial_config(mocks_type: :private, header: 'src/hw/port.h') }
      )

      expect( result.map( &:filepath ) ).to eq( ['ceedling_partial_module_impl.h', 'hw/ceedling_partial_port_interface.h'] )
    end

    # Two modules sharing a basename are told apart by where each header lives
    context "with a mocked module sharing this module's basename" do
      before do
        allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
          .with('drivers/uart/config').and_return('drivers/uart/ceedling_partial_config_impl.h')
        allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
          .with('drivers/spi/config').and_return('drivers/spi/ceedling_partial_config_interface.h')
        @partials = {
          'drivers/uart/config' => make_partial_config(tests_type: :public, header: 'src/drivers/uart/config.h'),
          'drivers/spi/config'  => make_partial_config(mocks_type: :private, header: 'src/drivers/spi/config.h')
        }
      end

      it "puts the mocked module's interface header where its real header was" do
        result = @partializer.remap_implementation_source_includes(
          name: 'drivers/uart/config', partials: @partials,
          includes: [UserInclude.new('src/drivers/uart/config.h'), UserInclude.new('src/drivers/spi/config.h')]
        )

        expect( result.map( &:filepath ) ).to eq(
          ['drivers/uart/ceedling_partial_config_impl.h', 'drivers/spi/ceedling_partial_config_interface.h']
        )
      end

      it "replaces the mocked module's header in place when it comes first" do
        result = @partializer.remap_implementation_source_includes(
          name: 'drivers/uart/config', partials: @partials,
          includes: [UserInclude.new('src/drivers/spi/config.h'), UserInclude.new('src/drivers/uart/config.h'), UserInclude.new('last.h')]
        )

        expect( result.map( &:filepath ) ).to eq(
          ['drivers/spi/ceedling_partial_config_interface.h', 'drivers/uart/ceedling_partial_config_impl.h', 'last.h']
        )
      end

      # A case-insensitive filesystem reaches the module's header by any case of its path
      it "takes a case variant of this module's own header path for its header" do
        result = @partializer.remap_implementation_source_includes(
          name: 'drivers/uart/config', partials: @partials, includes: [UserInclude.new('src/drivers/uart/Config.h')]
        )

        expect( result.map( &:filepath ) ).to eq( ['drivers/uart/ceedling_partial_config_impl.h'] )
      end

      it "never takes this module's own header for the mocked module's" do
        result = @partializer.remap_implementation_source_includes(
          name: 'drivers/uart/config', partials: @partials, includes: [UserInclude.new('src/drivers/uart/config.h')]
        )

        expect( result.map( &:filepath ) ).to eq( ['drivers/uart/ceedling_partial_config_impl.h'] )
      end
    end

    # A module named by directory claims only its own header, even with no other Partial
    # sharing its basename
    context "with an unpartialized header sharing a Partial's basename" do
      before do
        allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
          .with('motor').and_return('ceedling_partial_motor_impl.h')
        allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
          .with('drivers/uart/config').and_return('drivers/uart/ceedling_partial_config_interface.h')
      end

      it "keeps that header where a mocked Partial would take it" do
        result = @partializer.remap_implementation_source_includes(
          name: 'motor', includes: [UserInclude.new('src/motor.h'), UserInclude.new('src/config.h')],
          partials: { 'drivers/uart/config' => make_partial_config(mocks_type: :public, header: 'include/drivers/uart/config.h') }
        )

        expect( result.map( &:filepath ) ).to eq( ['ceedling_partial_motor_impl.h', 'src/config.h'] )
      end

      it "places a mocked Partial's interface header at its own header, not at that header" do
        result = @partializer.remap_implementation_source_includes(
          name: 'motor',
          includes: [UserInclude.new('src/config.h'), UserInclude.new('include/drivers/uart/config.h'), UserInclude.new('src/motor.h')],
          partials: { 'drivers/uart/config' => make_partial_config(mocks_type: :public, header: 'include/drivers/uart/config.h') }
        )

        expect( result.map( &:filepath ) ).to eq(
          ['src/config.h', 'drivers/uart/ceedling_partial_config_interface.h', 'ceedling_partial_motor_impl.h']
        )
      end

      it "keeps that header where a tested Partial's header would be dropped" do
        groups = @partializer.remap_types_header_includes(
          name: 'motor', source_includes: [UserInclude.new('src/motor.h')], header_includes: [UserInclude.new('src/config.h')],
          partials: { 'drivers/uart/config' => make_partial_config(tests_type: :public, header: 'include/drivers/uart/config.h') }
        )

        expect( groups.leading.map( &:filepath ) ).to eq( ['src/config.h'] )
      end
    end

    # Fallback anchors a `..` #include to its file's own directory. One that names no file there
    # was found elsewhere through a search path, so its path says nothing and its filename decides.
    it "takes an anchored #include naming no file for a directory-named module's own header" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('hw/port').and_return('hw/ceedling_partial_port_impl.h')
      allow(@file_wrapper).to receive(:exist?).with('src/port.h').and_return( false )

      result = @partializer.remap_implementation_source_includes(
        name: 'hw/port', includes: [UserInclude.new( 'src/port.h', directory_relative: true )],
        partials: { 'hw/port' => make_partial_config(tests_type: :public, header: 'include/hw/port.h') }
      )

      expect( result.map( &:filepath ) ).to eq( ['hw/ceedling_partial_port_impl.h'] )
    end

    it "matches an anchored #include naming a file by its path" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('hw/port').and_return('hw/ceedling_partial_port_impl.h')
      allow(@file_wrapper).to receive(:exist?).with('src/port.h').and_return( true )

      result = @partializer.remap_implementation_source_includes(
        name: 'hw/port', includes: [UserInclude.new( 'src/port.h', directory_relative: true )],
        partials: { 'hw/port' => make_partial_config(tests_type: :public, header: 'include/hw/port.h') }
      )

      expect( result.map( &:filepath ) ).to eq( ['src/port.h', 'hw/ceedling_partial_port_impl.h'] )
    end

    # A module named without a directory is named by its basename, however an #include spells
    # the path to its header
    context "with this module's own header spelled another way" do
      before do
        allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
          .with('module').and_return('ceedling_partial_module_impl.h')
        allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
          .with('shared/module').and_return('shared/ceedling_partial_module_impl.h')
      end

      it "takes an absolute #include of a header outside the project for its own header" do
        header = '../shared/module.h'
        result = @partializer.remap_implementation_source_includes(
          name: 'module', includes: [UserInclude.new( ProjectPaths.absolute( header ) )],
          partials: { 'module' => make_partial_config(tests_type: :public, header: header) }
        )

        expect( result.map( &:filepath ) ).to eq( ['ceedling_partial_module_impl.h'] )
      end

      # A module named by directory is matched by path, so both sides are compared absolutely
      it "takes an absolute #include of a directory-named module's header outside the project for its own" do
        header = '../shared/module.h'
        result = @partializer.remap_implementation_source_includes(
          name: 'shared/module', includes: [UserInclude.new( ProjectPaths.absolute( header ) )],
          partials: { 'shared/module' => make_partial_config(tests_type: :public, header: header) }
        )

        expect( result.map( &:filepath ) ).to eq( ['shared/ceedling_partial_module_impl.h'] )
      end

      it "takes a relative #include of a directory-named module's header the project names absolutely" do
        header = ProjectPaths.absolute( '../shared/module.h' )
        result = @partializer.remap_implementation_source_includes(
          name: 'shared/module', includes: [UserInclude.new( '../shared/module.h' )],
          partials: { 'shared/module' => make_partial_config(tests_type: :public, header: header) }
        )

        expect( result.map( &:filepath ) ).to eq( ['shared/ceedling_partial_module_impl.h'] )
      end

      # A case-insensitive filesystem reaches the header by either case of its absolute path
      it "takes a case variant of a directory-named module's absolute header path for its own" do
        header = '../shared/module.h'
        result = @partializer.remap_implementation_source_includes(
          name: 'shared/module', includes: [UserInclude.new( ProjectPaths.absolute( header ).sub( 'shared', 'SHARED' ) )],
          partials: { 'shared/module' => make_partial_config(tests_type: :public, header: header) }
        )

        expect( result.map( &:filepath ) ).to eq( ['shared/ceedling_partial_module_impl.h'] )
      end

      # Fallback preprocessing anchors a `..` #include to the file's own directory, which need
      # not be where the compiler finds the header
      it "takes a fallback-anchored #include for its own header" do
        result = @partializer.remap_implementation_source_includes(
          name: 'module', includes: [UserInclude.new( 'src/module.h', directory_relative: true )],
          partials: { 'module' => make_partial_config(tests_type: :public, header: 'include/module.h') }
        )

        expect( result.map( &:filepath ) ).to eq( ['ceedling_partial_module_impl.h'] )
      end
    end

    it "carries no interface header for a module that is tested but not mocked" do
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module').and_return('ceedling_partial_module_impl.h')

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: [UserInclude.new('module.h')],
        partials: { 'module' => make_partial_config(tests_type: :public) }
      )

      expect( result.map( &:filename ) ).to eq(['ceedling_partial_module_impl.h'])
    end

    it "returns implementation header when input is empty and no partials" do
      includes = []
      partials = {}
      filename = 'module_impl.h'
      impl_header = UserInclude.new(filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to eq([impl_header])
    end

    it "adds implementation header to includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('header2.h')]
      partials = {}
      filename = 'module_impl.h'
      impl_header = UserInclude.new(filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
    end

    it "removes module's own header from includes" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('module.h'), UserInclude.new('header2.h')]
      partials = {}
      filename = 'module_impl.h'
      impl_header = UserInclude.new(filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('module.h'))
    end

    it "remaps mockable public partial to interface header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::PUBLIC)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    it "remaps mockable private partial to interface header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::PRIVATE)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    # Regression test for #1215: PUBLIC/PRIVATE were once the only mock modes that existed,
    # so this method's own "does this module have a mock to redirect to" check only ever
    # listed those two. DEDUCT (MOCK_PARTIAL_ALL_MODULE) was added later without updating
    # this check, so a module mocked via MOCK_PARTIAL_ALL_MODULE -- e.g. a vendor header
    # whose only mockable functions are static inline, which requires DEDUCT to select at
    # all -- was silently never redirected to its mock interface header.
    it "remaps mockable deduct (ALL_MODULE) partial to interface header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::DEDUCT)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)

      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)

      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )

      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    # Same regression as the DEDUCT case above, for ACCUMULATE (MOCK_PARTIAL_MODULE).
    it "remaps mockable accumulate partial to interface header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::ACCUMULATE)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)

      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)

      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )

      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial_module.h'))
    end

    it "remaps multiple mockable partials to interface headers" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial1' => make_partial_config(mocks_type: Partials::PUBLIC),
        'partial2' => make_partial_config(mocks_type: Partials::PRIVATE)
      }
      impl_filename = 'module_impl.h'
      interface_filename1 = 'partial1_module_interface.h'
      interface_filename2 = 'partial2_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header1 = UserInclude.new(interface_filename1)
      interface_header2 = UserInclude.new(interface_filename2)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial1')
        .and_return(interface_filename1)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial2')
        .and_return(interface_filename2)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(interface_header1)
      expect(result).to include(interface_header2)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial1.h'))
      expect(result).not_to include(UserInclude.new('partial2.h'))
    end

    it "remaps testable partial to implementation header" do
      includes = [UserInclude.new('header1.h'), UserInclude.new('partial_module.h'), UserInclude.new('header2.h')]
      partials = {
        'partial_module' => make_partial_config(tests_type: Partials::PUBLIC)
      }
      filename = 'module_impl.h'
      impl_header = UserInclude.new(filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('partial_module.h'))
      expect(result).to include(UserInclude.new('header2.h'))
    end

    it "remaps mix of mockable and testable partials" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial1.h'),
        UserInclude.new('partial2.h'),
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial1' => make_partial_config(mocks_type: Partials::PUBLIC),
        'partial2' => make_partial_config(tests_type: Partials::PRIVATE)
      }
      impl_filename = 'module_impl.h'
      interface1_filename = 'partial1_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header1 = UserInclude.new(interface1_filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial1')
        .and_return(interface1_filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(interface_header1)
      expect(result).to include(UserInclude.new('partial2.h'))
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial1.h'))
    end

    it "removes duplicates after remapping" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial_module.h'),
        UserInclude.new('header1.h'),
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::PUBLIC)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)

      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)

      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)

      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )

      expect(result.count(UserInclude.new('header1.h'))).to eq(1)
      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header2.h'))
    end

    it "handles case-insensitive module header removal" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('module.h'),
        UserInclude.new('MODULE.H'),
        UserInclude.new('header2.h')
      ]
      partials = {}
      filename ='module_impl.h'
      impl_header = UserInclude.new(filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('module.h'))
      expect(result).not_to include(UserInclude.new('MODULE.H'))
    end

    it "handles case-insensitive partial module remapping" do
      includes = [
        UserInclude.new('header1.h'),
        UserInclude.new('partial_module.h'),
        UserInclude.new('PARTIAL_MODULE.H'),
        UserInclude.new('header2.h')
      ]
      partials = {
        'partial_module' => make_partial_config(mocks_type: Partials::PUBLIC)
      }
      impl_filename = 'module_impl.h'
      interface_filename = 'partial_module_interface.h'
      impl_header = UserInclude.new(impl_filename)
      interface_header = UserInclude.new(interface_filename)
      
      allow(@file_path_utils).to receive(:form_partial_implementation_header_filename)
        .with('module')
        .and_return(impl_filename)
      
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('partial_module')
        .and_return(interface_filename)
      
      result = @partializer.remap_implementation_source_includes(
        name: 'module',
        includes: includes,
        partials: partials
      )
      
      expect(result).to include(impl_header)
      expect(result).to include(interface_header)
      expect(result).to include(UserInclude.new('header1.h'))
      expect(result).to include(UserInclude.new('header2.h'))
      expect(result).not_to include(UserInclude.new('partial_module.h'))
      expect(result).not_to include(UserInclude.new('PARTIAL_MODULE.H'))
    end
  end

  ###
  ### searched_header()
  ###

  context "#searched_header" do
    # The answer for a module whose real header, found only by the search, holds `items`
    def searched_header(*items, mocks: nil)
      allow(@c_extractor).to receive(:from_file).with( 'src/sensor.h' ).and_return( CExtractorTypes::CModule.new( element_sequence: items ) )
      return @partializer.searched_header( searching_config( mocks: mocks ) )
    end

    def searching_config(mocks: nil)
      return PartializerConfig::Config.new(
        module: 'src/sensor', header: Partials::ConfigFileInfo.new( searched_filepath: 'src/sensor.h' ),
        mocks: PartializerConfig::PartialFunctions.new( type: mocks )
      )
    end

    def function(body)
      return CExtractorTypes::CFunctionDefinition.new( name: 'twice', signature: 'int twice(int a)', body: body )
    end

    def variable(*decorators)
      return CExtractorTypes::CVariableDeclaration.new( name: 'count', type: 'int', text: 'int count;', decorators: decorators )
    end

    it "is nil, with nothing read, where the search found no header the lookup missed" do
      expect(@c_extractor).not_to receive(:from_file)

      expect( @partializer.searched_header( PartializerConfig::Config.new( module: 'sensor', header: Partials::ConfigFileInfo.new ) ) ).to be_nil
    end

    it "is the header's #include where it holds only what every file may read" do
      type = CExtractorTypes::CStatement.new( kind: :typedef, text: 'typedef int sensor_t;' )

      expect( searched_header( type, variable( 'extern' ), function( '{ return 2 * a; }' ) ) ).to eq( UserInclude.new( 'src/sensor.h' ) )
    end

    # A stand-in that stops the compile, since another header may include the real one too
    def withheld
      return eq( '#error "The real header sensor.h can\'t be read beside this one"' )
    end

    # Each file reading the header would have its own copy, and the test would check the wrong one
    it "withholds a header that gives something storage" do
      expect( searched_header( variable( 'static' ) ).to_s ).to withheld
      expect( searched_header( function( '{ static int n; return n++; }' ) ).to_s ).to withheld
      expect( searched_header( CExtractorTypes::CStatement.new( kind: :invocation, text: 'DEFINE_POOL(a)' ) ).to_s ).to withheld
    end

    it "withholds a mocked module's header that holds a function's body, which would answer for the mock" do
      expect( searched_header( function( '{ return 2 * a; }' ), mocks: Partials::PUBLIC ).to_s ).to withheld
      expect( searched_header( variable( 'extern' ), mocks: Partials::PUBLIC ).to_s ).to eq( '#include "sensor.h"' )
    end

    it "withholds a header where only one of its items gives something storage" do
      type = CExtractorTypes::CStatement.new( kind: :typedef, text: 'typedef int sensor_t;' )

      expect( searched_header( type, variable( 'static' ) ).to_s ).to withheld
    end

    it "withholds a mocked module's header where only one of its items is a function's body" do
      type = CExtractorTypes::CStatement.new( kind: :typedef, text: 'typedef int sensor_t;' )

      expect( searched_header( type, function( '{ return 2 * a; }' ), mocks: Partials::PUBLIC ).to_s ).to withheld
    end

    it "withholds a header that can't be read as C, which may hold either" do
      allow(@c_extractor).to receive(:from_file).and_raise( CeedlingException.new( 'too long' ) )

      expect( @partializer.searched_header( searching_config ).to_s ).to withheld
    end

    it "leaves a withheld header as it is where a header is spelled by the search paths" do
      header = searched_header( variable( 'static' ) )

      expect( header.spelled_by( double( 'HeaderSearch' ), resolved: true ) ).to equal( header )
    end
  end

  ###
  ### The remaps of generated headers, second form
  ###

  context "remapping a generated header's includes for its second form" do
    HEADER_REMAPS = %i[remap_types_header_includes remap_implementation_header_includes remap_interface_header_includes].freeze

    before(:each) do
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename) { |name| File.join( File.dirname( name ), "#{File.basename( name )}_interface.h" ).delete_prefix( './' ) }
    end

    # A module's config, with the names its source includes
    def config(mocks: nil, tests: nil, includes: [])
      made        = make_partial_config( mocks_type: mocks, tests_type: tests )
      made.source = OpenStruct.new( includes: includes.map { |name| UserInclude.new( name ) } )
      return made
    end

    # Each remap's leading and following groups, as filepaths
    def second_forms(source, partials)
      return HEADER_REMAPS.map do |remap|
        groups = @partializer.public_send(
          remap, name: 'module', source_includes: source.map { |name| UserInclude.new( name ) }, partials: partials, second_form: true
        )
        [groups.leading.map( &:filepath ), groups.following.map( &:filepath )]
      end.uniq
    end

    it "keeps another tested module's real header" do
      partials = { 'module' => config( tests: :public ), 'other' => config( tests: :public ) }

      expect( second_forms( ['other.h', 'module.h', 'log.h'], partials ) ).to eq( [[['other.h'], ['log.h']]] )
    end

    it "gives another mocked module's interface header in place of its real one" do
      partials = { 'module' => config( tests: :public ), 'other' => config( mocks: :public ) }

      expect( second_forms( ['module.h', 'other.h', 'log.h'], partials ) ).to eq( [[[], ['other_interface.h', 'log.h']]] )
    end

    it "never gives the module its own interface header" do
      partials = { 'module' => config( tests: :public, mocks: :private ), 'other' => config( tests: :public ) }

      expect( second_forms( ['module.h', 'other.h'], partials ) ).to eq( [[[], ['other.h']]] )
    end

    # `other.h` may include the real `bus.h`, whose inline functions would answer for the mock
    it "puts every mocked module's interface header ahead of the first real header it keeps" do
      partials = {
        'module' => config( tests: :public ), 'other' => config( tests: :public ),
        'bus' => config( mocks: :public ), 'drivers/pin' => config( mocks: :private )
      }

      expect( second_forms( ['log.h', 'other.h', 'module.h', 'bus.h'], partials ) ).to eq(
        [[['log.h', 'bus_interface.h', 'drivers/pin_interface.h', 'other.h'], []]]
      )
    end

    it "leaves a mocked module that includes another Partial module in its place" do
      partials = {
        'module' => config( tests: :public ), 'other' => config( tests: :public ), 'bus' => config( mocks: :public, includes: ['other.h'] )
      }

      expect( second_forms( ['other.h', 'module.h', 'bus.h'], partials ) ).to eq( [[['other.h'], ['bus_interface.h']]] )
    end

    it "moves ahead a mocked module that includes only its own header and unpartialized ones" do
      partials = {
        'module' => config( tests: :public ), 'other' => config( tests: :public ),
        'bus' => config( mocks: :public, includes: ['bus.h', 'stdint.h'] )
      }

      expect( second_forms( ['other.h', 'module.h', 'bus.h'], partials ) ).to eq( [[['bus_interface.h', 'other.h'], []]] )
    end

    it "adds no interface header where it keeps no real one" do
      partials = { 'module' => config( tests: :public ), 'bus' => config( mocks: :public ) }

      expect( second_forms( ['log.h', 'module.h'], partials ) ).to eq( [[['log.h'], []]] )
    end

    context "with a real header the module is read without" do
      let(:own) { UserInclude.new( 'src/module.h', include_path: 'src/module.h' ) }

      def with_own_header(source, partials, types_header: nil)
        extra = types_header ? { types_header: types_header } : {}
        return HEADER_REMAPS.drop( types_header ? 1 : 0 ).map do |remap|
          groups = @partializer.public_send(
            remap, name: 'module', source_includes: source.map { |name| UserInclude.new( name ) }, partials: partials, second_form: true, own_header: own, **extra
          )
          expect( groups.leading.find { |include| include.equal?( own ) } ).not_to be_nil
          [groups.leading.map( &:filepath ), groups.following.map( &:filepath )]
        end.uniq
      end

      # The types header may name types the real header holds
      it "puts it where the source includes it, ahead of the types header" do
        partials = { 'module' => config( tests: :public ) }

        expect( with_own_header( ['config.h', 'module.h', 'log.h'], partials ) ).to eq( [[['config.h', 'src/module.h'], ['log.h']]] )
        expect( with_own_header( ['config.h', 'module.h'], partials, types_header: 'module_types.h' ) ).to eq( [[['config.h', 'src/module.h', 'module_types.h'], []]] )
      end

      it "puts it last where the source never includes it" do
        expect( with_own_header( ['config.h'], { 'module' => config( tests: :public ) } ) ).to eq( [[['config.h', 'src/module.h'], []]] )
      end

      # That header may lead to the mocked module's own, whose inline functions would answer
      it "puts every mocked module's interface header ahead of it" do
        partials = { 'module' => config( tests: :public ), 'bus' => config( mocks: :public ) }

        expect( with_own_header( ['config.h', 'module.h', 'bus.h'], partials ) ).to eq( [[['config.h', 'bus_interface.h', 'src/module.h'], []]] )
      end
    end

    # The last includes of an implementation header, which only its second form has
    def closing(source, partials, second_form: true)
      return @partializer.remap_implementation_header_includes(
        name: 'module', source_includes: source.map { |name| UserInclude.new( name ) }, partials: partials, second_form: second_form
      ).closing.map( &:filepath )
    end

    # A header reached some other way may still hold a mocked module's real functions, which the
    # interface header reports
    it "closes an implementation header with each mocked module's interface header it hasn't named" do
      partials = {
        'module' => config( tests: :public, mocks: :private ), 'other' => config( tests: :public ),
        'bus' => config( mocks: :public ), 'pin' => config( mocks: :public )
      }

      expect( closing( ['module.h', 'bus.h'], partials ) ).to eq( ['pin_interface.h'] )
      expect( closing( ['module.h', 'bus.h'], partials, second_form: false ) ).to eq( [] )
    end
  end

  ###
  ### remap_types_header_includes()
  ###

  context "#remap_types_header_includes" do
    # The source meets its later includes only after the module header, so they follow
    # whatever the header supplies
    context "grouping includes where the source includes the module's header" do
      def types_groups(source, header = [], partials: {})
        @partializer.remap_types_header_includes(
          name: 'module', source_includes: source.map { |name| UserInclude.new( name ) },
          header_includes: header.map { |name| UserInclude.new( name ) }, partials: partials
        )
      end

      def filenames(groups)
        [groups.leading.map( &:filename ), groups.following.map( &:filename )]
      end

      it "puts the header's includes after the source's earlier ones, and the rest after them" do
        groups = types_groups( ['config.h', 'module.h', 'log.h'], ['base.h'] )

        expect( filenames( groups ) ).to eq( [['config.h', 'base.h'], ['log.h']] )
      end

      it "keeps an include named in both groups in its earlier place" do
        groups = types_groups( ['module.h', 'base.h'], ['base.h'] )

        expect( filenames( groups ) ).to eq( [['base.h'], []] )
      end

      # The place a missing own header holds is no header, so it can't name another module
      it "names no mocked module through the place a missing own header holds" do
        allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
          .with('calibration').and_return('ceedling_partial_calibration_interface.h')

        groups = @partializer.remap_types_header_includes(
          name: 'sensors/Calibration', source_includes: [], header_includes: [UserInclude.new( 'base.h' )],
          partials: {
            'sensors/Calibration' => make_partial_config(mocks_type: :private, header: 'src/sensors/Calibration.h'),
            'calibration'         => make_partial_config(mocks_type: :private, header: 'src/calibration.h')
          }
        )

        expect( filenames( groups ) ).to eq( [['base.h'], []] )
      end

      # A bare name claims its basename, but not a header that a same-named module named by
      # directory claims by its path
      it "leaves a same-named module named by directory its own header" do
        allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
          .with('drivers/zspi/config').and_return('drivers/zspi/ceedling_partial_config_interface.h')

        groups = @partializer.remap_types_header_includes(
          name: 'config', source_includes: [], header_includes: [UserInclude.new( 'include/drivers/zspi/config.h' )],
          partials: {
            'config'              => make_partial_config(tests_type: :public, header: 'include/drivers/uart/config.h'),
            'drivers/zspi/config' => make_partial_config(mocks_type: :private, header: 'include/drivers/zspi/config.h')
          }
        )

        expect( groups.leading.map( &:filepath ) ).to eq( ['drivers/zspi/ceedling_partial_config_interface.h'] )
        expect( groups.following ).to eq( [] )
      end

      it "leaves nothing to follow when the source never includes the module's header" do
        groups = types_groups( ['a.h', 'b.h'], ['c.h'] )

        expect( filenames( groups ) ).to eq( [['a.h', 'b.h', 'c.h'], []] )
      end

      it "keeps a system include ahead of everything" do
        groups = @partializer.remap_types_header_includes(
          name: 'module', source_includes: [UserInclude.new( 'module.h' ), SystemInclude.new( 'stdint.h' )],
          header_includes: [], partials: {}
        )

        expect( filenames( groups ) ).to eq( [['stdint.h'], []] )
      end

      it "redirects a mocked dependency within the following group" do
        allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
          .with('other').and_return('ceedling_partial_other_interface.h')

        groups = types_groups( ['module.h', 'other.h'], partials: { 'other' => make_partial_config(mocks_type: :public) } )

        expect( filenames( groups ) ).to eq( [[], ['ceedling_partial_other_interface.h']] )
      end

      it "logs every include and no boundary" do
        expect(@loginator).to receive(:log_list).with(
          [UserInclude.new( 'config.h' ), UserInclude.new( 'log.h' )], anything, Verbosity::OBNOXIOUS
        )

        @partializer.remap_types_header_includes(
          name: 'module', source_includes: [UserInclude.new( 'config.h' ), UserInclude.new( 'module.h' ), UserInclude.new( 'log.h' )],
          partials: {}, test: 'a_test'
        )
      end
    end

    # Nothing replaces this module's own header here. The types header cannot include itself, so
    # its own entry is simply dropped.
    it "drops the module's own header without substituting anything" do
      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('module.h'), UserInclude.new('foundation.h')],
        partials: {}
      ).to_a

      expect( result ).to eq([UserInclude.new('foundation.h')])
    end

    it "keeps every other include in its original relative order" do
      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('first.h'), UserInclude.new('module.h'), UserInclude.new('last.h')],
        partials: {}
      ).to_a

      expect( result.map( &:filename ) ).to eq(['first.h', 'last.h'])
    end

    # Another partialized module's real header would reintroduce exactly the content that
    # module's own Partial replaced, so a mocked one is redirected to its generated interface
    # header and an unmocked one is dropped.
    it "redirects a mocked partialized dependency to its interface header" do
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('other')
        .and_return('ceedling_partial_other_interface.h')

      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('module.h'), UserInclude.new('other.h')],
        partials: { 'other' => make_partial_config(mocks_type: :public) }
      ).to_a

      expect( result.map( &:filename ) ).to eq(['ceedling_partial_other_interface.h'])
    end

    # Whatever the real header declared, the includes after it could rely on. Its interface
    # header declares the same names, so it belongs at the same place.
    it "puts a mocked dependency's interface header where its real header was" do
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .with('other')
        .and_return('ceedling_partial_other_interface.h')

      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('first.h'), UserInclude.new('other.h'), UserInclude.new('last.h'), UserInclude.new('module.h')],
        partials: { 'other' => make_partial_config(mocks_type: :public) }
      ).to_a

      expect( result.map( &:filename ) ).to eq(['first.h', 'ceedling_partial_other_interface.h', 'last.h'])
    end

    it "drops a partialized dependency that is not mocked" do
      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('module.h'), UserInclude.new('other.h')],
        partials: { 'other' => make_partial_config(tests_type: :public) }
      ).to_a

      expect( result ).to be_empty
    end

    # Comparing a module name to an include means comparing names, and GH #1266 was that going
    # wrong. A header whose basename merely extends the module's is a different file.
    it "leaves a header whose name only extends a partialized module's name" do
      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('module.h'), UserInclude.new('other_extra.h'), UserInclude.new('other.h')],
        partials: { 'other' => make_partial_config(tests_type: :public) }
      ).to_a

      expect( result.map( &:filename ) ).to eq(['other_extra.h'])
    end

    # The interface header includes the types header, so carrying it back into the types header
    # would fold that file's function declarations into this one. wondrous_forest's
    # ForestMonitor is tested and mocked at once, which is the shape that makes this matter.
    it "never carries this module's own interface header, even when it is also mocked" do
      allow(@file_path_utils).to receive(:form_partial_interface_header_filename)
        .and_return('ceedling_partial_module_interface.h')

      result = @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('module.h'), UserInclude.new('foundation.h')],
        partials: { 'module' => make_partial_config(tests_type: :public, mocks_type: :private) }
      ).to_a

      expect( result.map( &:filename ) ).to eq(['foundation.h'])
    end

    it "logs the carried list under its own noun when a test is named" do
      expect(@loginator).to receive(:log_list).with(
        anything,
        'Dependency includes to carry into the shared types header for Partial a_test::module:',
        Verbosity::OBNOXIOUS
      )

      @partializer.remap_types_header_includes(
        name: 'module',
        source_includes: [UserInclude.new('foundation.h')],
        partials: {},
        test: 'a_test'
      ).to_a
    end
  end

  ###
  ### extract_module_contents()
  ###

  context "#extract_module_contents" do
    before(:each) do
      @name = 'TestModule'

      # associate_function_line_numbers is called for every file processed; stub by default
      allow(@partializer_helper).to receive(:associate_function_line_numbers)
      # static var extraction/promotion called for every file processed; stub by default
      allow(@partializer_helper).to receive(:promote_function_scope_statics)
      allow(@partializer_helper).to receive(:validate_function_names_readable)
    end

    # Every later step finds a definition by its name
    it "stops on a definition it can't name before anything reads the name" do
      unnamed = CExtractorTypes::CFunctionDefinition.new(name: nil, signature: 'int __count__(void)')
      source_contents = CExtractorTypes::CModule.new(function_definitions: [unnamed])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(filepath: '/src/module1.c', assembled_filepath: '/build/preproc/module1.i')
      )

      allow(@c_extractor).to receive(:from_file).and_return(source_contents)
      expect(@partializer_helper).to receive(:validate_function_names_readable)
        .with(source_contents, config).and_raise(CeedlingException, 'unreadable')
      expect(@partializer_helper).not_to receive(:associate_function_line_numbers)
      expect(@partializer_helper).not_to receive(:promote_function_scope_statics)

      expect { @partializer.extract_module_contents(@name, config) }
        .to raise_error(CeedlingException, 'unreadable')
    end

    it "returns empty CModule when both assembled_filepaths are nil" do
      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/path/to/header.h', assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(filepath: '/path/to/source.c', assembled_filepath: nil)
      )

      expect(@c_extractor).not_to receive(:from_file)
      expect(@partializer_helper).not_to receive(:associate_function_line_numbers)
      expect(@partializer_helper).not_to receive(:promote_function_scope_statics)

      result = @partializer.extract_module_contents(@name, config)

      expect(result.function_definitions).to eq([])
      expect(result.variable_declarations).to eq([])
    end

    it "extracts contents from header preprocessed file only" do
      header_funcs = [
        CExtractorTypes::CFunctionDefinition.new(name: 'func1', signature: 'void func1(void)'),
        CExtractorTypes::CFunctionDefinition.new(name: 'func2', signature: 'int func2(int x)')
      ]
      header_contents = CExtractorTypes::CModule.new(function_definitions: header_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/path/to/header.h', assembled_filepath: '/build/preproc/header.i'),
        source: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil)
      )

      expect(@c_extractor).to receive(:from_file).with('/build/preproc/header.i').and_return(header_contents)
      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: header_funcs, filepath: '/path/to/header.h', raw_filepath: nil
      )

      result = @partializer.extract_module_contents(@name, config)

      expect(result.function_definitions).to eq(header_funcs)
      expect(result.variable_declarations).to eq([])
    end

    it "extracts contents from source preprocessed file only" do
      source_funcs = [
        CExtractorTypes::CFunctionDefinition.new(name: 'func1', signature: 'static void func1(void)'),
        CExtractorTypes::CFunctionDefinition.new(name: 'func2', signature: 'static int func2(int x)')
      ]
      source_contents = CExtractorTypes::CModule.new(function_definitions: source_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(filepath: '/path/to/source.c', assembled_filepath: '/build/preproc/source.i')
      )

      expect(@c_extractor).to receive(:from_file).with('/build/preproc/source.i').and_return(source_contents)
      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: source_funcs, filepath: '/path/to/source.c', raw_filepath: nil
      )

      result = @partializer.extract_module_contents(@name, config)

      expect(result.function_definitions).to eq(source_funcs)
      expect(result.variable_declarations).to eq([])
    end

    it "extracts and merges contents from both source and header preprocessed files" do
      source_funcs = [
        CExtractorTypes::CFunctionDefinition.new(name: 'func1', signature: 'static void func1(void)'),
        CExtractorTypes::CFunctionDefinition.new(name: 'func2', signature: 'static int func2(int x)')
      ]
      header_funcs = [
        CExtractorTypes::CFunctionDefinition.new(name: 'func3', signature: 'void func3(void)'),
        CExtractorTypes::CFunctionDefinition.new(name: 'func4', signature: 'int func4(int x)')
      ]
      source_contents = CExtractorTypes::CModule.new(function_definitions: source_funcs, variable_declarations: [CExtractorTypes::CVariableDeclaration.new(name: 'var1')])
      header_contents = CExtractorTypes::CModule.new(function_definitions: header_funcs, variable_declarations: [CExtractorTypes::CVariableDeclaration.new(name: 'var2')])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/path/to/header.h', assembled_filepath: '/build/preproc/header.i'),
        source: Partials::ConfigFileInfo.new(filepath: '/path/to/source.c', assembled_filepath: '/build/preproc/source.i')
      )

      allow(@c_extractor).to receive(:from_file).with('/build/preproc/source.i').and_return(source_contents)
      allow(@c_extractor).to receive(:from_file).with('/build/preproc/header.i').and_return(header_contents)
      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: source_funcs, filepath: '/path/to/source.c', raw_filepath: nil
      )
      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: header_funcs, filepath: '/path/to/header.h', raw_filepath: nil
      )

      result = @partializer.extract_module_contents(@name, config)

      expect(result.function_definitions).to eq(header_funcs + source_funcs)
      expect(result.variable_declarations).to eq(header_contents.variable_declarations + source_contents.variable_declarations)
    end

    # The original filepath names each function, and the raw copy locates it
    it "locates each file's functions in the raw copy its record names, under the original filepath" do
      source_funcs = [CExtractorTypes::CFunctionDefinition.new(name: 'func1')]
      source_contents = CExtractorTypes::CModule.new(function_definitions: source_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(
          filepath: '/src/module1.c', assembled_filepath: '/build/preproc/module1.i', raw_directives_only_filepath: '/build/raw/module1.c'
        )
      )

      allow(@c_extractor).to receive(:from_file).and_return(source_contents)

      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: source_funcs, filepath: '/src/module1.c', raw_filepath: '/build/raw/module1.c'
      )

      @partializer.extract_module_contents(@name, config)
    end

    it "returns empty CModule when a preprocessed file has no contents" do
      empty_contents = CExtractorTypes::CModule.new(function_definitions: [], variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/path/to/header.h', assembled_filepath: '/build/preproc/header.i'),
        source: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil)
      )

      expect(@c_extractor).to receive(:from_file).and_return(empty_contents)
      expect(@partializer_helper).to receive(:associate_function_line_numbers).with(
        funcs: [], filepath: '/path/to/header.h', raw_filepath: nil
      )

      result = @partializer.extract_module_contents(@name, config)

      expect(result.function_definitions).to eq([])
      expect(result.variable_declarations).to eq([])
    end

    # Promotion adds to the file's own module, ahead of each function, before the module merges
    it "promotes function-scope statics in each file's module" do
      source_contents = CExtractorTypes::CModule.new(function_definitions: [], variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(filepath: '/src/module1.c', assembled_filepath: '/build/preproc/module1.i')
      )

      allow(@c_extractor).to receive(:from_file).and_return(source_contents)
      expect(@partializer_helper).to receive(:promote_function_scope_statics)
        .with(source_contents, name: @name, module_name: 'module1', file_type: 'source')

      @partializer.extract_module_contents(@name, config)
    end

    it "reconciles the source's module with its expanded code when the record names one" do
      source_funcs    = [CExtractorTypes::CFunctionDefinition.new(name: 'func1')]
      source_contents = CExtractorTypes::CModule.new(function_definitions: source_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(
          filepath:           '/src/module1.c',
          assembled_filepath: '/build/preproc/module1.i',
          expansion_filepath: '/build/preproc/full_expansion/module1.c'
        )
      )

      allow(@c_extractor).to receive(:from_file).with('/build/preproc/module1.i').and_return(source_contents)
      allow(@partializer_helper).to receive(:associate_function_line_numbers)

      expect(@partializer_reconciler).to receive(:reconcile).with(
        c_module: source_contents, expansion_filepath: '/build/preproc/full_expansion/module1.c', name: @name, module_name: 'module1', file_type: 'source'
      )

      @partializer.extract_module_contents(@name, config)
    end

    it "reconciles the header's module with its expanded code when the record names one" do
      header_funcs    = [CExtractorTypes::CFunctionDefinition.new(name: 'func1')]
      header_contents = CExtractorTypes::CModule.new(function_definitions: header_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(
          filepath:           '/path/to/header.h',
          assembled_filepath: '/build/preproc/header.h',
          expansion_filepath: '/build/preproc/full_expansion/header.h'
        ),
        source: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil)
      )

      allow(@c_extractor).to receive(:from_file).with('/build/preproc/header.h').and_return(header_contents)
      allow(@partializer_helper).to receive(:associate_function_line_numbers)

      expect(@partializer_reconciler).to receive(:reconcile).with(
        c_module: header_contents, expansion_filepath: '/build/preproc/full_expansion/header.h', name: @name, module_name: 'module1', file_type: 'header'
      )

      @partializer.extract_module_contents(@name, config)
    end

    it "reconciles nothing when the record names no expanded code" do
      source_funcs    = [CExtractorTypes::CFunctionDefinition.new(name: 'func1')]
      source_contents = CExtractorTypes::CModule.new(function_definitions: source_funcs, variable_declarations: [])

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil),
        source: Partials::ConfigFileInfo.new(
          filepath:           '/src/module1.c',
          assembled_filepath: '/build/preproc/module1.i',
          expansion_filepath: nil
        )
      )

      allow(@c_extractor).to receive(:from_file).with('/build/preproc/module1.i').and_return(source_contents)
      allow(@partializer_helper).to receive(:associate_function_line_numbers)

      expect(@partializer_reconciler).not_to receive(:reconcile)

      @partializer.extract_module_contents(@name, config)
    end

    # Locating declarations costs a search of the file's text each, so only carried ones are located
    it "leaves declarations unlocated during extraction" do
      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/src/module1.h', assembled_filepath: '/build/preproc/module1.h'),
        source: Partials::ConfigFileInfo.new(filepath: nil, assembled_filepath: nil)
      )
      decls = [CExtractorTypes::CFunctionDeclaration.new(name: 'tick', signature: 'int tick(void);')]
      allow(@c_extractor).to receive(:from_file).and_return(CExtractorTypes::CModule.new(function_declarations: decls))

      expect(@partializer_helper).not_to receive(:associate_declaration_line_numbers)
      expect(@file_wrapper).not_to receive(:read)

      @partializer.extract_module_contents(@name, config)
    end

    context "marking functions an included header defines inline" do
      # Each file's record names the raw copy its preprocessing kept
      def file(filepath, raw: nil)
        Partials::ConfigFileInfo.new(
          filepath: filepath, assembled_filepath: filepath && "/build/preproc/#{File.basename( filepath )}", raw_directives_only_filepath: raw
        )
      end

      let(:config) do
        PartializerConfig::Config.new( module: 'engine', header: file( nil ), source: file( 'src/engine.c', raw: 'raw/src/engine.c' ) )
      end
      let(:twice) { CExtractorTypes::CFunctionDeclaration.new( name: 'engine_get_twice', signature: 'int engine_get_twice(void);' ) }
      let(:both_files) do
        PartializerConfig::Config.new(
          module: 'engine', header: file( 'src/engine.h', raw: 'raw/src/engine.h' ), source: file( 'src/engine.c', raw: 'raw/src/engine.c' )
        )
      end

      # The raw copy holds every header the file includes, so the inline body is found there.
      # The scan needs only bytes, so the copy is never transcoded.
      it "marks a source declaration against the source's raw copy, read as bytes" do
        allow(@c_extractor).to receive(:from_file).and_return(CExtractorTypes::CModule.new(function_declarations: [twice]))
        allow(@file_wrapper).to receive(:read_binary).with('raw/src/engine.c').and_return('raw bytes')

        expect(@partializer_helper).to receive(:mark_inline_elsewhere).with( decls: [twice], text: 'raw bytes' )
        expect(@file_wrapper).not_to receive(:read)

        @partializer.extract_module_contents(@name, config)
      end

      # A module mocked from its header alone has no source, and every declaration is the header's
      it "marks a header-only Partial's declarations against the header's raw copy" do
        header_only = PartializerConfig::Config.new( module: 'engine', header: file( 'src/engine.h', raw: 'raw/src/engine.h' ), source: file( nil ) )
        allow(@c_extractor).to receive(:from_file).and_return(CExtractorTypes::CModule.new(function_declarations: [twice]))
        allow(@file_wrapper).to receive(:read_binary).with('raw/src/engine.h').and_return('header bytes')

        expect(@partializer_helper).to receive(:mark_inline_elsewhere).with( decls: [twice], text: 'header bytes' )

        @partializer.extract_module_contents(@name, header_only)
      end

      # Each file's raw copy holds the headers that file includes, so each is searched for its own
      it "marks each file's declarations against that file's own raw copy" do
        tick = CExtractorTypes::CFunctionDeclaration.new( name: 'board_tick', signature: 'int board_tick(void);' )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.h').and_return(
          CExtractorTypes::CModule.new(function_declarations: [tick])
        )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.c').and_return(
          CExtractorTypes::CModule.new(function_declarations: [twice])
        )
        allow(@file_wrapper).to receive(:read_binary).with('raw/src/engine.h').and_return('header bytes')
        allow(@file_wrapper).to receive(:read_binary).with('raw/src/engine.c').and_return('source bytes')

        expect(@partializer_helper).to receive(:mark_inline_elsewhere).with( decls: [tick], text: 'header bytes' )
        expect(@partializer_helper).to receive(:mark_inline_elsewhere).with( decls: [twice], text: 'source bytes' )

        @partializer.extract_module_contents(@name, both_files)
      end

      # Only a function the module has no body for can be defined inline elsewhere
      it "marks only the header declarations whose function has no body in the module" do
        get  = CExtractorTypes::CFunctionDeclaration.new( name: 'engine_get', signature: 'int engine_get(void);' )
        tick = CExtractorTypes::CFunctionDeclaration.new( name: 'board_tick', signature: 'int board_tick(void);' )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.h').and_return(
          CExtractorTypes::CModule.new(function_declarations: [get, tick])
        )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.c').and_return(
          CExtractorTypes::CModule.new(function_definitions: [CExtractorTypes::CFunctionDefinition.new(name: 'engine_get')])
        )
        allow(@file_wrapper).to receive(:read_binary).with('raw/src/engine.h').and_return('header bytes')

        expect(@partializer_helper).to receive(:mark_inline_elsewhere).with( decls: [tick], text: 'header bytes' ).once

        @partializer.extract_module_contents(@name, both_files)
      end

      it "reads no file when every declaration's function has a body in the module" do
        get = CExtractorTypes::CFunctionDeclaration.new( name: 'engine_get', signature: 'int engine_get(void);' )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.h').and_return(
          CExtractorTypes::CModule.new(function_declarations: [get])
        )
        allow(@c_extractor).to receive(:from_file).with('/build/preproc/engine.c').and_return(
          CExtractorTypes::CModule.new(function_definitions: [CExtractorTypes::CFunctionDefinition.new(name: 'engine_get')])
        )

        expect(@file_wrapper).not_to receive(:read_binary)
        expect(@partializer_helper).not_to receive(:mark_inline_elsewhere)

        @partializer.extract_module_contents(@name, both_files)
      end

      # A file preprocessed in fallback records no raw copy, whatever an earlier build left on disk
      it "reads no file and marks nothing for a file whose record names no raw copy" do
        config.source.raw_directives_only_filepath = nil
        allow(@c_extractor).to receive(:from_file).and_return(CExtractorTypes::CModule.new(function_declarations: [twice]))

        expect(@file_wrapper).not_to receive(:read_binary)
        expect(@partializer_helper).not_to receive(:mark_inline_elsewhere)

        @partializer.extract_module_contents(@name, config)
      end

      it "reads no file when the file declares no function" do
        allow(@c_extractor).to receive(:from_file).and_return(CExtractorTypes::CModule.new)

        expect(@file_wrapper).not_to receive(:read_binary)

        @partializer.extract_module_contents(@name, config)
      end
    end

    it "stamps every function with the role of the file it came from" do
      header_def  = CExtractorTypes::CFunctionDefinition.new(name: 'clamp')
      header_decl = CExtractorTypes::CFunctionDeclaration.new(name: 'tick')
      source_def  = CExtractorTypes::CFunctionDefinition.new(name: 'get')
      source_decl = CExtractorTypes::CFunctionDeclaration.new(name: 'twice')

      config = PartializerConfig::Config.new(
        module: 'module1',
        header: Partials::ConfigFileInfo.new(filepath: '/src/module1.h', assembled_filepath: '/build/preproc/module1.h'),
        source: Partials::ConfigFileInfo.new(filepath: '/src/module1.c', assembled_filepath: '/build/preproc/module1.c')
      )

      allow(@c_extractor).to receive(:from_file).with('/build/preproc/module1.h').and_return(
        CExtractorTypes::CModule.new(function_definitions: [header_def], function_declarations: [header_decl])
      )
      allow(@c_extractor).to receive(:from_file).with('/build/preproc/module1.c').and_return(
        CExtractorTypes::CModule.new(function_definitions: [source_def], function_declarations: [source_decl])
      )

      @partializer.extract_module_contents(@name, config)

      expect([header_def, header_decl].map(&:origin)).to all(eq(:header))
      expect([source_def, source_decl].map(&:origin)).to all(eq(:source))
    end
  end

  ###
  ### extract_implementation_functions()
  ###

  def make_pf(type: nil, additions: [], subtractions: [])
    OpenStruct.new(type: type, additions: additions, subtractions: subtractions)
  end

  def make_config(tests: make_pf, mocks: make_pf)
    OpenStruct.new(tests: tests, mocks: mocks)
  end

  context "#extract_implementation_functions" do
    it "gives notice of a directive that removes every function it selects" do
      selected  = [double( 'func', name: 'get' )]
      functions = make_pf( type: Partials::PUBLIC, subtractions: ['get'] )
      config    = PartializerConfig::Config.new( module: 'mod', test_filepath: 'test/test_mod.c', tests: functions )
      allow(@partializer_helper).to receive(:filter_and_transform_funcs).and_return( selected )
      allow(@partializer_helper).to receive(:subtract_funcs).and_return( [] )

      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_mod.c' may not build. Its Partial of 'mod' has no function left to test, since the test removes each one by name.

        Take out a `-name` that the test gives for 'mod'.

        See the docs on Partials conventions.
      NOTICE

      @partializer.extract_implementation_functions( test: 'test_mod', partial: 'mod', definitions: [], config: config )
    end

    it "returns nil when config tests type is nil" do
      defs = []
      pf   = make_pf

      expect(@partializer_helper).not_to receive(:find_and_transform_func)

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, nil, :impl).and_return([])
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [], names: []).and_return([])

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to be_nil
    end

    it "delegates initial list to filter_and_transform_funcs for PUBLIC type" do
      defs     = [double('func1', name: 'pub')]
      filtered = [double('impl_func')]
      pf       = make_pf(type: Partials::PUBLIC)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :impl).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to eq(filtered)
    end

    it "delegates initial list to filter_and_transform_funcs for PRIVATE type" do
      defs     = [double('func1', name: 'priv')]
      filtered = [double('impl_func')]
      pf       = make_pf(type: Partials::PRIVATE)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PRIVATE, :impl).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to eq(filtered)
    end

    it "fills list from additions only for ACCUMULATE type" do
      defs  = [double('func1', name: 'named')]
      found = double('impl_func', name: 'named')
      pf    = make_pf(type: Partials::ACCUMULATE, additions: ['named'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::ACCUMULATE, :impl).and_return([])
      expect(@partializer_helper).to receive(:find_and_transform_func)
        .with(name: 'named', primary_funcs: defs, secondary_funcs: [], output_type: :impl)
        .and_return(found)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [found], names: []).and_return([found])

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to eq([found])
    end

    it "adds cross-visibility function from additions to initial list" do
      pub_func  = double('pub',  name: 'pub')
      priv_func = double('priv', name: 'priv')
      defs      = [pub_func, priv_func]
      filtered  = [double('impl_pub', name: 'pub')]
      added     = double('impl_priv', name: 'priv')
      pf        = make_pf(type: Partials::PUBLIC, additions: ['priv'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :impl).and_return(filtered)
      expect(@partializer_helper).to receive(:find_and_transform_func)
        .with(name: 'priv', primary_funcs: defs, secondary_funcs: [], output_type: :impl)
        .and_return(added)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [filtered[0], added], names: []).and_return([filtered[0], added])

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to include(filtered[0], added)
    end

    it "skips addition when function already in initial list (dedup)" do
      func     = double('impl_pub', name: 'pub')
      defs     = [double('def', name: 'pub')]
      filtered = [func]
      pf       = make_pf(type: Partials::PUBLIC, additions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :impl).and_return(filtered)
      expect(@partializer_helper).not_to receive(:find_and_transform_func)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to eq(filtered)
    end

    it "delegates subtractions to subtract_funcs" do
      defs     = [double('func', name: 'pub')]
      filtered = [double('impl_pub', name: 'pub')]
      pf       = make_pf(type: Partials::PUBLIC, subtractions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :impl).and_return(filtered)
      expect(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: ['pub']).and_return([])
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [], names: []).and_return([])

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs, config: make_config(tests: pf)
      )
      expect(result).to eq([])
    end

    it "subtracts mocks.additions from the impl result" do
      defs     = [double('func', name: 'pub')]
      filtered = [double('impl_pub', name: 'pub')]
      test_pf  = make_pf(type: Partials::PUBLIC)
      mock_pf  = make_pf(additions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :impl).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)
      expect(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: ['pub']).and_return([])

      result = @partializer.extract_implementation_functions(
        test: 'test_mod', partial: 'mod', definitions: defs,
        config: make_config(tests: test_pf, mocks: mock_pf)
      )
      expect(result).to eq([])
    end
  end

  ###
  ### extract_interface_functions()
  ###

  context "#extract_interface_functions" do
    it "gives notice of a directive that removes every function it selects" do
      selected  = [double( 'func', name: 'get' )]
      functions = make_pf( type: Partials::PUBLIC, subtractions: ['get'] )
      config    = PartializerConfig::Config.new( module: 'mod', test_filepath: 'test/test_mod.c', mocks: functions )
      allow(@partializer_helper).to receive(:filter_and_transform_funcs).and_return( selected )
      allow(@partializer_helper).to receive(:subtract_funcs).and_return( [] )

      expect(@loginator).to receive(:log).with( <<~NOTICE, Verbosity::COMPLAIN, LogLabels::NOTICE )
        'test/test_mod.c' may not build. Its Partial of 'mod' has no function left to mock, since the test removes each one by name.

        Take out a `-name` that the test gives for 'mod'.

        See the docs on Partials conventions.
      NOTICE

      @partializer.extract_interface_functions( test: 'test_mod', partial: 'mod', definitions: [], declarations: [], config: config )
    end

    it "returns nil when config mocks type is nil" do
      defs  = []
      decls = []
      pf    = make_pf

      expect(@partializer_helper).not_to receive(:find_and_transform_func)

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, nil, :interface).and_return([])
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [], names: []).and_return([])

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to be_nil
    end

    it "delegates initial list to filter_and_transform_funcs for PUBLIC type" do
      defs     = [double('func1', name: 'pub')]
      decls    = []
      filtered = [double('iface_func')]
      pf       = make_pf(type: Partials::PUBLIC)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    it "delegates initial list to filter_and_transform_funcs for PRIVATE type" do
      defs     = [double('func1', name: 'priv')]
      decls    = []
      filtered = [double('iface_func')]
      pf       = make_pf(type: Partials::PRIVATE)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PRIVATE, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    it "merges declaration-only functions into the DEDUCT candidate pool" do
      defn     = double('inline_func', name: 'inline_fn')
      decl     = double('proto_func', name: 'proto_fn', decorators: [], inline_elsewhere: false)
      defs     = [defn]
      decls    = [decl]
      filtered = [double('iface_inline'), double('iface_proto')]
      pf       = make_pf(type: Partials::DEDUCT)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with([defn, decl], Partials::DEDUCT, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    it "merges declaration-only functions into the PUBLIC candidate pool too" do
      defn     = double('def_func', name: 'pub_def')
      decl     = double('decl_func', name: 'pub_decl', decorators: [], inline_elsewhere: false)
      defs     = [defn]
      decls    = [decl]
      filtered = [double('iface_func')]
      pf       = make_pf(type: Partials::PUBLIC)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with([defn, decl], Partials::PUBLIC, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    # Its body lives in a header the module includes, so a mock could never replace it. Mocking
    # it would only define the function twice.
    [Partials::DEDUCT, Partials::PRIVATE].each do |type|
      it "keeps a declaration-only inline function out of the #{type} candidate pool" do
        defn     = double('def_func', name: 'engine_get')
        foreign  = double('extern_inline', name: 'engine_get_twice', decorators: ['extern', 'inline'])
        filtered = [double('iface_func')]
        pf       = make_pf(type: type)

        expect(@partializer_helper).to receive(:filter_and_transform_funcs)
          .with([defn], type, :interface).and_return(filtered)
        allow(@partializer_helper).to receive(:subtract_funcs).and_return(filtered)

        @partializer.extract_interface_functions(
          test: 'test_mod', partial: 'mod',
          definitions: [defn], declarations: [foreign], config: make_config(mocks: pf)
        )
      end
    end

    # Declared without `inline`, it is still a function whose body another header holds
    it "keeps a declaration of a function another header defines inline out of the PUBLIC candidate pool" do
      defn     = double('def_func', name: 'engine_get')
      foreign  = CExtractorTypes::CFunctionDeclaration.new(
        name: 'engine_get_twice', signature: 'int engine_get_twice(void);', inline_elsewhere: true
      )
      filtered = [double('iface_func')]
      pf       = make_pf(type: Partials::PUBLIC)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with([defn], Partials::PUBLIC, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs).and_return(filtered)

      @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: [defn], declarations: [foreign], config: make_config(mocks: pf)
      )
    end

    it "lists a declaration-only inline function it keeps out, at debug verbosity" do
      foreign = double('extern_inline', name: 'engine_get_twice', decorators: ['extern', 'inline'])
      pf      = make_pf(type: Partials::DEDUCT)
      allow(@partializer_helper).to receive(:filter_and_transform_funcs).and_return([])
      allow(@partializer_helper).to receive(:subtract_funcs).and_return([])

      expect(@loginator).to receive(:log_list).with(
        ['`engine_get_twice`'],
        'Not mockable for Partial test_mod::mod (inline, body outside module):',
        Verbosity::DEBUG
      )

      @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: [], declarations: [foreign], config: make_config(mocks: pf)
      )
    end

    it "excludes a declaration already present as a definition with the same name (dedup)" do
      defn     = double('def_func', name: 'shared')
      decl     = double('decl_func', name: 'shared', decorators: [], inline_elsewhere: false) # e.g. header prototype for the same function
      defs     = [defn]
      decls    = [decl]
      filtered = [double('iface_func')]
      pf       = make_pf(type: Partials::DEDUCT)

      expect(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with([defn], Partials::DEDUCT, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    it "fills list from additions only for ACCUMULATE type" do
      defs   = [double('def', name: 'named')]
      decls  = []
      found  = double('iface_func', name: 'named')
      pf     = make_pf(type: Partials::ACCUMULATE, additions: ['named'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::ACCUMULATE, :interface).and_return([])
      expect(@partializer_helper).to receive(:find_and_transform_func)
        .with(name: 'named', primary_funcs: defs, secondary_funcs: decls, output_type: :interface)
        .and_return(found)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [found], names: []).and_return([found])

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq([found])
    end

    it "searches definitions then declarations for additions" do
      defs  = []
      decls = [double('decl', name: 'decl_only', decorators: [], inline_elsewhere: false)]
      found = double('iface_func', name: 'decl_only')
      pf    = make_pf(type: Partials::ACCUMULATE, additions: ['decl_only'])

      # candidates = definitions + declarations (ACCUMULATE ignores this list regardless --
      # it always starts empty -- but it's still built before the type check discards it).
      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(decls, Partials::ACCUMULATE, :interface).and_return([])
      expect(@partializer_helper).to receive(:find_and_transform_func)
        .with(name: 'decl_only', primary_funcs: defs, secondary_funcs: decls, output_type: :interface)
        .and_return(found)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [found], names: []).and_return([found])

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to include(found)
    end

    it "skips addition when function already in initial list (dedup)" do
      func     = double('iface_pub', name: 'pub')
      defs     = [double('def', name: 'pub')]
      decls    = []
      filtered = [func]
      pf       = make_pf(type: Partials::PUBLIC, additions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :interface).and_return(filtered)
      expect(@partializer_helper).not_to receive(:find_and_transform_func)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq(filtered)
    end

    it "delegates subtractions to subtract_funcs" do
      defs     = [double('func', name: 'pub')]
      decls    = []
      filtered = [double('iface_pub', name: 'pub')]
      pf       = make_pf(type: Partials::PUBLIC, subtractions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :interface).and_return(filtered)
      expect(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: ['pub']).and_return([])
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: [], names: []).and_return([])

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls, config: make_config(mocks: pf)
      )
      expect(result).to eq([])
    end

    it "subtracts tests.additions from the interface result" do
      defs     = [double('func', name: 'pub')]
      decls    = []
      filtered = [double('iface_pub', name: 'pub')]
      mock_pf  = make_pf(type: Partials::PUBLIC)
      test_pf  = make_pf(additions: ['pub'])

      allow(@partializer_helper).to receive(:filter_and_transform_funcs)
        .with(defs, Partials::PUBLIC, :interface).and_return(filtered)
      allow(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: []).and_return(filtered)
      expect(@partializer_helper).to receive(:subtract_funcs)
        .with(funcs: filtered, names: ['pub']).and_return([])

      result = @partializer.extract_interface_functions(
        test: 'test_mod', partial: 'mod',
        definitions: defs, declarations: decls,
        config: make_config(tests: test_pf, mocks: mock_pf)
      )
      expect(result).to eq([])
    end
  end


  # A module named with a backslash separator still names a directory. Elsewhere this
  # codebase treats either separator as a separator, and the qualifier validation already
  # rejects a backslash-rooted absolute path, so detection has to agree.
  describe 'a module named with a backslash separator' do
    it 'is treated as naming a directory' do
      expect( @partializer.send(:_names_directory?, 'drivers\\uart/config') ).to be true
    end

    it 'is treated as naming a directory when backslash is the only separator' do
      expect( @partializer.send(:_names_directory?, 'drivers\\config') ).to be true
    end

    it 'leaves a bare module name naming none' do
      expect( @partializer.send(:_names_directory?, 'config') ).to be false
    end
  end
end