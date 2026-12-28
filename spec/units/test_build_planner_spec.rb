# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'rake'
require 'ceedling/filename_extension'
require 'ceedling/test_invoker/test_build_planner'
require 'ceedling/test_invoker/mock_locator'
require 'ceedling/includes/header_search'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/includes/includes'
require 'ceedling/partials/partializer_config'
require 'sequential_batchinator'

PROJECT_BUILD_VENDOR_UNITY_PATH      = 'build/vendor/unity'      unless defined?(PROJECT_BUILD_VENDOR_UNITY_PATH)
PROJECT_BUILD_VENDOR_CMOCK_PATH      = 'build/vendor/cmock'      unless defined?(PROJECT_BUILD_VENDOR_CMOCK_PATH)
PROJECT_BUILD_VENDOR_CEXCEPTION_PATH = 'build/vendor/cexception' unless defined?(PROJECT_BUILD_VENDOR_CEXCEPTION_PATH)
COLLECTION_ALL_SUPPORT = []                           unless defined?(COLLECTION_ALL_SUPPORT)
EXTENSION_SOURCE       = FilenameExtension.new('.c')  unless defined?(EXTENSION_SOURCE)
EXTENSION_HEADER       = FilenameExtension.new('.h')  unless defined?(EXTENSION_HEADER)

describe TestBuildPlanner do
  before(:each) do
    @configurator           = double( "Configurator" )
    # Ceedling always defaults it, and the mock locator reads it
    allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( true )
    @loginator               = double( "Loginator" )
    @reportinator             = double( "Reportinator" )
    @batchinator               = double( "Batchinator" )
    @test_context_extractor     = double( "TestContextExtractor" )
    @include_pathinator          = double( "IncludePathinator" )
    @partializer                 = double( "Partializer" )
    @file_finder                   = double( "FileFinder" )
    @file_path_utils                 = double( "FilePathUtils" )
    @file_wrapper                     = double( "FileWrapper" )
    @plugin_manager                     = double( "PluginManager" )
    @test_source_file_directive_resolver   = double( "TestSourceFileDirectiveResolver" )

    # Each source has an object of its own
    allow(@file_finder).to receive(:find_compiled_test_inputs) { |source| [source] }

    allow(@batchinator).to receive(:exec) { |**options, &block| SequentialBatchinator.new.exec( **options, &block ) }

    # Harmless default -- individual examples needing a specific header search stub this
    # again with a narrower `.with(...)` match.
    @header_search = HeaderSearch.new( [], ->(_dir) { [] } )
    allow(@include_pathinator).to receive(:header_search).and_return( @header_search )
    @test_search_paths = double( "TestSearchPaths" )
    allow(@test_search_paths).to receive(:header_paths) { |testable| testable.search_paths }
    allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
    allow(@include_pathinator).to receive(:prioritized_header_files).and_return( [] )
    allow(@loginator).to receive(:log)

    # Harmless default for #extract_sources examples that don't care about
    # TEST_SOURCE_FILE() directives at all -- no additive or subtractive
    # entries, and the final list passes through remove_subtracted untouched.
    allow(@test_source_file_directive_resolver).to receive(:resolve).and_return( [[], {}] )
    allow(@test_source_file_directive_resolver).to receive(:remove_subtracted) do |sources, subtractive:, test_filepath:|
      sources - subtractive.keys
    end

    @planner = described_class.new(
      {
        :configurator           => @configurator,
        :loginator              => @loginator,
        :reportinator           => @reportinator,
        :batchinator            => @batchinator,
        :test_context_extractor => @test_context_extractor,
        :include_pathinator     => @include_pathinator,
        :partializer            => @partializer,
        :file_finder            => @file_finder,
        :file_path_utils        => @file_path_utils,
        :file_wrapper           => @file_wrapper,
        :plugin_manager         => @plugin_manager,
        :test_source_file_directive_resolver => @test_source_file_directive_resolver,
        # Real, over the same doubles, so mock resolution expectations stay on FileFinder
        :mock_locator           => MockLocator.new(
          configurator: @configurator, include_pathinator: @include_pathinator, test_search_paths: @test_search_paths,
          file_finder: @file_finder, file_path_utils: @file_path_utils
        )
      }
    )

    @testable = TestInvokerTypes::Testable.new(
      :name         => 'a_test',
      :filepath     => 'test/TestFoo.c',
      :paths        => {
        :build    => 'build/test/out/a_test',
        :results  => 'build/test/results/a_test',
        :mocks    => 'build/test/mocks/a_test',
        :partials => 'build/test/partials/a_test'
      },
      :mocks        => {},
      :search_paths => []
    )
    @state = TestInvokerTypes::PipelineState.new(
      :testables => { :a_test => @testable }, :context => :test, :options => [], :lock => Mutex.new
    )
  end

  describe "#stage_determine_files" do
    before(:each) do
      allow(@file_path_utils).to receive(:form_runner_filepath_from_test)
        .with( 'test/TestFoo.c', name: 'a_test' ).and_return( 'build/test/runners/a_test/TestFoo_runner.c' )
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@configurator).to receive(:project_use_partials).and_return( false )
      allow(@plugin_manager).to receive(:pre_test)
    end

    it "builds this test's runner info and an empty mocks hash when it has no mocks" do
      @planner.stage_determine_files( @state )

      expect(@testable.runner).to eq(
        TestInvokerTypes::RunnerInfo.new(
          output_filepath: 'build/test/runners/a_test/TestFoo_runner.c',
          input_filepath:  'test/TestFoo.c'
        )
      )
      expect(@testable.mocks).to eq({})
    end

    it "notifies the plugin manager that this test file has been planned" do
      expect(@plugin_manager).to receive(:pre_test).with( 'test/TestFoo.c' )

      @planner.stage_determine_files( @state )
    end

    it "skips Partials config assembly when the project has Partials disabled" do
      expect(@test_context_extractor).to_not receive(:lookup_partials_config)

      @planner.stage_determine_files( @state )

      expect(@testable.partials.configs).to eq({})
    end

    context "when the project has Partials enabled" do
      before(:each) do
        allow(@configurator).to receive(:project_use_partials).and_return( true )
      end

      it "assembles and stores this test file's Partials configuration" do
        configs = { 'Foo' => double( "Config" ) }
        allow(@test_context_extractor).to receive(:lookup_partials_config)
          .with( 'test/TestFoo.c' ).and_return( configs )
        allow(@partializer).to receive(:populate_filepaths).and_return( configs )

        @planner.stage_determine_files( @state )

        expect(@testable.partials.configs).to eq( configs )
      end

      # Resolution has to see this one test's own ordered header list, which is what
      # lets a TEST_INCLUDE_PATH() in the test decide which module it gets. The test's one
      # header search goes along, for the header its compiler would read.
      it "resolves each Partial module against this test's own ordered header list" do
        configs = { 'config' => double( "Config" ) }
        ordered = ['include/drivers/uart/config.h']
        @testable.compile_defines    = %w[TEST CHIP]
        @testable.preprocess_defines = %w[TEST PREPROCESS]

        allow(@test_context_extractor).to receive(:lookup_partials_config).and_return( configs )
        allow(@include_pathinator).to receive(:prioritized_header_files)
          .with( @testable.search_paths ).and_return( ordered )

        expect(@partializer).to receive(:populate_filepaths)
          .with( configs, collection: ordered, search: @header_search, test_filepath: 'test/TestFoo.c', defines: %w[TEST CHIP PREPROCESS] )
          .and_return( configs )

        @planner.stage_determine_files( @state )
      end
    end

    context "with a non-Partial mocked header" do
      before(:each) do
        allow(@file_path_utils).to receive(:form_mock_output_path) { |root, subdir| subdir.to_s.empty? ? root : File.join( root, subdir ) }
        mock = MockInclude.new( 'MockFoo.h' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
        allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
        allow(@file_finder).to receive(:resolve_mock)
          .with( 'MockFoo.h', collection: @header_search, complain: :error ).and_return( ['src/drivers/foo.h', 'drivers'] )
        allow(@file_path_utils).to receive(:form_preprocessed_file_filepath)
          .with( 'src/drivers/foo.h', 'a_test' ).and_return( 'build/test/preprocess/files/a_test/full_expansion/foo.h' )
      end

      it "resolves the mock's real header and mirrored subdirectory, using the raw source as input when mock preprocessing is disabled" do
        allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( false )

        @planner.stage_determine_files( @state )

        expect(@testable.mocks[:'drivers/MockFoo']).to eq(
          TestInvokerTypes::MockDetails.new(
            name:     'MockFoo',
            filepath: 'src/drivers/foo.h',
            path:     'drivers',
            source:   'src/drivers/foo.h',
            input:    'src/drivers/foo.h',
            partial:  false,
            include_path: 'MockFoo.h'
          )
        )
      end

      it "uses the preprocessed file as input when mock preprocessing is enabled" do
        allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( true )

        @planner.stage_determine_files( @state )

        expect(@testable.mocks[:'drivers/MockFoo'].input).to eq( 'build/test/preprocess/files/a_test/full_expansion/foo.h' )
      end
    end

    # Two headers directly in two include roots mirror alike, and only their #include
    # folders tell their mocks apart
    it "keeps two same-named mocks whose #include folders alone differ" do
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [MockInclude.new( 'a/MockFoo.h' ), MockInclude.new( 'b/MockFoo.h' )] )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( false )
      allow(@file_finder).to receive(:resolve_mock).with( 'a/MockFoo.h', collection: @header_search, complain: :error ).and_return( ['inc/a/foo.h', ''] )
      allow(@file_finder).to receive(:resolve_mock).with( 'b/MockFoo.h', collection: @header_search, complain: :error ).and_return( ['inc/b/foo.h', ''] )
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return( 'unused' )

      @planner.stage_determine_files( @state )

      expect(@testable.mocks.keys).to contain_exactly( :'a/MockFoo', :'b/MockFoo' )
      expect(@testable.mocks.values.map( &:source )).to contain_exactly( 'inc/a/foo.h', 'inc/b/foo.h' )
    end

    # CMock includes a mock's header by the folder the test named the mock by, which a search
    # path listing the header's own directory doesn't join
    it "records the text the search paths reach a mock's header by where CMock's own reaches nothing" do
      search = HeaderSearch.new( ['src/drivers'], ->(dir) { dir == 'src/drivers' ? ['src/drivers/foo.h'] : [] } )
      allow(@include_pathinator).to receive(:header_search).and_return( search )
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [MockInclude.new( 'drivers/MockFoo.h' )] )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( false )
      allow(@configurator).to receive(:get_cmock_config).and_return( {} )
      allow(@file_finder).to receive(:resolve_mock).with( 'drivers/MockFoo.h', collection: search, complain: :error ).and_return( ['src/drivers/foo.h', ''] )
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return( 'unused' )
      allow(@file_path_utils).to receive(:form_mock_output_path) { |root, subdir| subdir.to_s.empty? ? root : File.join( root, subdir ) }

      @planner.stage_determine_files( @state )

      expect(@testable.mocks.values.map( &:header_include )).to eq( ['foo.h'] )
    end

    # Nothing in the loop over a test's mocks changes its search paths, so one search serves
    # every mock and the #include validation after them
    it "builds one header search for all of a test's real mocks and its #include validation" do
      mocks = %w[MockFoo.h MockBar.h MockBaz.h].map { |name| MockInclude.new( name ) }
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list).with( 'test/TestFoo.c' ).and_return( mocks )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( false )
      allow(@file_finder).to receive(:resolve_mock) { |mock, **| ["src/#{mock.delete_prefix( 'Mock' )}", ''] }
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return( 'unused' )
      allow(@file_path_utils).to receive(:form_mock_output_path) { |root, subdir| subdir.to_s.empty? ? root : File.join( root, subdir ) }
      @testable.search_paths      = ['build/test/mocks/a_test', 'src']
      @testable.mock_search_paths = ['build/test/mocks/a_test']

      collections = 0
      allow(@include_pathinator).to receive(:header_search) { collections += 1; @header_search }

      @planner.stage_determine_files( @state )

      expect(@testable.mocks.length).to eq( 3 )
      expect(collections).to eq( 1 )
    end

    # A reconciled mock keeps the #include the test wrote, which the compiler joins with each
    # search path in order
    it "resolves a mock through the test's header search when test files are preprocessed" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      allow(@configurator).to receive(:project_use_test_preprocessor_mocks).and_return( false )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list).with( 'test/TestFoo.c' ).and_return( [MockInclude.new( 'hal/MockFoo.h' )] )
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return( 'unused' )
      allow(@file_path_utils).to receive(:form_mock_output_path) { |root, subdir| subdir.to_s.empty? ? root : File.join( root, subdir ) }

      expect(@file_finder).to receive(:resolve_mock).with( 'hal/MockFoo.h', collection: @header_search, complain: :error ).and_return( ['inc/hal/foo.h', 'hal'] )

      @planner.stage_determine_files( @state )
    end

    context "with a Partial mocked header" do
      before(:each) do
        mock = MockInclude.new( 'Mockceedling_partial_foo_interface.h' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
        allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
        allow(@file_path_utils).to receive(:form_partial_header_filepath)
          .with( 'a_test', 'ceedling_partial_foo_interface.h' )
          .and_return( 'build/test/partials/a_test/ceedling_partial_foo_interface.h' )
      end

      it "stays flat when its generated #include names no directory" do
        expect(@file_finder).to_not receive(:resolve_mock)

        @planner.stage_determine_files( @state )

        expect(@testable.mocks[:Mockceedling_partial_foo_interface]).to eq(
          TestInvokerTypes::MockDetails.new(
            name:     'Mockceedling_partial_foo_interface',
            filepath: 'build/test/partials/a_test/ceedling_partial_foo_interface.h',
            path:     '',
            source:   'build/test/partials/a_test/ceedling_partial_foo_interface.h',
            input:    'build/test/partials/a_test/ceedling_partial_foo_interface.h',
            partial:  true,
            include_path: 'Mockceedling_partial_foo_interface.h'
          )
        )
      end
    end

    context "with a Partial mocked header named with a mock suffix" do
      it "generates the mock from the Partial's own interface header" do
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [MockInclude.new( 'Mockceedling_partial_foo_interface_sfx.h' )] )
        allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
        allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_sfx' )
        allow(@file_path_utils).to receive(:form_partial_header_filepath) { |test, name| File.join( 'build/test/partials', test, name ) }

        @planner.stage_determine_files( @state )

        expect(@testable.mocks[:Mockceedling_partial_foo_interface_sfx].input)
          .to eq( 'build/test/partials/a_test/ceedling_partial_foo_interface.h' )
      end
    end

    context "with a Partial mocked header named by directory" do
      before(:each) do
        mock = MockInclude.new( 'drivers/uart/Mockceedling_partial_config_interface.h' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
        allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
        allow(@file_path_utils).to receive(:form_partial_header_filepath)
          .with( 'a_test', 'drivers/uart/ceedling_partial_config_interface.h' )
          .and_return( 'build/test/partials/a_test/drivers/uart/ceedling_partial_config_interface.h' )
      end

      # The mock's own directory has to match the generated #include, since that is
      # what the compiler resolves. It is carried on MockDetails#path, which is where
      # mock generation reads it.
      it "carries the directory its generated #include names" do
        @planner.stage_determine_files( @state )

        details = @testable.mocks[:'drivers/uart/Mockceedling_partial_config_interface']

        expect( details ).to_not be_nil
        expect( details.path ).to eq( 'drivers/uart' )
        expect( details.filepath )
          .to eq( 'build/test/partials/a_test/drivers/uart/ceedling_partial_config_interface.h' )
      end
    end

    # Two modules sharing a basename are two modules, each needing its own mock. The
    # collection holding them is keyed per mock, so one cannot displace the other.
    context "with two Partial mocked headers sharing a basename" do
      before(:each) do
        mocks = [
          MockInclude.new( 'drivers/uart/Mockceedling_partial_config_interface.h' ),
          MockInclude.new( 'drivers/spi/Mockceedling_partial_config_interface.h' )
        ]
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( mocks )
        allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
        allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
        allow(@file_path_utils).to receive(:form_partial_header_filepath) do |test, filename|
          File.join( 'build/test/partials', test, filename )
        end
      end

      it "keeps both mocks, each carrying its own directory" do
        @planner.stage_determine_files( @state )

        expect( @testable.mocks.length ).to eq(2)
        expect( @testable.mocks.values.map(&:path).sort ).to eq(['drivers/spi', 'drivers/uart'])
      end

      # The filename each mock is written under is still the bare one, since its own
      # directory is carried separately and joined at generation.
      it "leaves each mock's own filename bare" do
        @planner.stage_determine_files( @state )

        expect( @testable.mocks.values.map(&:name).uniq )
          .to eq(['Mockceedling_partial_config_interface'])
      end
    end
  end

  describe "#stage_flatten_partials_lists" do
    before(:each) do
      @state.partials_headers = []
      @state.partials_sources = []
    end

    it "adds a partials_headers entry only when the config's header has a resolved filepath" do
      header = Partials::ConfigFileInfo.new( filepath: 'src/Foo.h' )
      config = PartializerConfig::Config.new( module: 'Foo', header: header )
      @testable.partials.configs = { 'Foo' => config }

      @planner.stage_flatten_partials_lists( @state )

      expect(@state.partials_headers).to eq(
        [TestInvokerTypes::PartialWork.new( config: header, testable: @testable )]
      )
      expect(@state.partials_sources).to eq( [] )
    end

    it "adds a partials_sources entry only when the config's source has a resolved filepath" do
      source = Partials::ConfigFileInfo.new( filepath: 'src/Foo.c' )
      config = PartializerConfig::Config.new( module: 'Foo', source: source )
      @testable.partials.configs = { 'Foo' => config }

      @planner.stage_flatten_partials_lists( @state )

      expect(@state.partials_sources).to eq(
        [TestInvokerTypes::PartialWork.new( config: source, testable: @testable )]
      )
      expect(@state.partials_headers).to eq( [] )
    end

    it "adds neither when a config has no resolved header or source filepath yet" do
      config = PartializerConfig::Config.new( module: 'Foo' )
      @testable.partials.configs = { 'Foo' => config }

      @planner.stage_flatten_partials_lists( @state )

      expect(@state.partials_headers).to eq( [] )
      expect(@state.partials_sources).to eq( [] )
    end
  end

  describe "#stage_flatten_mocks_list" do
    before(:each) do
      @state.mocks_list = []
    end

    it "flattens this testable's mocks into one parallel-processing-friendly list" do
      @testable.mocks = {
        MockFoo: TestInvokerTypes::MockDetails.new(
          name: 'MockFoo', filepath: 'src/foo.h', path: '', source: 'src/foo.h', input: 'src/foo.h'
        )
      }

      @planner.stage_flatten_mocks_list( @state )

      expect(@state.mocks_list).to eq(
        [TestInvokerTypes::MockWork.new(
          name: :MockFoo, details: @testable.mocks[:MockFoo], testable: @testable, directives_only_filepath: nil
        )]
      )
    end

    it "flattens mocks across every testable into a single list" do
      other = TestInvokerTypes::Testable.new(
        name: 'b_test', filepath: 'test/TestBar.c',
        mocks: { MockBar: TestInvokerTypes::MockDetails.new( name: 'MockBar' ) }
      )
      @testable.mocks = { MockFoo: TestInvokerTypes::MockDetails.new( name: 'MockFoo' ) }
      @state.testables[:b_test] = other

      @planner.stage_flatten_mocks_list( @state )

      expect(@state.mocks_list.map { |m| m.name }).to contain_exactly( :MockFoo, :MockBar )
    end
  end

  describe "#stage_determine_artifacts" do
    before(:each) do
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_source_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@configurator).to receive(:project_use_mocks).and_return( false )
      allow(@configurator).to receive(:project_use_exceptions).and_return( false )
      allow(@configurator).to receive(:collection_all_support).and_return( [] )
      allow(@configurator).to receive(:cmock_unity_helper_path).and_return( [] )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )

      @testable.runner = TestInvokerTypes::RunnerInfo.new(
        output_filepath: 'build/test/runners/a_test/TestFoo_runner.c', input_filepath: 'test/TestFoo.c'
      )

      allow(@file_path_utils).to receive(:form_test_build_objects_filelist) do |_build_path, files|
        files.map { |f| f.ext( '.o' ) }
      end
      # One shared composition for where a mock's files sit.
      allow(@file_path_utils).to receive(:form_mock_output_path) do |root, subdir|
        subdir.nil? || subdir.empty? ? root : File.join( root, subdir )
      end
      # This test's own roots, the ones its generated sources mirror from
      allow(@file_path_utils).to receive(:generated_roots).with( @testable.name ) do
        [@testable.paths[:partials], @testable.paths[:mocks]].compact
      end
      allow(@file_path_utils).to receive(:form_test_executable_filepath).and_return( 'build/test/out/a_test/TestFoo.exe' )
      allow(@file_path_utils).to receive(:form_pass_results_filepath).and_return( 'build/test/results/a_test/TestFoo.pass' )
    end

    # A mock's own compiled file is the one generated below this test's mock root, in the
    # subdirectory mirroring whatever it mocks. Naming it by basename alone leaves two
    # same-named mocks in one test indistinguishable, and nothing to mirror its object
    # against.
    it "compiles each mock from its own generated path" do
      @testable.mocks = {
        :'drivers/uart/Mockconfig' => TestInvokerTypes::MockDetails.new(
          name: 'Mockconfig', path: 'drivers/uart', partial: false
        ),
        :'drivers/spi/Mockconfig' => TestInvokerTypes::MockDetails.new(
          name: 'Mockconfig', path: 'drivers/spi', partial: false
        )
      }

      captured = nil
      allow(@file_path_utils).to receive(:form_test_build_objects_filelist) do |_path, files, **_kw|
        captured ||= files
        []
      end

      @planner.stage_determine_artifacts( @state )

      expect( captured ).to include('build/test/mocks/a_test/drivers/uart/Mockconfig.c')
      expect( captured ).to include('build/test/mocks/a_test/drivers/spi/Mockconfig.c')
    end

    it "compiles a mock whose #include folder climbs from where it is written, below the mock root" do
      allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( true )
      @testable.mocks = {
        :'x/Mockconfig' => TestInvokerTypes::MockDetails.new( name: 'Mockconfig', path: 'x', partial: false, include_path: '../x/Mockconfig.h' )
      }

      captured = nil
      allow(@file_path_utils).to receive(:form_test_build_objects_filelist) do |_path, files, **_kw|
        captured ||= files
        []
      end

      @planner.stage_determine_artifacts( @state )

      expect( captured ).to include('build/test/mocks/a_test/_up_/x/Mockconfig.c')
    end

    # A mock and a generated Partial both sit below their own generated root rather than a
    # configured source root, so nothing in the standard roots mirrors them. Without those
    # roots, two same-named mocks or modules collapse onto one object filename.
    it "mirrors objects against this test's own generated roots as well" do
      expect(@file_path_utils).to receive(:form_test_build_objects_filelist)
        .with( anything, anything, extra_roots: ['build/test/partials/a_test', 'build/test/mocks/a_test'] )
        .at_least(:once)
        .and_return( [] )

      @planner.stage_determine_artifacts( @state )
    end

    it "resolves this test's sources, framework files, executable, and results paths" do
      @planner.stage_determine_artifacts( @state )

      expect(@testable.sources).to eq( [] )
      expect(@testable.frameworks).to eq( [File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )] )
      expect(@testable.executable).to eq( 'build/test/out/a_test/TestFoo.exe' )
      expect(@testable.results_pass).to eq( 'build/test/results/a_test/TestFoo.pass' )
    end

    it "includes the runner's own generated source among the compiled objects" do
      @planner.stage_determine_artifacts( @state )

      expect(@testable.objects).to include( 'build/test/runners/a_test/TestFoo_runner.o' )
    end

    # A Partial's original is compiled only for a build that asks, such as gcov's. Its source
    # stays a source either way, since coverage reports and untested-source scans read it.
    context "with a Partial whose original source is among the sources" do
      before(:each) do
        @testable.partials.configs = { 'Foo' => double( "Config", source: Partials::ConfigFileInfo.new( filepath: 'src/Foo.c' ) ) }
        @testable.partials.tests   = ['Foo']
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'Foo', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/Foo.c' )
      end

      it "leaves the original out of the compile list and the objects when the build doesn't ask for originals" do
        captured = nil
        allow(@file_path_utils).to receive(:form_test_build_objects_filelist) do |_path, files, **_kw|
          captured ||= files
          files.map { |f| f.ext( '.o' ) }
        end

        @planner.stage_determine_artifacts( @state )

        expect( captured ).to_not include( 'src/Foo.c' )
        expect( @testable.objects ).to_not include( 'src/Foo.o' )
      end

      it "keeps the original among the testable's sources when the build doesn't ask for originals" do
        @planner.stage_determine_artifacts( @state )

        expect( @testable.sources ).to eq( ['src/Foo.c'] )
      end

      it "compiles the original when the build asks for originals" do
        @state.options = [:partial_originals]
        captured = nil
        allow(@file_path_utils).to receive(:form_test_build_objects_filelist) do |_path, files, **_kw|
          captured ||= files
          files.map { |f| f.ext( '.o' ) }
        end

        @planner.stage_determine_artifacts( @state )

        expect( captured ).to include( 'src/Foo.c' )
        expect( @testable.objects ).to include( 'src/Foo.o' )
      end

      it "keeps the original among the testable's sources when the build asks for originals" do
        @state.options = [:partial_originals]

        @planner.stage_determine_artifacts( @state )

        expect( @testable.sources ).to eq( ['src/Foo.c'] )
      end

      # Bullseye passes its options as a Hash, and Hash#include? looks at its keys
      it "reads the option from a Hash of options by its key" do
        @state.options = { partial_originals: true }

        @planner.stage_determine_artifacts( @state )

        expect( @testable.objects ).to include( 'src/Foo.o' )
      end

      # Stage 16 leaves these out of the link. An object's path doesn't always mirror its
      # source's, since a long source root is shortened in the build tree.
      it "records the original's object, formed as every object is, whether or not the build compiles it" do
        allow(@file_path_utils).to receive(:form_test_build_objects_filelist) { |_path, files, **_kw| files.map { |f| f.ext( '.o' ) } }

        [[], [:partial_originals]].each do |options|
          @state.options = options

          @planner.stage_determine_artifacts( @state )

          expect( @testable.original_objects ).to eq( ['src/Foo.o'] )
        end
      end

      it "still compiles the test's other sources and generated files without the original" do
        @planner.stage_determine_artifacts( @state )

        expect( @testable.objects ).to include( 'test/TestFoo.o', 'build/test/runners/a_test/TestFoo_runner.o' )
      end
    end

    context "with a mocked header whose real source would otherwise also be compiled" do
      before(:each) do
        mock = MockInclude.new( 'MockFoo.h' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@test_context_extractor).to receive(:lookup_build_directive_sources_list)
          .with( 'test/TestFoo.c' ).and_return( ['Foo'] )
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'Foo', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/Foo.c' )
        @testable.mocks = { MockFoo: TestInvokerTypes::MockDetails.new( name: 'MockFoo' ) }
      end

      it "compiles the mock's generated core source instead of the real header's own source file" do
        @planner.stage_determine_artifacts( @state )

        expect(@testable.core).to include( 'build/test/mocks/a_test/MockFoo.c' )
        expect(@testable.core).to_not include( 'src/Foo.c' )
      end
    end

    # A mock of foox.hpp stands in for that header only, so foox.c still builds for foox.h
    context "with a mocked header whose stem a real, unmocked header of the test shares" do
      before(:each) do
        mock = MockInclude.new( 'Mockfoox.hpp' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [UserInclude.new( 'drivers/foox.h' ), mock] )
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'drivers/foox.h', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/foox.c' )
        @testable.mocks = { Mockfoox: TestInvokerTypes::MockDetails.new( name: 'Mockfoox' ) }
      end

      it "compiles the real header's source beside the mock" do
        @planner.stage_determine_artifacts( @state )

        expect(@testable.core).to include( 'src/foox.c', 'build/test/mocks/a_test/Mockfoox.c' )
      end
    end

    # A mock of foox.h stands in for the header foox.c implements, whatever else the test includes
    context "with a mocked .h header whose stem a real header with another extension shares" do
      before(:each) do
        mock = MockInclude.new( 'Mockfoox.h' )
        allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [mock] )
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [UserInclude.new( 'drivers/foox.hpp' ), mock] )
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'drivers/foox.hpp', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/foox.c' )
        @testable.mocks = { Mockfoox: TestInvokerTypes::MockDetails.new( name: 'Mockfoox' ) }
      end

      it "leaves that source out of the link" do
        @planner.stage_determine_artifacts( @state )

        expect(@testable.core).to eq( ['build/test/mocks/a_test/Mockfoox.c'] )
      end
    end

    context "when a build-directive source is also a shallow-included source" do
      before(:each) do
        allow(@test_source_file_directive_resolver).to receive(:resolve)
          .with( 'test/TestFoo.c', :test ).and_return( [['src/Foo.c'], {}] )
        allow(@test_context_extractor).to receive(:lookup_source_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [UserInclude.new( 'src/Foo.c' )] )
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'src/Foo.c', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/Foo.c' )
      end

      it "resolves it as a source to compile but excludes its object from what gets linked" do
        @planner.stage_determine_artifacts( @state )

        expect(@testable.sources).to include( 'src/Foo.c' )
        expect(@testable.objects).to_not include( 'src/Foo.o' )
      end
    end

    # A test #includes a source by the name its own #include spells, and that source's object
    # sits at the source's path, not the #include's
    context "when a test #includes a source by its name alone" do
      before(:each) do
        allow(@test_source_file_directive_resolver).to receive(:resolve)
          .with( 'test/TestFoo.c', :test ).and_return( [['src/Foo.c'], {}] )
        allow(@test_context_extractor).to receive(:lookup_source_includes_list)
          .with( 'test/TestFoo.c' ).and_return( [UserInclude.new( 'Foo.c' )] )
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'Foo.c', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/Foo.c' )
      end

      it "excludes the object of the source it names from what gets linked" do
        @planner.stage_determine_artifacts( @state )

        expect(@testable.objects).to_not include( 'src/Foo.o' )
      end
    end
  end

  describe "#stage_flatten_objects_list" do
    it "flattens every testable's objects into one parallel-processing-friendly list" do
      @testable.objects = ['build/test/out/a_test/TestFoo.o', 'build/test/out/a_test/Foo.o']
      other = TestInvokerTypes::Testable.new(
        name: 'b_test', filepath: 'test/TestBar.c', objects: ['build/test/out/b_test/TestBar.o']
      )
      @state.testables[:b_test] = other

      @planner.stage_flatten_objects_list( @state )

      expect(@state.objects_list).to contain_exactly(
        TestInvokerTypes::ObjectWork.new( test: 'a_test', obj: 'build/test/out/a_test/TestFoo.o' ),
        TestInvokerTypes::ObjectWork.new( test: 'a_test', obj: 'build/test/out/a_test/Foo.o' ),
        TestInvokerTypes::ObjectWork.new( test: 'b_test', obj: 'build/test/out/b_test/TestBar.o' )
      )
    end
  end

  describe "#mock_partial?" do
    before(:each) do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
    end

    it "is true for a mock whose filename carries the Partial prefix after the mock prefix" do
      mock = MockInclude.new( 'Mockceedling_partial_foo_interface.h' )
      expect(@planner.mock_partial?( mock )).to be true
    end

    it "is false for an ordinary mock" do
      mock = MockInclude.new( 'MockFoo.h' )
      expect(@planner.mock_partial?( mock )).to be false
    end

    it "is true only for a name with both the mock prefix and suffix" do
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_sfx' )

      expect(@planner.mock_partial?( MockInclude.new( 'Mockceedling_partial_foo_interface_sfx.h' ) )).to be true
      expect(@planner.mock_partial?( MockInclude.new( 'Mockceedling_partial_foo_interface.h' ) )).to be false
    end
  end

  describe "#validate_header_includes" do
    it "skips system headers" do
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [SystemInclude.new('stdio.h')] )
      expect(@file_finder).to_not receive(:find_header_file)

      @planner.validate_header_includes( test_filepath: 'test/TestFoo.c', testable: @testable )
    end

    it "skips Unity's own header" do
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('unity.h')] )
      expect(@file_finder).to_not receive(:find_header_file)

      @planner.validate_header_includes( test_filepath: 'test/TestFoo.c', testable: @testable )
    end

    it "skips Ceedling's own Partials support header" do
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('ceedling.h')] )
      expect(@file_finder).to_not receive(:find_header_file)

      @planner.validate_header_includes( test_filepath: 'test/TestFoo.c', testable: @testable )
    end

    it "skips a Partial's own generated header" do
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('ceedling_partial_foo_interface.h')] )
      expect(@file_finder).to_not receive(:find_header_file)

      @planner.validate_header_includes( test_filepath: 'test/TestFoo.c', testable: @testable )
    end

    it "resolves an ordinary header through this test's own header search, hard-erroring only on no match" do
      allow(@test_context_extractor).to receive(:lookup_nonmock_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('drivers/foo.h')] )
      @testable.search_paths = ['inc', 'src']
      allow(@include_pathinator).to receive(:header_search).with( ['inc', 'src'], refusals: {} ).and_return( @header_search )

      expect(@file_finder).to receive(:find_header_file).with( 'drivers/foo.h', :error, collection: @header_search )

      @planner.validate_header_includes( test_filepath: 'test/TestFoo.c', testable: @testable )
    end
  end

  # A mock of a .h header stands in for its same-named source. A mock of a header with another
  # extension leaves that source in place.
  describe "#remove_mock_original_headers" do
    before(:each) do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
    end

    it "removes a source file whose corresponding header is mocked" do
      filelist = ['src/Foo.c', 'src/Bar.c']

      @planner.remove_mock_original_headers( filelist, ['MockFoo.h'] )

      expect(filelist).to eq( ['src/Bar.c'] )
    end

    it "removes a source file named with dots whose header is mocked" do
      filelist = ['src/Sensor.44.c', 'src/Sensor.c']

      @planner.remove_mock_original_headers( filelist, ['MockSensor.44.h'] )

      expect(filelist).to eq( ['src/Sensor.c'] )
    end

    it "keeps a source file whose stem a mock of a header with another extension shares" do
      filelist = ['src/foox.c', 'src/Bar.c']

      @planner.remove_mock_original_headers( filelist, ['Mockfoox.hpp'] )

      expect(filelist).to eq( ['src/foox.c', 'src/Bar.c'] )
    end

    it "removes a source file whose header's mock is named with a suffix" do
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_sfx' )
      filelist = ['src/Foo.c', 'src/Bar.c']

      @planner.remove_mock_original_headers( filelist, ['MockFoo_sfx.h'] )

      expect(filelist).to eq( ['src/Bar.c'] )
    end

    it "leaves the list untouched when none of its files correspond to a mocked header" do
      filelist = ['src/Bar.c']

      @planner.remove_mock_original_headers( filelist, ['MockFoo.h'] )

      expect(filelist).to eq( ['src/Bar.c'] )
    end
  end

  describe "#partials_source_object?" do
    let(:configs) { { 'Foo' => double( "Config" ) } }

    it "is true for an object whose basename matches a Partial module name" do
      expect( @planner.partials_source_object?( 'build/test/out/a_test/Foo.o', configs ) ).to be( true )
    end

    it "is false when nothing matches a Partial module name" do
      expect( @planner.partials_source_object?( 'build/test/out/a_test/Bar.o', configs ) ).to be( false )
    end

    # A Partialized module's own source is told from its object by nothing but the extension
    it "is true for the module's source as well as its object" do
      expect( @planner.partials_source_object?( 'src/Foo.c', configs ) ).to be( true )
    end

    it "is true for a source spelled in another letter case than its module" do
      expect( @planner.partials_source_object?( 'src/foo.c', configs ) ).to be( true )
    end

    it "is false for the module's generated Partial source" do
      expect( @planner.partials_source_object?( 'build/test/partials/a_test/ceedling_partial_Foo_impl.c', configs ) ).to be( false )
    end

    # An object's path mirrors its source's own directory, so a module named by directory
    # is matched by the end of that path.
    it "is true for the mirrored object of a module named by directory" do
      configs = { 'drivers/uart/config' => double( "Config" ) }

      expect( @planner.partials_source_object?( 'build/test/out/a_test/drivers/uart/config.o', configs ) ).to be( true )
      expect( @planner.partials_source_object?( 'build/test/out/a_test/a_test.o', configs ) ).to be( false )
    end

    # Matching on basename alone would take this one too, dropping a module the test
    # never Partialized and losing its functions from the link.
    it "is false for a same-named module's object in another directory" do
      configs = { 'drivers/uart/config' => double( "Config" ) }

      expect( @planner.partials_source_object?( 'build/test/out/a_test/drivers/spi/config.o', configs ) ).to be( false )
    end

    it "is true for a mirrored object of a module named without a directory" do
      configs = { 'config' => double( "Config" ) }

      expect( @planner.partials_source_object?( 'build/test/out/a_test/drivers/uart/config.o', configs ) ).to be( true )
    end

    it "is false when the test has no Partials" do
      expect( @planner.partials_source_object?( 'build/test/out/a_test/Foo.o', {} ) ).to be( false )
    end
  end

  describe "#collect_test_framework_sources" do
    before(:each) do
      allow(@configurator).to receive(:project_use_exceptions).and_return( false )
      allow(@configurator).to receive(:cmock_unity_helper_path).and_return( [] )
      allow(@configurator).to receive(:project_use_mocks).and_return( false )
    end

    it "always includes Unity's own source" do
      result = @planner.collect_test_framework_sources( false )

      expect(result).to eq( [File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )] )
    end

    it "includes CMock's own source only when the project uses mocks and this test has any" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )

      result = @planner.collect_test_framework_sources( true )

      expect(result).to include( File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE ) )
    end

    it "omits CMock's source when this test has no mocks even though the project supports them" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )

      result = @planner.collect_test_framework_sources( false )

      expect(result).to_not include( File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE ) )
    end

    it "includes CException's source when the project uses exceptions" do
      allow(@configurator).to receive(:project_use_exceptions).and_return( true )

      result = @planner.collect_test_framework_sources( false )

      expect(result).to include( File.join( PROJECT_BUILD_VENDOR_CEXCEPTION_PATH, CEXCEPTION_C_FILE ) )
    end

    it "includes an existing Unity helper source file" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:cmock_unity_helper_path).and_return( ['test/support/unity_helper'] )
      allow(@file_wrapper).to receive(:exist?).with( 'test/support/unity_helper.c' ).and_return( true )

      result = @planner.collect_test_framework_sources( true )

      expect(result).to include( 'test/support/unity_helper.c' )
    end

    it "omits a Unity helper source file that doesn't exist on disk" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:cmock_unity_helper_path).and_return( ['test/support/unity_helper'] )
      allow(@file_wrapper).to receive(:exist?).with( 'test/support/unity_helper.c' ).and_return( false )

      result = @planner.collect_test_framework_sources( true )

      expect(result).to_not include( 'test/support/unity_helper' )
    end
  end

  describe "#extract_sources" do
    before(:each) do
      allow(@configurator).to receive(:collection_all_support).and_return( [] )
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
    end

    it "includes the additive build-directive sources the resolver returns" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/Foo.c'], {}] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( ['src/Foo.c'] )
    end

    it "resolves each header #include's own source file, skipping Unity, mocks, and support headers" do
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return(
          [UserInclude.new('unity.h'), MockInclude.new('MockFoo.h'), UserInclude.new('drivers/bar.h')]
        )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'drivers/bar.h', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/drivers/bar.c' )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( ['src/drivers/bar.c'] )
    end

    it "resolves the source of a header named with the mock prefix but not the suffix, which is no mock" do
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_sfx' )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [MockInclude.new('MockFoo_sfx.h'), UserInclude.new('MockBar.h')] )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'MockBar.h', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/MockBar.c' )

      expect(@planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )).to eq( ['src/MockBar.c'] )
    end

    it "includes the original sources of testable Partials, but not those of mock Partials" do
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      @testable.partials.tests = ['Baz']
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'Baz', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/Baz.c' )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to include( 'src/Baz.c' )
    end

    context "with a testable Partial" do
      before(:each) do
        allow(@test_context_extractor).to receive(:lookup_all_header_includes_list).and_return( [] )
      end

      # The sources planned where the module resolved to `source`
      def planned(source)
        module_name = 'src/drivers/uart'
        @testable.partials.tests   = [module_name]
        @testable.partials.configs = {
          module_name => PartializerConfig::Config.new( module: module_name, source: Partials::ConfigFileInfo.new( filepath: source ) )
        }

        return @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )
      end

      # A lookup by name reports its choice among same-named files, which this build doesn't use
      it "takes the source its module resolved to, without a lookup by name" do
        expect(@file_finder).not_to receive(:find_build_input_file)
        expect(planned( 'src/drivers/uart.c' )).to eq( ['src/drivers/uart.c'] )
      end

      # Both build to one object, so only one can be listed
      it "keeps a file the test already lists at the same path with another extension" do
        allow(@test_source_file_directive_resolver).to receive(:resolve).and_return( [['./src/drivers/uart.s'], {}] )

        expect(planned( 'src/drivers/uart.c' )).to eq( ['./src/drivers/uart.s'] )
      end

      # An object's name carries no extension, so the object of `uart.c` can hold `uart.s` instead.
      # An entry that leaves `uart.s` out has to find it here.
      it "takes the file that compiles into the object of its module's source" do
        allow(@file_finder).to receive(:find_compiled_test_inputs)
          .with( 'src/drivers/uart.c' ).and_return( ['src/drivers/uart.s', 'src/drivers/uart.c'] )

        expect(planned( 'src/drivers/uart.c' )).to eq( ['src/drivers/uart.s'] )
      end

      it "takes no file of another directory for the object of its module's source" do
        allow(@file_finder).to receive(:find_compiled_test_inputs)
          .with( 'src/drivers/uart.c' ).and_return( ['lib/src/drivers/uart.s', 'src/drivers/uart.c'] )

        expect(planned( 'src/drivers/uart.c' )).to eq( ['src/drivers/uart.c'] )
      end

      it "looks up a module with a header alone by its name" do
        allow(@file_finder).to receive(:find_build_input_file)
          .with( filepath: 'src/drivers/uart', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'lib/drivers/uart.c' )

        expect(planned( nil )).to eq( ['lib/drivers/uart.c'] )
      end
    end

    # A Partial's own module name (e.g. 'Baz') carries no directory of its own for
    # FileFinder to infer a test identity from -- passing `test_name` explicitly here
    # is what scopes the lookup to this one testable's own Partials subdirectory.
    # Without it, two different tests each Partializing a module that happens to
    # produce the same generated basename would search every test's Partials
    # directory at once and raise an ambiguous-file collision, even though each
    # unambiguously belongs to its own test -- exactly the bug this call guards against.
    it "scopes a Partial's generated-source lookup to this testable's own name, not another test's" do
      other_testable = TestInvokerTypes::Testable.new(
        :name         => 'other_test',
        :filepath     => 'test/TestOther.c',
        :paths        => { :build => 'build/test/out/other_test', :results => 'build/test/results/other_test' },
        :mocks        => {},
        :search_paths => []
      )
      @testable.partials.tests = ['Baz']
      other_testable.partials.tests = ['Baz']

      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestOther.c' ).and_return( [] )
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestOther.c', :test ).and_return( [[], {}] )

      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'Baz', complain: :ignore, context: :test, test: 'a_test' )
        .and_return( 'build/test/partials/a_test/Baz.c' )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'Baz', complain: :ignore, context: :test, test: 'other_test' )
        .and_return( 'build/test/partials/other_test/Baz.c' )

      a_result     = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )
      other_result = @planner.extract_sources( :test, 'test/TestOther.c', other_testable.partials, other_testable.name )

      expect(a_result).to include( 'build/test/partials/a_test/Baz.c' )
      expect(other_result).to include( 'build/test/partials/other_test/Baz.c' )
    end

    it "skips the implicit header-driven resolution entirely when a TEST_SOURCE_FILE() entry already shares the header's own basename -- unconditionally, not only when the implicit resolution would otherwise be ambiguous -- and logs a NOTICE naming the override" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/beta/foo.c'], {}] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('foo.h')] )
      expect(@file_finder).to_not receive(:find_build_input_file)
        .with( filepath: 'foo.h', complain: :ignore, context: :test, test: 'a_test' )
      expect(@loginator).to receive(:log).with(
        "'src/beta/foo.c', which TEST_SOURCE_FILE() names in 'test/TestFoo.c', takes the place of the source that otherwise goes with 'foo.h'.",
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( ['src/beta/foo.c'] )
    end

    it "matches a TEST_SOURCE_FILE() entry to a header by basename stem alone, regardless of the directive's own real extension, and logs a NOTICE naming the override" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/beta/foo.cpp'], {}] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('foo.h')] )
      expect(@file_finder).to_not receive(:find_build_input_file)
        .with( filepath: 'foo.h', complain: :ignore, context: :test, test: 'a_test' )
      expect(@loginator).to receive(:log).with(
        a_string_matching(/src\/beta\/foo\.cpp/).and(a_string_matching(/foo\.h/)),
        Verbosity::COMPLAIN,
        LogLabels::NOTICE
      )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( ['src/beta/foo.cpp'] )
    end

    it "leaves the implicit header-driven resolution untouched, logging nothing, when a TEST_SOURCE_FILE() entry names an unrelated basename (the documented header-less use case)" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/calc.c'], {}] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('foo.h')] )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'foo.h', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/foo.c' )
      expect(@loginator).to_not receive(:log)

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to match_array( ['src/calc.c', 'src/foo.c'] )
    end

    it "removes a file added via the implicit header/source convention when the resolver names it subtractive" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [[], { 'src/foo.c' => '-:foo.c' }] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [UserInclude.new('foo.h')] )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'foo.h', complain: :ignore, context: :test, test: 'a_test' ).and_return( 'src/foo.c' )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( [] )
    end

    it "removes a file added by a separate positive TEST_SOURCE_FILE() entry, proving removal isn't scoped to the header-convention case" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/extra.c'], { 'src/extra.c' => '-:extra.c' }] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( [] )
    end

    it "changes nothing when a subtractive entry names a file never in the assembled source list" do
      allow(@test_source_file_directive_resolver).to receive(:resolve)
        .with( 'test/TestFoo.c', :test ).and_return( [['src/keep.c'], { 'src/gone.c' => '-:gone.c' }] )
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .with( 'test/TestFoo.c' ).and_return( [] )

      result = @planner.extract_sources( :test, 'test/TestFoo.c', @testable.partials, @testable.name )

      expect(result).to eq( ['src/keep.c'] )
    end
  end
end
