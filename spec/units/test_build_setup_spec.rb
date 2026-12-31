# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/test_invoker/test_build_setup'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/test_search_paths'
require 'ceedling/includes/header_search'
require 'ceedling/test_invoker/mock_locator'
require 'sequential_batchinator'

describe TestBuildSetup do
  before(:each) do
    @configurator            = double( "Configurator" )
    # Ceedling always defaults it, and the mock locator reads it
    allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( true )
    @loginator               = double( "Loginator" )
    @reportinator            = double( "Reportinator" )
    @batchinator             = double( "Batchinator" )
    @test_context_extractor  = double( "TestContextExtractor" )
    @include_pathinator      = double( "IncludePathinator" )
    @defineinator            = double( "Defineinator" )
    @flaginator              = double( "Flaginator" )
    @file_wrapper            = double( "FileWrapper" )
    @file_path_utils         = double( "FilePathUtils" )
    @file_finder             = double( "FileFinder" )
    @test_runner_manager     = double( "TestRunnerManager" )
    @dependinator            = double( "Dependinator" )

    allow(@batchinator).to receive(:exec) { |**options, &block| SequentialBatchinator.new.exec( **options, &block ) }

    allow(@reportinator).to receive(:generate_module_progress).and_return( '' )
    allow(@reportinator).to receive(:generate_progress).and_return( '' )
    allow(@reportinator).to receive(:generate_skip_summary).and_return( nil )
    allow(@loginator).to receive(:log)
    allow(@loginator).to receive(:log_list)

    allow(@configurator).to receive(:project_build_vendor_ceedling_path).and_return( 'build/vendor/ceedling' )
    allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
    allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
    allow(@configurator).to receive(:paths_test).and_return( [] )
    allow(@configurator).to receive(:test_build_preprocess_force_fallback).and_return( false )
    allow(@file_path_utils).to receive(:form_test_build_directives_cache_filepath).and_return( 'build/preprocess/build_directives/a_test/Foo.c.yml' )

    # Default: dependency tracker reports every target fresh (not stale). Tests below
    # override this per test case via a blanket `stale?` stub.
    allow(@dependinator).to receive(:register)
    allow(@dependinator).to receive(:stale?).and_return( false )
    allow(@dependinator).to receive(:mark_fresh)

    # Stage 2's Partials check reads the scanned #includes
    allow(@test_context_extractor).to receive(:lookup_all_header_includes_list).and_return( [] )

    # Harmless default -- individual examples needing a specific header search stub this
    # again with a narrower `.with(...)` match.
    @header_search = HeaderSearch.new( [], ->(_dir) { [] } )
    allow(@include_pathinator).to receive(:header_search).and_return( @header_search )

    # Search path defaults, so tests need not know every source a test's search paths
    # draw on
    allow(@include_pathinator).to receive(:lookup_test_directive_include_paths).and_return( [] )
    allow(@include_pathinator).to receive(:collect_test_include_paths).and_return( [] )
    allow(@configurator).to receive(:collection_paths_support).and_return( [] )
    allow(@configurator).to receive(:collection_paths_include).and_return( [] )
    allow(@configurator).to receive(:collection_paths_libraries).and_return( [] )
    allow(@configurator).to receive(:collection_paths_vendor).and_return( [] )
    allow(@configurator).to receive(:collection_paths_test_toolchain_include).and_return( [] )

    @test_source_file_directive_resolver = double( "TestSourceFileDirectiveResolver" )
    allow(@test_source_file_directive_resolver).to receive(:validate!)

    # Real, over the same doubles, so search path expectations read as paths
    @search_paths = TestSearchPaths.new(
      configurator: @configurator, include_pathinator: @include_pathinator, test_context_extractor: @test_context_extractor
    )
    @mock_locator = MockLocator.new(
      configurator: @configurator, include_pathinator: @include_pathinator, test_search_paths: @search_paths,
      file_finder: @file_finder, file_path_utils: @file_path_utils
    )

    @test_derived_search_paths = double( "TestDerivedSearchPaths" )
    allow(@test_derived_search_paths).to receive(:collect).and_return( [[], {}] )
    allow(@test_derived_search_paths).to receive(:forget_notices)

    @setup = described_class.new(
      {
        :configurator           => @configurator,
        :loginator              => @loginator,
        :reportinator           => @reportinator,
        :batchinator            => @batchinator,
        :test_context_extractor => @test_context_extractor,
        :include_pathinator     => @include_pathinator,
        :defineinator           => @defineinator,
        :flaginator             => @flaginator,
        :file_wrapper           => @file_wrapper,
        :file_path_utils        => @file_path_utils,
        :file_finder            => @file_finder,
        :test_runner_manager    => @test_runner_manager,
        :dependinator           => @dependinator,
        :test_search_paths      => @search_paths,
        :mock_locator           => @mock_locator,
        :test_derived_search_paths => @test_derived_search_paths,
        :test_source_file_directive_resolver => @test_source_file_directive_resolver
      }
    )

    @testable = TestInvokerTypes::Testable.new(
      :name               => 'a_test',
      :filepath           => 'test/TestFoo.c',
      :paths              => {},
      :preprocess         => { :includes => [], :directives_only => { :filepath => nil } },
      :preprocess_flags   => [],
      :preprocess_defines => [],
      :search_paths       => []
    )
    @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :context => :test, :options => [], :lock => Mutex.new )
  end

  context "#stage_prepare_build_paths" do
    before(:each) do
      allow(@file_path_utils).to receive(:form_test_build_path).and_return( 'build/test/out/a_test' )
      allow(@file_path_utils).to receive(:form_test_results_path).and_return( 'build/test/results/a_test' )
      allow(@file_path_utils).to receive(:form_test_dependencies_path).and_return( 'build/test/dependencies/a_test' )
      allow(@file_path_utils).to receive(:form_test_runners_path).and_return( 'build/test/runners/a_test' )
      allow(@file_path_utils).to receive(:form_test_mocks_path).and_return( 'build/test/mocks/a_test' )
      allow(@file_path_utils).to receive(:form_test_partials_path).and_return( 'build/test/partials/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_includes_path).and_return( 'build/test/preprocess/includes/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_files_path).and_return( 'build/test/preprocess/files/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_files_full_expansion_path).and_return( 'build/test/preprocess/full/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_files_directives_only_path).and_return( 'build/test/preprocess/directives/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_files_raw_directives_only_path).and_return( 'build/test/preprocess/raw/a_test' )
      allow(@file_path_utils).to receive(:form_test_preprocess_build_directives_path).and_return( 'build/test/preprocess/build_directives/a_test' )
      allow(@file_path_utils).to receive(:form_test_name) { |filepath| filepath.to_s.ext( '' ).sub( '../', '_up_/' ) }
      allow(@file_wrapper).to receive(:mkdir)
      allow(@configurator).to receive(:collection_all_tests).and_return( ['test/TestFoo.c'] )
      allow(@configurator).to receive(:project_use_mocks).and_return( false )
      allow(@configurator).to receive(:project_use_partials).and_return( false )
      allow(@configurator).to receive(:project_use_test_preprocessor).and_return( :none )
    end

    def prepare_state(tests = ['test/TestFoo.c'])
      TestInvokerTypes::PipelineState.new(
        :tests => tests, :testables => {}, :context => :test, :options => [], :lock => Mutex.new
      )
    end

    it "populates the testables hash keyed by the test's own symbolized name" do
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      testable = state.testables[:"test/TestFoo"]
      expect(testable.filepath).to eq( 'test/TestFoo.c' )
      expect(testable.name).to eq( 'test/TestFoo' )
    end

    # GH #1364: same-named tests at a root and below it
    it "keeps same-named tests apart by their names" do
      tests = ['test/test_calc.c', 'test/unit/test_calc.c']
      allow(@configurator).to receive(:collection_all_tests).and_return( tests )
      state = prepare_state( tests )

      @setup.stage_prepare_build_paths( state )

      expect(state.testables.keys).to contain_exactly( :'test/test_calc', :'test/unit/test_calc' )
      expect(state.testables.values.map(&:filepath)).to contain_exactly( *tests )
    end

    # Two configured source extensions let one stem name two test files
    it "stops a build with two test files differing only in extension, naming both" do
      allow(@configurator).to receive(:collection_all_tests).and_return( ['test/test_a.c', 'test/test_a.cpp'] )

      expect { @setup.stage_prepare_build_paths( prepare_state( ['test/test_a.c'] ) ) }.to raise_error( CeedlingException ) { |error|
        expect(error.message).to include( 'test/test_a.c', 'test/test_a.cpp', '`test/test_a`' )
      }
    end

    context "when two tests map to one name" do
      before(:each) do
        allow(@configurator).to receive(:collection_all_tests).and_return( ['../x/test_a.c', '_up_/x/test_a.c', 'test/test_b.c'] )
      end

      it "stops before making any directory or testable, naming both files" do
        state = prepare_state( ['_up_/x/test_a.c'] )

        expect(@file_wrapper).to_not receive(:mkdir)
        expect { @setup.stage_prepare_build_paths( state ) }.to raise_error( CeedlingException ) { |error|
          expect(error.message).to include( '../x/test_a.c', '_up_/x/test_a.c', '`_up_/x/test_a`' )
        }
        expect(state.testables).to be_empty
      end

      it "lets a build go ahead when neither test is in it" do
        state = prepare_state( ['test/test_b.c'] )

        expect { @setup.stage_prepare_build_paths( state ) }.to_not raise_error
        expect(state.testables.keys).to eq( [:'test/test_b'] )
      end
    end

    it "always assembles the build, results, dependencies, and runners paths" do
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      paths = state.testables[:"test/TestFoo"].paths
      expect(paths[:build]).to eq( 'build/test/out/a_test' )
      expect(paths[:results]).to eq( 'build/test/results/a_test' )
      expect(paths[:dependencies]).to eq( 'build/test/dependencies/a_test' )
      expect(paths[:runners]).to eq( 'build/test/runners/a_test' )
      expect(paths[:preprocess_build_directives]).to eq( 'build/test/preprocess/build_directives/a_test' )
    end

    it "omits the mocks path when the project has mocking disabled" do
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      expect(state.testables[:"test/TestFoo"].paths).to_not have_key( :mocks )
    end

    it "assembles the mocks path when the project has mocking enabled" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      expect(state.testables[:"test/TestFoo"].paths[:mocks]).to eq( 'build/test/mocks/a_test' )
    end

    it "omits the partials path when the project has Partials disabled" do
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      expect(state.testables[:"test/TestFoo"].paths).to_not have_key( :partials )
    end

    it "assembles the partials path when the project has Partials enabled" do
      allow(@configurator).to receive(:project_use_partials).and_return( true )
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      expect(state.testables[:"test/TestFoo"].paths[:partials]).to eq( 'build/test/partials/a_test' )
    end

    it "omits the preprocessing paths and scratch state when preprocessing is off" do
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      testable = state.testables[:"test/TestFoo"]
      expect(testable.paths).to_not have_key( :preprocess_includes )
      expect(testable.preprocess).to_not have_key( :includes )
    end

    it "assembles the preprocessing paths and scratch state when preprocessing is on" do
      allow(@configurator).to receive(:project_use_test_preprocessor).and_return( :tests )
      state = prepare_state

      @setup.stage_prepare_build_paths( state )

      testable = state.testables[:"test/TestFoo"]
      expect(testable.paths[:preprocess_includes]).to eq( 'build/test/preprocess/includes/a_test' )
      expect(testable.paths[:preprocess_files]).to eq( 'build/test/preprocess/files/a_test' )
      expect(testable.paths[:preprocess_files_full_expansion]).to eq( 'build/test/preprocess/full/a_test' )
      expect(testable.paths[:preprocess_files_directives_only]).to eq( 'build/test/preprocess/directives/a_test' )
      expect(testable.paths[:preprocess_files_raw_directives_only]).to eq( 'build/test/preprocess/raw/a_test' )
      expect(testable.preprocess[:includes]).to eq( [] )
      expect(testable.preprocess[:directives_only]).to eq( { filepath: nil } )
      expect(testable.preprocess[:fallback_expansion]).to eq( { filepath: nil } )
    end

    it "creates every assembled build path on disk" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:project_use_partials).and_return( true )
      allow(@configurator).to receive(:project_use_test_preprocessor).and_return( :tests )
      state = prepare_state

      expect(@file_wrapper).to receive(:mkdir).exactly(12).times

      @setup.stage_prepare_build_paths( state )
    end
  end

  context "#stage_collect_test_context" do
    before(:each) do
      allow(@test_context_extractor).to receive(:collect_simple_context_from_file)
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list).and_return( [] )
      allow(@test_context_extractor).to receive(:lookup_partials_config).and_return( {} )
      allow(@test_context_extractor).to receive(:store_build_directives_cache)
      allow(@test_context_extractor).to receive(:load_build_directives_cache)
      allow(@include_pathinator).to receive(:validate_test_build_directive_paths)
      allow(@include_pathinator).to receive(:validate_header_files_collection).and_return( [] )
      allow(@include_pathinator).to receive(:augment_environment_header_files)
      allow(@configurator).to receive(:project_use_mocks).and_return( false )
      allow(@configurator).to receive(:project_use_partials).and_return( false )
    end

    context "when preprocessing is enabled" do
      before(:each) do
        allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      end

      it "scans #includes, build directive include paths, and Partials configuration, then caches the build directives, when the cache is stale" do
        allow(@dependinator).to receive(:stale?).and_return( true )

        expect(@test_context_extractor).to receive(:collect_simple_context_from_file).with(
          'test/TestFoo.c', nil,
          TestContextExtractor::Context::INCLUDES,
          TestContextExtractor::Context::BUILD_DIRECTIVE_INCLUDE_PATHS,
          TestContextExtractor::Context::PARTIALS_CONFIGURATION
        )
        expect(@test_context_extractor).to receive(:store_build_directives_cache).with(
          filepath: 'test/TestFoo.c', cache_filepath: 'build/preprocess/build_directives/a_test/Foo.c.yml'
        )
        expect(@dependinator).to receive(:mark_fresh).with( 'build/preprocess/build_directives/a_test/Foo.c.yml' )
        expect(@test_context_extractor).to_not receive(:load_build_directives_cache)

        @setup.stage_collect_test_context( @state )
      end

      it "scans only #includes and Partials configuration, recalling build directives from cache, when the cache is fresh" do
        allow(@dependinator).to receive(:stale?).and_return( false )

        expect(@test_context_extractor).to receive(:collect_simple_context_from_file).with(
          'test/TestFoo.c', nil,
          TestContextExtractor::Context::INCLUDES,
          TestContextExtractor::Context::PARTIALS_CONFIGURATION
        )
        expect(@test_context_extractor).to receive(:load_build_directives_cache).with(
          filepath: 'test/TestFoo.c', cache_filepath: 'build/preprocess/build_directives/a_test/Foo.c.yml'
        )
        expect(@test_context_extractor).to_not receive(:store_build_directives_cache)
        expect(@dependinator).to_not receive(:mark_fresh)

        @setup.stage_collect_test_context( @state )
      end
    end

    context "when preprocessing is disabled" do
      before(:each) do
        allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
      end

      it "also scans build directive source files and test runner details, and caches build directives, when the cache is stale" do
        allow(@dependinator).to receive(:stale?).and_return( true )

        expect(@test_context_extractor).to receive(:collect_simple_context_from_file).with(
          'test/TestFoo.c', nil,
          TestContextExtractor::Context::INCLUDES,
          TestContextExtractor::Context::BUILD_DIRECTIVE_INCLUDE_PATHS,
          TestContextExtractor::Context::BUILD_DIRECTIVE_SOURCE_FILES,
          TestContextExtractor::Context::TEST_RUNNER_DETAILS
        )

        @setup.stage_collect_test_context( @state )
      end

      it "still scans test runner details when the build directives cache is fresh" do
        allow(@dependinator).to receive(:stale?).and_return( false )

        expect(@test_context_extractor).to receive(:collect_simple_context_from_file).with(
          'test/TestFoo.c', nil,
          TestContextExtractor::Context::INCLUDES,
          TestContextExtractor::Context::TEST_RUNNER_DETAILS
        )

        @setup.stage_collect_test_context( @state )
      end

      # Stage 11, which checks entries otherwise, does not run without test preprocessing
      it "checks each test's TEST_SOURCE_FILE() entries once, under its own name, scanned or cached" do
        expect(@test_source_file_directive_resolver).to receive(:validate!).with( test: 'a_test', test_filepath: 'test/TestFoo.c', context: :test ).twice

        [true, false].each do |stale|
          allow(@dependinator).to receive(:stale?).and_return( stale )
          @setup.stage_collect_test_context( @state )
        end
      end
    end

    # A mock's header found only through a derived directory needs that directory first
    it "derives a test's search paths before its mock search paths" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
      expect(@test_derived_search_paths).to receive(:collect).with( @testable ).ordered.and_return( [['src/path/to'], {}] )
      expect(@setup).to receive(:collect_mock_search_paths).with( @testable ).ordered do |testable|
        expect(testable.derived_search_paths).to eq( ['src/path/to'] )
        []
      end

      @setup.stage_collect_test_context( @state )
    end

    # One header's mock named two ways would become two mocks that can't both link
    it "keeps one mock per real header in a test's #includes before finding its mock search paths" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
      @testable.paths = { mocks: 'build/test/mocks/a_test' }
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .and_return( [UserInclude.new('unity.h'), MockInclude.new('MockTask.h'), MockInclude.new('drivers/MockTask.h')] )
      allow(@test_context_extractor).to receive(:lookup_source_includes_list).and_return( [UserInclude.new('foo.c')] )
      allow(@file_finder).to receive(:resolve_mock).and_return( ['src/drivers/task.h', 'drivers'] )

      expect(@test_context_extractor).to receive(:ingest_includes).ordered do |filepath, includes|
        expect(filepath).to eq( 'test/TestFoo.c' )
        expect(includes.map(&:filepath)).to eq( ['unity.h', 'drivers/MockTask.h', 'foo.c'] )
      end
      expect(@setup).to receive(:collect_mock_search_paths).with( @testable ).ordered.and_return( [] )

      @setup.stage_collect_test_context( @state )
    end

    it "leaves a test's #includes as they are when each mock names a header of its own" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
      @testable.paths = { mocks: 'build/test/mocks/a_test' }
      allow(@test_context_extractor).to receive(:lookup_all_header_includes_list)
        .and_return( [MockInclude.new('MockTask.h'), MockInclude.new('other/MockTask.h')] )
      allow(@file_finder).to receive(:resolve_mock) { |query, **| query == 'MockTask.h' ? ['rtos/include/task.h', 'include'] : ['rtos/other/task.h', 'other'] }
      allow(@setup).to receive(:collect_mock_search_paths).and_return( [] )

      expect(@test_context_extractor).to_not receive(:ingest_includes)

      @setup.stage_collect_test_context( @state )
    end

    # A header lookup that fails later explains itself with the refusal
    it "keeps a test's search path refusals for its header lookups" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
      allow(@test_derived_search_paths).to receive(:collect).with( @testable ).and_return( [[], { 'socket.h' => 'why' }] )
      expect(@setup).to receive(:collect_mock_search_paths).with( @testable ) do |testable|
        expect(testable.search_path_refusals).to eq( 'socket.h' => 'why' )
        []
      end

      @setup.stage_collect_test_context( @state )
    end

    # Only a scan without test preprocessing caches TEST_SOURCE_FILE() entries, so switching
    # modes must rescan rather than recall a cache missing them

    it "caches build directives against the test preprocessing mode that scanned them" do
      [true, false].each do |preprocessing|
        allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( preprocessing )
        expect(@dependinator).to receive(:register).with(
          'build/preprocess/build_directives/a_test/Foo.c.yml', files: ['test/TestFoo.c'], meta: { source_files_scanned: !preprocessing }
        )

        @setup.stage_collect_test_context( @state )
      end
    end

    it "leaves TEST_SOURCE_FILE() entries to stage 11 when test preprocessing is on" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      allow(@dependinator).to receive(:stale?).and_return( true )

      expect(@test_source_file_directive_resolver).to_not receive(:validate!)

      @setup.stage_collect_test_context( @state )
    end

    it "logs one summary line stating how many test files' build directives were recalled from cache" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping build directive macro scanning for 1 test file (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping build directive macro scanning for 1 test file (nothing changed)..." )
      @setup.stage_collect_test_context( @state )
    end

    it "logs no summary line when every test file's build directives needed scanning" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      allow(@dependinator).to receive(:stale?).and_return( true )

      expect(@loginator).to_not receive(:log).with( /Skipping build directive macro scanning/ )

      @setup.stage_collect_test_context( @state )
    end
  end

  describe "#collect_mock_search_paths" do
    before(:each) do
      @testable.paths[:mocks] = 'build/test/mocks/a_test'

      # collect_mock_search_paths rebuilds this test's own search_paths ordering directly
      # (testable.search_paths doesn't exist yet -- see the method's own comment), so it
      # needs the same collaborators #search_paths's own examples stub.
      allow(@include_pathinator).to receive(:lookup_test_directive_include_paths).and_return( [] )
      allow(@include_pathinator).to receive(:collect_test_include_paths).and_return( [] )
      allow(@configurator).to receive(:collection_paths_support).and_return( [] )
      allow(@configurator).to receive(:collection_paths_include).and_return( [] )
      allow(@configurator).to receive(:collection_paths_libraries).and_return( [] )
      allow(@configurator).to receive(:collection_paths_vendor).and_return( [] )
      allow(@configurator).to receive(:collection_paths_test_toolchain_include).and_return( [] )
      # The same composition mock generation uses, so a search path cannot point somewhere
      # a mock is not written.
      allow(@file_path_utils).to receive(:form_mock_output_path) do |root, subdir|
        subdir.nil? || subdir.empty? ? root : File.join( root, subdir )
      end
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( false )
    end

    it "collects each non-Partial mocked header's own mirrored directory, deduplicated" do
      foo_mock = MockInclude.new('MockFoo.h')
      bar_mock = MockInclude.new('MockBar.h')
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [foo_mock, bar_mock] )
      allow(@file_finder).to receive(:resolve_mock).with('MockFoo.h', collection: @header_search, complain: :error).and_return( ['src/drivers/foo.h', 'drivers'] )
      allow(@file_finder).to receive(:resolve_mock).with('MockBar.h', collection: @header_search, complain: :error).and_return( ['src/drivers/bar.h', 'drivers'] )

      result = @setup.collect_mock_search_paths( @testable )

      expect(result).to eq(['build/test/mocks/a_test/drivers'])
    end

    it "resolves each mock's real header through this test's own TEST_INCLUDE_PATH()-then-configured-root ordering, without its generated directories" do
      allow(@include_pathinator).to receive(:lookup_test_directive_include_paths)
        .with('test/TestFoo.c').and_return( ['other_inc'] )
      allow(@configurator).to receive(:collection_paths_include).and_return( ['src'] )

      foo_mock = MockInclude.new('MockFoo.h')
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [foo_mock] )

      search = HeaderSearch.new( ['other_inc', 'src'], ->(_dir) { [] } )
      expect(@include_pathinator).to receive(:header_search).with( ['other_inc', 'src'], refusals: {} ).and_return( search )
      expect(@file_finder).to receive(:resolve_mock)
        .with('MockFoo.h', collection: search, complain: :error).and_return( ['other_inc/foo.h', ''] )

      @setup.collect_mock_search_paths( @testable )
    end

    it "uses the flat mock root itself for a header directly in a configured root" do
      foo_mock = MockInclude.new('MockFoo.h')
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [foo_mock] )
      allow(@file_finder).to receive(:resolve_mock).with('MockFoo.h', collection: @header_search, complain: :error).and_return( ['src/foo.h', ''] )

      result = @setup.collect_mock_search_paths( @testable )

      expect(result).to eq(['build/test/mocks/a_test'])
    end

    it "skips a Partial mock -- it has no real header to resolve against" do
      partial_mock = MockInclude.new('Mockceedling_partial_foo_interface.h')
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [partial_mock] )
      expect(@file_finder).to_not receive(:resolve_mock)

      result = @setup.collect_mock_search_paths( @testable )

      expect(result).to eq([])
    end

    # With test preprocessing on, stage 4 settles which mocks the build uses, so a mock
    # whose header is missing, or matches one only in letter case, may be one the
    # preprocessor discards
    it "skips a mock whose header is missing when test preprocessing is on, keeping the others" do
      allow(@configurator).to receive(:project_use_test_preprocessor_tests).and_return( true )
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [MockInclude.new('MockHw1.h'), MockInclude.new('MockFoo.h')] )
      allow(@file_finder).to receive(:resolve_mock).with('MockHw1.h', collection: @header_search, complain: :silent).and_return( [nil, nil] )
      allow(@file_finder).to receive(:resolve_mock).with('MockFoo.h', collection: @header_search, complain: :silent).and_return( ['src/drivers/foo.h', 'drivers'] )

      expect(@setup.collect_mock_search_paths( @testable )).to eq( ['build/test/mocks/a_test/drivers'] )
    end

    it "stops the build over a mock whose header is missing when test preprocessing is off" do
      allow(@test_context_extractor).to receive(:lookup_mock_header_includes_list)
        .with('test/TestFoo.c').and_return( [MockInclude.new('MockHw1.h')] )
      allow(@file_finder).to receive(:resolve_mock).with('MockHw1.h', collection: @header_search, complain: :error)
        .and_raise( CeedlingException.new( 'Found no file `Hw1.h` in search paths.' ) )

      expect { @setup.collect_mock_search_paths( @testable ) }.to raise_error( CeedlingException, /Hw1\.h/ )
    end

    it "returns nothing when the project has no mocks path at all (mocking disabled)" do
      @testable.paths.delete(:mocks)

      result = @setup.collect_mock_search_paths( @testable )

      expect(result).to eq([])
    end
  end

  describe "#validate_mocks_in_use" do
    it "does not raise when the project has mocking enabled" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )

      expect {
        @setup.validate_mocks_in_use( filename: 'TestFoo.c', mocks: [MockInclude.new('MockFoo.h')] )
      }.to_not raise_error
    end

    it "does not raise when mocking is disabled but the test #includes no mocks" do
      allow(@configurator).to receive(:project_use_mocks).and_return( false )

      expect {
        @setup.validate_mocks_in_use( filename: 'TestFoo.c', mocks: [] )
      }.to_not raise_error
    end

    it "raises naming the #included mocks when mocking is disabled but the test #includes one anyway" do
      allow(@configurator).to receive(:project_use_mocks).and_return( false )

      expect {
        @setup.validate_mocks_in_use( filename: 'TestFoo.c', mocks: [MockInclude.new('MockFoo.h')] )
      }.to raise_error( CeedlingException, /TestFoo\.c #includes MockFoo\.h/ )
    end

    it "raises naming every #included mock, bracketed, when more than one is present" do
      allow(@configurator).to receive(:project_use_mocks).and_return( false )
      mocks = [MockInclude.new('MockFoo.h'), MockInclude.new('MockBar.h')]

      expect {
        @setup.validate_mocks_in_use( filename: 'TestFoo.c', mocks: mocks )
      }.to raise_error( CeedlingException, /\[MockFoo\.h, MockBar\.h\]/ )
    end
  end

  describe "#validate_partials_in_use" do
    it "does not raise when the test uses no Partial features" do
      allow(@configurator).to receive(:project_use_partials).and_return( false )

      expect {
        @setup.validate_partials_in_use( filename: 'TestFoo.c', partials_in_use: false, includes: [] )
      }.to_not raise_error
    end

    it "raises when the test uses Partial features but the project has Partials disabled" do
      allow(@configurator).to receive(:project_use_partials).and_return( false )
      includes = [UserInclude.new(CEEDLING_HEADER_FILENAME)]

      expect {
        @setup.validate_partials_in_use( filename: 'TestFoo.c', partials_in_use: true, includes: includes )
      }.to raise_error( CeedlingException, /not configured for Partials/ )
    end

    it "raises when the test uses Partial features but never #includes ceedling.h" do
      allow(@configurator).to receive(:project_use_partials).and_return( true )

      expect {
        @setup.validate_partials_in_use( filename: 'TestFoo.c', partials_in_use: true, includes: [] )
      }.to raise_error( CeedlingException, /without #including #{CEEDLING_HEADER_FILENAME}/ )
    end

    it "does not raise when the test uses Partial features and #includes ceedling.h with Partials enabled" do
      allow(@configurator).to receive(:project_use_partials).and_return( true )
      includes = [UserInclude.new(CEEDLING_HEADER_FILENAME)]

      expect {
        @setup.validate_partials_in_use( filename: 'TestFoo.c', partials_in_use: true, includes: includes )
      }.to_not raise_error
    end
  end

  describe "#preprocess_defines" do
    it "passes test_defines through as both the absent-section default and the no-match fallback" do
      expect(@defineinator).to receive(:defines).with(
        subkey: PREPROCESS_SYM, filepath: 'test/TestFoo.c', default: ['TEST'], no_match_default: ['TEST']
      ).and_return( ['TEST'] )

      result = @setup.preprocess_defines( test_defines: ['TEST'], filepath: 'test/TestFoo.c' )

      expect( result ).to eq( ['TEST'] )
    end
  end

  describe "#preprocess_flags" do
    before(:each) do
      allow(@flaginator).to receive(:flags_defined?).and_return( true )
    end

    it "passes compile_flags through as both the absent-section default and the no-match fallback" do
      expect(@flaginator).to receive(:flag_down).with(
        context: :test, operation: OPERATION_PREPROCESS_SYM, filepath: 'test/TestFoo.c',
        default: ['-Wall'], no_match_default: ['-Wall']
      ).and_return( ['-Wall'] )

      result = @setup.preprocess_flags( context: :test, compile_flags: ['-Wall'], filepath: 'test/TestFoo.c' )

      expect( result ).to eq( ['-Wall'] )
    end
  end

  # A plugin build context without entries of its own takes those of :test
  describe "#context_defines" do
    it "resolves a context's own defines against the filepath" do
      allow(@defineinator).to receive(:defines_defined?).with( context: :gcov ).and_return( true )
      expect(@defineinator).to receive(:defines).with( subkey: :gcov, filepath: 'src/a.c' ).and_return( ['COVERAGE'] )

      expect( @setup.context_defines( context: :gcov, filepath: 'src/a.c' ) ).to eq( ['COVERAGE'] )
    end

    it "falls back to :test defines for a context without its own" do
      allow(@defineinator).to receive(:defines_defined?).with( context: :gcov ).and_return( false )
      expect(@defineinator).to receive(:defines).with( subkey: :test, filepath: 'src/a.c' ).and_return( ['TESTING'] )

      expect( @setup.context_defines( context: :gcov, filepath: 'src/a.c' ) ).to eq( ['TESTING'] )
    end
  end

  describe "#framework_defines" do
    before(:each) do
      allow(@defineinator).to receive(:defines).with( topkey: UNITY_SYM,      subkey: :defines ).and_return( ['UNITY_THING'] )
      allow(@defineinator).to receive(:defines).with( topkey: CMOCK_SYM,      subkey: :defines ).and_return( ['CMOCK_MOCK_PREFIX=Mock'] )
      allow(@defineinator).to receive(:defines).with( topkey: CEXCEPTION_SYM, subkey: :defines ).and_return( [] )
    end

    it "includes the Partials prefix symbol unconditionally, alongside the other framework defines, when Partials is enabled" do
      allow(@configurator).to receive(:project_use_partials).and_return( true )

      result = @setup.framework_defines()

      expect( result ).to include( "CEEDLING_PARTIALS_PREFIX=#{PARTIAL_FILENAME_PREFIX}" )
      expect( result ).to include( 'UNITY_THING', 'CMOCK_MOCK_PREFIX=Mock' )
    end

    it "omits the Partials prefix symbol when Partials is disabled" do
      allow(@configurator).to receive(:project_use_partials).and_return( false )

      result = @setup.framework_defines()

      expect( result ).to_not include( "CEEDLING_PARTIALS_PREFIX=#{PARTIAL_FILENAME_PREFIX}" )
    end
  end
end
