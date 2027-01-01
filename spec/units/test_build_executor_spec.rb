# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/filename_extension'
require 'rake'
require 'ceedling/test_invoker/test_build_executor'
require 'ceedling/test_invoker/compilation_retryinator'
require 'ceedling/test_invoker/mock_locator'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/partials/partials'
require 'ceedling/test_context_extractor'
require 'ceedling/quote_include_isolator'
require 'ceedling/test_invoker/test_substitutions'
require 'sequential_batchinator'

PROJECT_BUILD_VENDOR_UNITY_PATH = 'build/vendor/unity' unless defined?(PROJECT_BUILD_VENDOR_UNITY_PATH)
UNITY_C_FILE = 'unity.c' unless defined?(UNITY_C_FILE)

describe TestBuildExecutor do
  before(:each) do
    @configurator            = double( "Configurator" )
    @loginator                = double( "Loginator" )
    @reportinator               = double( "Reportinator" )
    @batchinator                  = double( "Batchinator" )
    @preprocessinator                = double( "Preprocessinator" )
    @generator                           = double( "Generator" )
    @test_context_extractor                 = double( "TestContextExtractor" )
    @plugin_manager                            = double( "PluginManager" )
    @file_path_utils                              = double( "FilePathUtils" )
    @file_finder                                     = double( "FileFinder" )
    @file_wrapper                                       = double( "FileWrapper" )
    @dependinator                                          = double( "Dependinator" )
    @test_source_file_directive_resolver                      = double( "TestSourceFileDirectiveResolver" )
    @gcc_dependency_parser                                        = double( "GccDependencyParser" )
    @quote_include_isolator                                       = double( "QuoteIncludeIsolator" )
    @build_step_doctor                                               = double( "BuildStepDoctor" )
    @library_resolver                                                = double( "LibraryResolver" )
    @test_search_paths                                               = double( "TestSearchPaths" )

    @tools_test_compiler                     = { name: 'fake compiler' }
    @tools_test_assembler                    = { name: 'fake assembler' }
    @tools_test_linker                       = { name: 'fake linker' }
    @tools_test_fixture                      = { name: 'fake fixture' }
    @tools_test_bare_includes_preprocessor   = { name: 'fake bare includes preprocessor' }
    @tools_test_file_directives_only_preprocessor = { name: 'fake directives-only preprocessor' }
    @tools_test_file_full_preprocessor       = { name: 'fake full preprocessor' }
    @tools_test_backtrace_gdb                = { name: 'fake gdb backtrace' }
    @tools_test_fixture_simple_backtrace     = { name: 'fake simple backtrace' }

    allow(@file_wrapper).to receive(:rm_f)
    allow(@configurator).to receive(:extension_assembly).and_return( FilenameExtension.new('.asm') )
    allow(@configurator).to receive(:extension_testfail).and_return( FilenameExtension.new('.fail') )
    allow(@configurator).to receive(:tools_test_compiler).and_return( @tools_test_compiler )
    allow(@configurator).to receive(:tools_test_assembler).and_return( @tools_test_assembler )
    allow(@configurator).to receive(:tools_test_linker).and_return( @tools_test_linker )
    allow(@configurator).to receive(:tools_test_fixture).and_return( @tools_test_fixture )
    allow(@configurator).to receive(:tools_test_bare_includes_preprocessor).and_return( @tools_test_bare_includes_preprocessor )
    allow(@configurator).to receive(:tools_test_file_directives_only_preprocessor).and_return( @tools_test_file_directives_only_preprocessor )
    allow(@configurator).to receive(:tools_test_file_full_preprocessor).and_return( @tools_test_file_full_preprocessor )
    # tools_test_backtrace_gdb is deliberately NOT stubbed here -- the real Configurator
    # only defines it at all when :use_backtrace is :gdb (see test_build_executor.rb's
    # own comment at its one call site), so leaving it unstubbed here means any example
    # that calls it without :gdb mode explicitly set up fails loudly, the same way the
    # real Configurator would raise NoMethodError.
    allow(@configurator).to receive(:tools_test_fixture_simple_backtrace).and_return( @tools_test_fixture_simple_backtrace )
    allow(@configurator).to receive(:project_config_hash).and_return( { project_use_backtrace: :simple } )
    allow(@configurator).to receive(:include_test_case).and_return( '' )
    allow(@configurator).to receive(:exclude_test_case).and_return( '' )
    allow(@configurator).to receive(:test_build_preprocess_force_fallback).and_return( false )
    allow(@configurator).to receive(:project_use_mocks).and_return( false )
    allow(@configurator).to receive(:project_use_exceptions).and_return( false )
    allow(@configurator).to receive(:collection_all_support).and_return( [] )
    allow(@configurator).to receive(:force_test_rerun).and_return( false )
    allow(@configurator).to receive(:unity_shuffle_tests).and_return( false )
    allow(@configurator).to receive(:project_build_vendor_ceedling_path).and_return( 'build/vendor/ceedling' )

    allow(@file_path_utils).to receive(:form_test_build_list_filepath).and_return( 'build/list' )
    allow(@file_path_utils).to receive(:form_test_dependencies_filepath).and_return( 'build/deps' )
    allow(@file_path_utils).to receive(:form_preprocessed_source_files_cache_filepath).and_return( 'build/preprocess/build_directives/a_test/TestFoo.c_source_files.yml' )

    allow(@file_wrapper).to receive(:mkdir)
    allow(@quote_include_isolator).to receive(:release)
    # The real literal scan over the doubled file layer, so each example's read stubs decide it
    real_isolator = QuoteIncludeIsolator.new( { :file_wrapper => @file_wrapper, :loginator => @loginator } )
    allow(@quote_include_isolator).to receive(:includes_by_name?) { |file, name| real_isolator.includes_by_name?( file, name ) }
    allow(@quote_include_isolator).to receive(:header_reach) { |**given, &differs| real_isolator.header_reach( **given, &differs ) }
    # A directory that can't be listed rules out no file, so the `exist?` stubs decide
    allow(@file_wrapper).to receive(:directory_entries).and_raise( Errno::EACCES )
    allow(@quote_include_isolator).to receive(:write_copies)
    allow(@quote_include_isolator).to receive(:place_of) { |path| real_isolator.place_of( path ) }
    allow(@file_wrapper).to receive(:stat).and_return( nil )
    allow(@file_wrapper).to receive(:directory?).and_return( false )
    # Each mocked header has an inline function that CMock's copy lacks
    allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( HeaderLookup::MockCopyTraits.new( true, true ) )
    allow(@quote_include_isolator).to receive(:quoted_includes) { |file| real_isolator.quoted_includes( file ) }
    allow(@quote_include_isolator).to receive(:unquoted_includes?) { |file| real_isolator.unquoted_includes?( file ) }
    allow(@quote_include_isolator).to receive(:copies_named).and_return( [] )
    allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( false )
    allow(@file_path_utils).to receive(:form_mock_output_path) { |root, subdir| File.join( root, subdir ) }
    allow(@file_wrapper).to receive(:read_binary) { |path| @file_wrapper.read( path ).b }
    allow(@build_step_doctor).to receive(:diagnose).and_return( [] )
    allow(@build_step_doctor).to receive(:attend) { |**, &step| step.call }

    allow(@reportinator).to receive(:generate_module_progress).and_return( '' )
    allow(@reportinator).to receive(:generate_progress).and_return( '' )
    allow(@reportinator).to receive(:generate_skip_summary).and_return( nil )
    allow(@loginator).to receive(:log)
    allow(@loginator).to receive(:log_list)
    allow(@test_context_extractor).to receive(:store_build_directives_cache)
    allow(@test_context_extractor).to receive(:load_build_directives_cache)

    # Default: no prior `.d` file on disk, and the tracker reports every target
    # stale -- i.e. every real build in this spec proceeds as an unconditional
    # fresh compile unless a test overrides `stale?` to exercise the skip path.
    # A prior run's .d file is looked for with exist? before a compile, and a freshly
    # written one with exist_with_retry? after it. The sibling-header check calls exist?.
    allow(@file_wrapper).to receive(:exist?).and_return( false )
    allow(@file_wrapper).to receive(:exist_with_retry?).and_return( false )
    # Default: no plugin implements the new pre-*-register hooks -- each is a
    # no-op that leaves the arg_hash it's handed untouched.
    allow(@plugin_manager).to receive(:pre_test_compile_register)
    allow(@plugin_manager).to receive(:pre_test_link_register)
    allow(@plugin_manager).to receive(:pre_test_fixture_register)

    allow(@dependinator).to receive(:register)
    allow(@dependinator).to receive(:register_gcc_deps_file)
    allow(@dependinator).to receive(:stale?).and_return( true )
    allow(@dependinator).to receive(:mark_fresh)
    allow(@dependinator).to receive(:invalidate)
    allow(@test_source_file_directive_resolver).to receive(:validate!)
    allow(@library_resolver).to receive(:link_files).and_return( [] )
    allow(@library_resolver).to receive(:search_path_arguments).and_return( [] )

    # The real one over the generator's double, so each example sees every compile it asks for
    @compilation_retryinator = CompilationRetryinator.new( generator: @generator )

    @executor = described_class.new(
      {
        :configurator            => @configurator,
        :loginator               => @loginator,
        :reportinator            => @reportinator,
        :batchinator             => @batchinator,
        :preprocessinator        => @preprocessinator,
        :generator               => @generator,
        :plugin_manager          => @plugin_manager,
        :file_path_utils         => @file_path_utils,
        :file_finder             => @file_finder,
        :file_wrapper            => @file_wrapper,
        :dependinator            => @dependinator,
        :gcc_dependency_parser   => @gcc_dependency_parser,
        :quote_include_isolator  => @quote_include_isolator,
        :compilation_retryinator => @compilation_retryinator,
        :test_substitutions      => TestSubstitutions.new( configurator: @configurator ),
        :build_step_doctor       => @build_step_doctor,
        :library_resolver        => @library_resolver,
        :test_search_paths       => @test_search_paths,
        :mock_locator            => MockLocator.new(
          configurator: @configurator, include_pathinator: double( 'include_pathinator' ), test_search_paths: double( 'test_search_paths' ),
          file_finder: @file_finder, file_path_utils: @file_path_utils
        )
      }
    )

    testable = TestInvokerTypes::Testable.new(
      :compile_defines  => [],
      :search_paths     => [],
      :compile_flags    => [],
      :assembler_flags  => []
    )

    @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => testable }, :lock => Mutex.new )
  end

  # An isolation staged into `dir`, as QuoteIncludeIsolator#isolate returns one
  def isolation_in(dir, *headers)
    QuoteIncludeIsolator::Isolation.new( dir, headers.to_h { |header| [header, "#{dir}/#{File.basename( header )}"] } )
  end

  # Stands in for the isolator's copies, each made in `dir`
  def allow_header_copies(dir)
    allow(@quote_include_isolator).to receive(:isolate_headers) { |headers:, **| isolation_in( dir, *headers ) }
  end

  # `@batchinator.exec` is a real collaborator only in production; here it's
  # stubbed to synchronously yield every `things` entry to the given block,
  # matching its real per-item iteration contract without pulling in Parallel.
  def stub_batchinator_exec
    allow(@batchinator).to receive(:exec) { |**options, &block| SequentialBatchinator.new.exec( **options, &block ) }
  end

  context "#compile_test_component" do
    it "compiles a C source file with the configured test compiler tool" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )

      expect(@generator).to receive(:generate_object_file_c) do |**args|
        expect( args[:tool] ).to eq( @tools_test_compiler )
      end
      expect(@generator).to_not receive(:generate_object_file_asm)

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    it "assembles an assembly source file with the configured test assembler tool when assembly support is enabled" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.asm' ).and_return( '.asm' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( true )

      expect(@generator).to receive(:generate_object_file_asm) do |**args|
        expect( args[:tool] ).to eq( @tools_test_assembler )
      end
      expect(@generator).to_not receive(:generate_object_file_c)

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.asm', :object => 'build/foo.o', :state => @state
      )
    end

    it "does not compile an assembly source file when assembly support is disabled" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.asm' ).and_return( '.asm' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )

      expect(@generator).to_not receive(:generate_object_file_c)
      expect(@generator).to_not receive(:generate_object_file_asm)

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.asm', :object => 'build/foo.o', :state => @state
      )
    end

    it "skips compiling and does not mark the object fresh when the dependency tracker reports it unchanged" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@generator).to_not receive(:generate_object_file_c)
      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    it "registers the object's source before checking staleness, and its freshly-written gcc deps file after a real compile" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
      allow(@file_wrapper).to receive(:exist?).with('build/deps').and_return( true )
      allow(@file_wrapper).to receive(:exist_with_retry?).with('build/deps').and_return( true )

      expect(@dependinator).to receive(:register).with( 'build/foo.o', files: ['src/foo.c'], meta: anything ).ordered
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/deps').ordered # pre-compile: prior .d file, if any
      expect(@dependinator).to receive(:stale?).with('build/foo.o').and_return(true).ordered
      expect(@generator).to receive(:generate_object_file_c).ordered
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/deps').ordered # post-compile: freshly-written .d file
      expect(@dependinator).to receive(:mark_fresh).with('build/foo.o').ordered

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    # A clean build has no .d file before a compile, and nothing has just written one,
    # so a single look settles it. Waiting out a transient miss there would cost every
    # object in a clean build the whole retry schedule.
    it "looks once for a prior .d file before compiling, without waiting for one" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@file_wrapper).to receive(:exist?).with('build/deps').and_return( false )
      expect(@file_wrapper).to_not receive(:exist_with_retry?)
      expect(@dependinator).to_not receive(:register_gcc_deps_file)

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    # The .d file a compile just wrote can briefly read as absent once the compiler exits.
    # exist_with_retry? waits that out, so its headers are registered this run rather than
    # on the next. Its retry mechanism is proven in file_wrapper_spec.rb.
    it "registers the .d file a compile just wrote through exist_with_retry?, though none was there before" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
      allow(@file_wrapper).to receive(:exist?).with('build/deps').and_return( false )
      allow(@file_wrapper).to receive(:exist_with_retry?).with('build/deps').and_return( true )

      expect(@generator).to receive(:generate_object_file_c)
      expect(@dependinator).to receive(:register_gcc_deps_file).with('build/deps').once

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    it "resolves the compile tool/flags/defines through pre_test_compile_register before registering staleness meta, and uses the resolved values for the real compile" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )

      swapped_tool = { name: 'fake gcov compiler' }
      allow(@plugin_manager).to receive(:pre_test_compile_register) do |arg_hash|
        arg_hash[:tool]    = swapped_tool
        arg_hash[:flags]   += ['-fcondition-coverage']
        arg_hash[:defines] += ['CODE_COVERAGE']
      end

      expect(@dependinator).to receive(:register).with(
        'build/foo.o',
        files: ['src/foo.c'],
        meta:  hash_including(
          tools:   [swapped_tool],
          flags:   array_including('-fcondition-coverage'),
          defines: array_including('CODE_COVERAGE')
        )
      )
      expect(@generator).to receive(:generate_object_file_c) do |**args|
        expect( args[:tool] ).to eq( swapped_tool )
        expect( args[:flags] ).to include('-fcondition-coverage')
        expect( args[:defines] ).to include('CODE_COVERAGE')
      end

      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )
    end

    # What each kind of source is built with: its generator call, operation, tool and flags
    {
      'src/foo.c'   => [:generate_object_file_c, OPERATION_COMPILE_SYM, 'fake compiler', ['-c']],
      'src/foo.asm' => [:generate_object_file_asm, OPERATION_ASSEMBLE_SYM, 'fake assembler', ['-s']]
    }.each do |source, (generate, operation, tool, flags)|
      context "handing on every argument for #{source}" do
        before(:each) do
          testable = @state.testables[:a_test]
          testable.compile_flags, testable.assembler_flags, testable.compile_defines, testable.search_paths = ['-c'], ['-s'], ['TEST'], ['src']
          allow(@configurator).to receive(:test_build_use_assembly).and_return( true )
          allow(@file_path_utils).to receive(:form_test_dependencies_filepath).with( 'build/out/foo.o', name: 'a_test', context: :gcov ).and_return( 'build/dependencies/foo.d' )
          allow(@file_path_utils).to receive(:form_test_build_list_filepath).with( 'build/out/foo.o' ).and_return( 'build/out/foo.lst' )
          allow(@generator).to receive( generate )
        end

        define_method(:build) do
          @executor.send( :compile_test_component, context: :gcov, test: 'a_test', source: source, object: 'build/out/foo.o', state: @state )
        end

        it "makes the directories, tells the plugins and the tracker, and builds the object" do
          args   = { tool: { name: tool }, flags: flags, defines: ['TEST'] }
          hooked = nil
          allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| hooked = arg_hash.dup }

          expect( build ).to be true
          expect( @file_wrapper ).to have_received( :mkdir ).with( 'build/out' )
          expect( @file_wrapper ).to have_received( :mkdir ).with( 'build/dependencies' )
          expect( hooked ).to eq( **args, context: :gcov, operation: operation, module_name: 'a_test', source: source, object: 'build/out/foo.o', partial_original: false )
          expect( @dependinator ).to have_received( :register ).with(
            'build/out/foo.o', files: [source], meta: hash_including( flags: flags, defines: ['TEST'], search_paths: ['src'], tools: [{ name: tool }] )
          )
          expect( @generator ).to have_received( generate ).with( hash_including(
            **args, module_name: 'a_test', context: :gcov, source: source, object: 'build/out/foo.o', search_paths: ['src'],
                    list: 'build/out/foo.lst', dependencies: 'build/dependencies/foo.d'
          ) )
          expect( @dependinator ).not_to have_received( :register_gcc_deps_file )
        end

        it "registers the .d file of the last compile, and of this one" do
          allow(@file_wrapper).to receive(:exist?).with( 'build/dependencies/foo.d' ).and_return( true )
          allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/dependencies/foo.d' ).and_return( true )
          build

          expect( @dependinator ).to have_received( :register_gcc_deps_file ).with( 'build/dependencies/foo.d' ).twice
        end

        it "says that it skips an object that is up to date, and makes no header copies for one that isn't the test's own" do
          allow(@dependinator).to receive(:stale?).and_return( false )
          allow(@file_wrapper).to receive(:exist_with_retry?).and_return( true )
          @state.testables[:a_test].filepath = 'test/a_test.c'
          expect(@executor).not_to receive(:stage_header_copies)

          expect( build ).to be false
          expect( @reportinator ).to have_received( :generate_module_progress ).with( operation: 'Skipping compilation for', module_name: 'a_test', filename: File.basename( source ) )
          expect( @generator ).not_to have_received( generate )
          expect( @dependinator ).not_to have_received( :mark_fresh )
        end
      end
    end

    it "answers that it compiled nothing for an assembly source when assembly support is disabled" do
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )

      expect( @executor.send( :compile_test_component, context: :test, test: :a_test, source: 'src/foo.asm', object: 'build/foo.o', state: @state ) ).to be false
      expect( @dependinator ).not_to have_received( :mark_fresh )
    end

    it "registers the dependency file of a source whose compile failed, since the compiler still wrote it" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
      allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( true )
      allow(@generator).to receive(:generate_object_file_c).and_raise( ShellException.new( shell_result: { output: 'error' }, name: 'compiler' ) )

      expect {
        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
        )
      }.to raise_error( ShellException )
      expect(@dependinator).to have_received(:register_gcc_deps_file).with( 'build/deps' )
    end

    # A plugin tells a Partial's original from every other source by this argument. The original
    # is compiled only so coverage can read it, and its object never links.
    context "marking a Partial's original source for the compile hook" do
      before(:each) do
        allow(@file_wrapper).to receive(:extname).and_return( '.c' )
        allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
        allow(@generator).to receive(:generate_object_file_c)
        allow(@file_wrapper).to receive(:rm_f)
        @state.testables[:a_test].partials.configs = { 'drivers/foo' => double( "Config" ) }
      end

      def compile(source, object)
        @executor.send(
          :compile_test_component,
          :context => :gcov, :test => :a_test, :source => source, :object => object, :state => @state
        )
      end

      it "passes partial_original: true for the original source of a Partial" do
        received = nil
        allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| received = arg_hash }

        compile( 'src/drivers/foo.c', 'build/gcov/out/a_test/drivers/foo.o' )

        expect( received ).to include( partial_original: true )
      end

      it "passes partial_original: false for the Partial's own generated source" do
        received = nil
        allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| received = arg_hash }

        compile( 'build/gcov/partials/a_test/ceedling_partial_foo.c', 'build/gcov/out/a_test/ceedling_partial_foo.o' )

        expect( received ).to include( partial_original: false )
      end

      it "passes partial_original: false for a same-named source in another directory" do
        received = nil
        allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| received = arg_hash }

        compile( 'src/other/foo.c', 'build/gcov/out/a_test/other/foo.o' )

        expect( received ).to include( partial_original: false )
      end

      it "passes partial_original: false when the test has no Partials" do
        @state.testables[:a_test].partials.configs = {}
        received = nil
        allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| received = arg_hash }

        compile( 'src/drivers/foo.c', 'build/gcov/out/a_test/drivers/foo.o' )

        expect( received ).to include( partial_original: false )
      end

      it "answers for an assembly source by the same test" do
        allow(@file_wrapper).to receive(:extname).and_return( '.asm' )
        allow(@configurator).to receive(:test_build_use_assembly).and_return( true )
        allow(@generator).to receive(:generate_object_file_asm)
        received = []
        allow(@plugin_manager).to receive(:pre_test_compile_register) { |arg_hash| received << arg_hash[:partial_original] }

        compile( 'src/drivers/foo.asm', 'build/gcov/out/a_test/drivers/foo.o' )
        compile( 'src/other/foo.asm', 'build/gcov/out/a_test/other/foo.o' )

        expect( received ).to eq( [true, false] )
      end
    end

    it "registers the configured compiler tool as meta for a C source, and the configured assembler tool for an assembly source" do
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.c' ).and_return( '.c' )
      allow(@file_wrapper).to receive(:extname).with( 'src/foo.asm' ).and_return( '.asm' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( true )
      allow(@generator).to receive(:generate_object_file_c)
      allow(@generator).to receive(:generate_object_file_asm)

      expect(@dependinator).to receive(:register).with( 'build/foo.o', files: ['src/foo.c'], meta: hash_including( tools: [@tools_test_compiler] ) )
      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.c', :object => 'build/foo.o', :state => @state
      )

      expect(@dependinator).to receive(:register).with( 'build/foo.o', files: ['src/foo.asm'], meta: hash_including( tools: [@tools_test_assembler] ) )
      @executor.send(
        :compile_test_component,
        :context => :test, :test => :a_test, :source => 'src/foo.asm', :object => 'build/foo.o', :state => @state
      )
    end

    # A source beside a header mocked under :treat_inlines :include would find the real
    # header first and run its inline bodies. It compiles from an isolated copy instead.
    context "a source sharing a directory with a header mocked with inline shadowing" do
      let(:isolation) do
        QuoteIncludeIsolator::Isolation.new( 'build/test/out/a_test/tmp1', { 'src/gpio.c' => 'build/test/out/a_test/tmp1/gpio.c' } )
      end

      before(:each) do
        allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )
        allow(@file_wrapper).to receive(:exist_with_retry?).and_return( false )

        @testable              = @state.testables[:a_test]
        @testable.filepath     = 'test/test_gpio.c'
        @testable.paths        = { :build => 'build/test/out/a_test' }
        @testable.search_paths = ['build/test/mocks/a_test', 'src']
        @testable.mocks        = {
          :mock_board => TestInvokerTypes::MockDetails.new( name: 'mock_board', source: 'src/board.h', partial: false )
        }

        allow(@file_wrapper).to receive(:exist?).with( 'src/gpio.c' ).and_return( true )
        allow(@file_wrapper).to receive(:read).with( 'src/gpio.c' ).and_return( %(#include "board.h"\n) )

        # A real scoped isolation hands back whatever its block returns
        allow(@quote_include_isolator).to receive(:within) { |**_, &block| block.call( isolation ) }
        allow(@quote_include_isolator).to receive(:restore_dependencies).and_return( [] )
        allow(@generator).to receive(:generate_object_file_c)
      end

      def compile(source: 'src/gpio.c')
        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => source, :object => 'build/gpio.o', :state => @state
        )
      end

      it "compiles a location-preserving copy, with the original's directory searched last" do
        compile()

        expect(@quote_include_isolator).to have_received(:within)
          .with( parent: 'build/test/out/a_test', files: ['src/gpio.c'], preserve_location: true )
        expect(@generator).to have_received(:generate_object_file_c).with( hash_including(
          source:         'src/gpio.c',
          compile_source: 'build/test/out/a_test/tmp1/gpio.c',
          search_paths:   ['build/test/mocks/a_test', 'src', 'src']
        ) )
      end

      it "restores the dependency file before registering it" do
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( true )

        expect(@quote_include_isolator).to receive(:restore_dependencies).with( isolation, 'build/deps' ).ordered.and_return( [] )
        expect(@dependinator).to receive(:register_gcc_deps_file).with( 'build/deps' ).ordered

        compile()
      end

      it "restores the dependency file and raises when the compile fails" do
        ex = ShellException.new( shell_result: { output: 'error' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect { compile() }.to raise_error( ShellException )
        expect(@quote_include_isolator).to have_received(:restore_dependencies).with( isolation, 'build/deps' )
      end

      it "raises an isolated copy's failure after diagnosing it with the original's arguments" do
        ex = ShellException.new( shell_result: { output: 'error' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect { compile() }.to raise_error( ex )
        expect(@generator).to have_received(:generate_object_file_c).once
        expect(@build_step_doctor).to have_received(:diagnose).once.with(
          step: :compile, output: 'error',
          inputs: hash_including( source: 'src/gpio.c', search_paths: ['build/test/mocks/a_test', 'src'], dependencies: 'build/deps' )
        )
      end

      # The copy exists only inside the isolation's block
      it "compiles and restores the dependency file before the copy goes" do
        events = []
        allow(@quote_include_isolator).to receive(:within) { |**_, &block| block.call( isolation ).tap { events << :released } }
        allow(@generator).to receive(:generate_object_file_c) { events << :compiled }
        allow(@quote_include_isolator).to receive(:restore_dependencies) { events << :restored; [] }

        compile()

        expect( events ).to eq( [:compiled, :restored, :released] )
      end

      it "restores the dependency file when something other than the compiler fails" do
        allow(@generator).to receive(:generate_object_file_c).and_raise( IOError, 'disk' )

        expect { compile() }.to raise_error( IOError, 'disk' )
        expect(@quote_include_isolator).to have_received(:restore_dependencies).with( isolation, 'build/deps' )
      end

      it "logs the isolation at NORMAL verbosity, decorated as a notice" do
        compile()

        expect(@loginator).to have_received(:log).with( a_string_including( 'src/gpio.c', 'src/board.h' ), Verbosity::NORMAL, LogLabels::NOTICE )
      end

      # Isolation is an implementation detail of how a source compiles. Its staleness must
      # read the same either way, or toggling isolation would force a rebuild.
      it "registers the same staleness meta as an ordinary compile" do
        metas = []
        allow(@dependinator).to receive(:register) { |_, **kwargs| metas << kwargs[:meta] }

        compile()
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude )
        compile()

        expect( metas.uniq.length ).to eq( 1 )
      end

      shared_examples "an ordinary compile" do
        it "compiles the original in place" do
          compile( source: source )

          expect(@quote_include_isolator).to_not have_received(:within)
          expect(@generator).to have_received(:generate_object_file_c).with( hash_excluding( :compile_source ) )
        end
      end

      context "when inline functions are excluded from mocking" do
        before(:each) { allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude ) }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end

      context "when mocks are disabled" do
        before(:each) { allow(@configurator).to receive(:project_use_mocks).and_return( false ) }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end

      context "when the mock is a Partial mock" do
        before(:each) { @testable.mocks[:mock_board].partial = true }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end

      context "when the mocked header lives in another directory" do
        before(:each) { @testable.mocks[:mock_board].source = 'inc/board.h' }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end

      context "when the source does not include the mocked header" do
        before(:each) { allow(@file_wrapper).to receive(:read).with( 'src/gpio.c' ).and_return( %(#include "gpio.h"\n) ) }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end

      context "when the source is the test file itself" do
        before(:each) { @testable.filepath = 'src/gpio.c' }
        let(:source) { 'src/gpio.c' }
        include_examples "an ordinary compile"
      end
    end

    # A test's own file compile is the one point where its full, transitive dependency
    # closure is freshly known -- reached headers a mock never sees directly, since
    # substitution only ever looks at what the test file itself #includes. When that
    # closure reveals a real header sharing a directory with one CMock copies by name,
    # quote-include's own same-directory-first rule could let that real content slip past
    # the substitution entirely; isolating the sibling and retrying with corrected search
    # paths closes that gap without ever touching the original compile's own registered
    # dependencies.
    context "sibling-header isolation retry" do
      before(:each) do
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )
        allow(@file_wrapper).to receive(:extname).with( 'test/a_test.c' ).and_return( '.c' )
        allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( true )
        allow(@file_wrapper).to receive(:read).and_return( '' )

        @state.testables[:a_test].filepath = 'test/a_test.c'
        @state.testables[:a_test].paths    = { build: 'build/test/out/a_test', mocks: 'mocks' }
        @state.testables[:a_test].search_paths = ['mocks/library', '/project/library']
        @state.testables[:a_test].mocks    = {
          gpio: TestInvokerTypes::MockDetails.new(
            name: 'gpio', filepath: '/project/library/gpio.h', path: 'library',
            source: '/project/library/gpio.h', input: '/project/library/gpio.h', partial: false
          )
        }

        allow(@gcc_dependency_parser).to receive(:parse).and_return(
          { 'build/foo.o' => ['test/a_test.c', '/project/library/gpio.h', '/project/library/driverlib.h'] }
        )

        # driverlib.h is the sibling under test throughout this context -- it
        # genuinely #includes gpio.h, the signal that distinguishes a real risk
        # from merely sharing a directory. CMock wrote its copy of gpio.h beside the mock.
        allow(@file_wrapper).to receive(:exist?).with( '/project/library/driverlib.h' ).and_return( true )
        allow(@file_wrapper).to receive(:read).with( '/project/library/driverlib.h' ).and_return( "#include \"gpio.h\"\n" )
        allow(@file_wrapper).to receive(:exist?).with( 'mocks/library/gpio.h' ).and_return( true )
      end

      it "retries the compile with corrected search paths when a sibling risk is found, and clears an initial failure" do
        allow(@quote_include_isolator).to receive(:isolate_headers)
          .with( parent: 'build/test/out/a_test', headers: ['/project/library/driverlib.h'], near: ['/project/library/driverlib.h'], unsearched: [], astray: [], reach: an_instance_of( HeaderReach ) )
          .and_return( isolation_in( 'build/test/out/a_test/isolated_headers/xyz' ) )

        ex = ShellException.new( shell_result: { output: 'redeclaration of struct gpio' }, name: 'compiler' )
        call_count = 0
        allow(@generator).to receive(:generate_object_file_c) do
          call_count += 1
          raise ex if call_count == 1
        end

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to_not raise_error

        expect( @generator ).to have_received( :generate_object_file_c ).twice
        expect( @state.testables[:a_test].search_paths ).to include( 'build/test/out/a_test/isolated_headers/xyz' )
        expect( @state.testables[:a_test].header_isolation.dir ).to eq( 'build/test/out/a_test/isolated_headers/xyz' )
      end

      it "retries against a separate, throwaway dependencies path, and registers only the original .d file" do
        allow_header_copies( 'build/test/out/a_test/isolated_headers/xyz' )
        allow(@generator).to receive(:generate_object_file_c)

        expect(@generator).to receive(:generate_object_file_c).with( hash_including( dependencies: 'build/deps' ) ).ordered
        expect(@generator).to receive(:generate_object_file_c).with( hash_including( dependencies: a_string_matching(/\Abuild\/deps\..+/) ) ).ordered

        expect(@dependinator).to receive(:register_gcc_deps_file).with( 'build/deps' ).at_least(:once)
        expect(@dependinator).to_not receive(:register_gcc_deps_file).with( a_string_matching(/\Abuild\/deps\..+/) )

        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
        )
      end

      it "still raises when the retry itself also fails" do
        allow_header_copies( 'build/test/out/a_test/isolated_headers/xyz' )

        ex = ShellException.new( shell_result: { output: 'redeclaration of struct gpio' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to raise_error( ShellException )
      end

      # Runs the test file's compile against a scripted compiler. Each outcome is nil for a pass,
      # or a failure. Returns each compile's arguments and the failure raised, if any.
      def compile_test_file(*outcomes)
        compiles = []
        allow(@generator).to receive(:generate_object_file_c) do |**args|
          compiles << args
          outcome = outcomes[compiles.length - 1]
          raise outcome if outcome
        end
        allow_header_copies( 'build/test/out/a_test/copies' )
        allow(@compilation_retryinator).to receive(:compile).and_call_original

        begin
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        rescue ShellException => e
          raised = e
        end
        return compiles, raised
      end

      def compile_error(output)
        return ShellException.new( shell_result: { output: output, exit_code: 1 }, name: 'compiler' )
      end

      # The first object holds the real inline functions, so a pass is no reason to stop there
      it "compiles again with the copies after a first compile that passed, as a call of its own" do
        compiles, raised = compile_test_file( nil, nil )

        expect( raised ).to be_nil
        expect( compiles.map { |args| args[:search_paths].first } ).to eq( ['mocks/library', 'build/test/out/a_test/copies'] )
        expect( compiles.map { |args| args[:dependencies] } ).to eq( ['build/deps', 'build/deps.isolated_retry'] )
        expect( @compilation_retryinator ).to have_received( :compile ).twice
      end

      it "compiles again with the copies in the same call after a first compile that failed" do
        compiles, raised = compile_test_file( compile_error( 'first' ), nil )

        expect( raised ).to be_nil
        expect( compiles.map { |args| args[:search_paths].first } ).to eq( ['mocks/library', 'build/test/out/a_test/copies'] )
        expect( compiles.map { |args| args[:dependencies] } ).to eq( ['build/deps', 'build/deps.isolated_retry'] )
        expect( @compilation_retryinator ).to have_received( :compile ).once
      end

      it "logs both compiles' progress lines at NORMAL verbosity" do
        compiles, = compile_test_file( compile_error( 'first' ), nil )

        expect( compiles.map { |args| args[:verbosity] } ).to eq( [Verbosity::NORMAL, Verbosity::NORMAL] )
      end

      it "works out the isolation once after a first compile that passed" do
        compile_test_file( nil, nil )
        expect( @quote_include_isolator ).to have_received( :isolate_headers ).once
      end

      it "works out the isolation once after a first compile that failed" do
        compile_test_file( compile_error( 'first' ), nil )
        expect( @quote_include_isolator ).to have_received( :isolate_headers ).once
      end

      it "raises and diagnoses the retry's failure, not the first compile's, with the original arguments" do
        second = compile_error( 'second' )
        _, raised = compile_test_file( compile_error( 'first' ), second )

        expect( raised ).to equal( second )
        expect( @build_step_doctor ).to have_received( :diagnose ).once.with(
          step: :compile, output: 'second', inputs: hash_including( search_paths: ['mocks/library', '/project/library'], dependencies: 'build/deps' )
        )
      end

      # Its object goes before the copies are tried, so it is compiled again
      it "compiles without the copies where only they fail, and has the doctor explain it" do
        allow(@file_wrapper).to receive(:write)
        compiles, raised = compile_test_file( nil, compile_error( 'a.h:3:8: error: second' ), nil )

        expect( raised ).to be_nil
        expect( compiles.map { |args| args[:search_paths].first } ).to eq( ['mocks/library', 'build/test/out/a_test/copies', 'mocks/library'] )
        expect( @dependinator ).to have_received( :mark_fresh ).with( 'build/foo.o' )
        expect( @build_step_doctor ).to have_received( :diagnose ).once.with(
          step: :compile, outcome: :repaired, output: 'a.h:3:8: error: second',
          inputs: hash_including( source: 'test/a_test.c', copied: { '/project/library/driverlib.h' => 'driverlib.h' }, copies_kept: false )
        )
      end

      it "raises the first compile's failure when there is nothing to isolate" do
        allow(@gcc_dependency_parser).to receive(:parse).and_return( { 'build/foo.o' => ['test/a_test.c'] } )
        first = compile_error( 'first' )
        compiles, raised = compile_test_file( first )

        expect( raised ).to equal( first )
        expect( compiles.length ).to eq( 1 )
      end

      # The first compile's .d file is the lasting record, whichever way that compile went
      { "passed" => false, "failed" => true }.each do |ending, fails|
        it "registers the .d file of a first compile that #{ending} before the retry runs" do
          events = []
          allow(@dependinator).to receive(:register_gcc_deps_file) { |path| events << path }
          allow_header_copies( 'build/test/out/a_test/copies' )
          allow(@generator).to receive(:generate_object_file_c) do |**args|
            events << :compile
            raise compile_error( 'first' ) if fails && args[:dependencies] == 'build/deps'
          end

          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )

          expect( events ).to eq( [:compile, 'build/deps', :compile] )
        end
      end

      # `far.h` includes its neighbor, and no test mocks that one
      it "copies nothing and says nothing of headers that share another directory" do
        allow(@gcc_dependency_parser).to receive(:parse).and_return( { 'build/foo.o' => ['test/a_test.c', '/project/library/gpio.h', '/project/other/far.h', '/project/other/spi.h'] } )
        allow(@file_wrapper).to receive(:exist?).with( '/project/other/far.h' ).and_return( true )
        allow(@file_wrapper).to receive(:read).with( '/project/other/far.h' ).and_return( "#include \"spi.h\"\n" )
        expect(@loginator).to_not receive(:log_once)

        compiles, = compile_test_file( nil )

        expect( compiles.length ).to eq( 1 )
        expect( @quote_include_isolator ).to_not have_received( :isolate_headers )
      end

      it "looks for nothing to isolate when the first compile wrote no .d file" do
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( false )
        expect(@gcc_dependency_parser).to_not receive(:parse)

        compiles, = compile_test_file( nil )

        expect( compiles.length ).to eq( 1 )
        expect( @dependinator ).to_not have_received( :register_gcc_deps_file )
      end

      # Isolation is worth a second look, since a miss would leave the real inline functions in the object
      it "still isolates when the .d file appears too late to be registered" do
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( false, true )

        compiles, = compile_test_file( nil, nil )

        expect( compiles.length ).to eq( 2 )
        expect( @dependinator ).to_not have_received( :register_gcc_deps_file )
      end

      it "gives the copies' search paths what the test file's own source needs added" do
        allow(@executor).to receive(:tailor_search_paths) { |filepath:, search_paths:| [filepath, *search_paths] }
        compiles, = compile_test_file( nil, nil )

        expect( compiles.last[:search_paths] ).to eq( ['test/a_test.c', 'build/test/out/a_test/copies', 'mocks/library', '/project/library'] )
      end

      it "does not retry, and still raises, when no sibling risk is found" do
        allow(@gcc_dependency_parser).to receive(:parse).and_return(
          { 'build/foo.o' => ['test/a_test.c', '/project/library/gpio.h'] }
        )

        ex = ShellException.new( shell_result: { output: 'some unrelated failure' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to raise_error( ShellException )

        expect( @generator ).to have_received( :generate_object_file_c ).once
      end

      it "still registers the original compile's own .d file when the first attempt fails and nothing is isolated" do
        allow(@gcc_dependency_parser).to receive(:parse).and_return(
          { 'build/foo.o' => ['test/a_test.c', '/project/library/gpio.h'] }
        )
        allow(@generator).to receive(:generate_object_file_c).and_raise(
          ShellException.new( shell_result: { output: 'some unrelated failure' }, name: 'compiler' )
        )

        # Once pre-compile for the previous run's .d file, and once again for the .d file the
        # failed attempt wrote. A failed compile is still a real attempt whose dependency
        # output is worth keeping.
        allow(@file_wrapper).to receive(:exist?).with( 'build/deps' ).and_return( true )
        expect(@dependinator).to receive(:register_gcc_deps_file).with( 'build/deps' ).twice

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to raise_error( ShellException )
      end

      it "does not attempt isolation for an object other than the test's own file" do
        allow(@file_wrapper).to receive(:extname).with( 'src/other.c' ).and_return( '.c' )
        allow(@generator).to receive(:generate_object_file_c)

        expect(@gcc_dependency_parser).to_not receive(:parse)

        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'src/other.c', :object => 'build/other.o', :state => @state
        )
      end

      # A delta build's own whole point is that an unchanged object never recompiles --
      # but isolation's own correction to search_paths only ever happens as a side
      # effect of a real compile. Without also applying it here, every other object in
      # this same test's build would compute its own staleness against paths that
      # silently drift from what actually got cached the last time isolation *did* run,
      # forcing them to recompile on every single subsequent build, forever, even
      # though nothing about the project actually changed.
      it "applies whatever isolation the existing .d file already reveals even when this object is not stale" do
        allow(@dependinator).to receive(:stale?).with( 'build/foo.o' ).and_return( false )
        allow(@quote_include_isolator).to receive(:isolate_headers)
          .with( parent: 'build/test/out/a_test', headers: ['/project/library/driverlib.h'], near: ['/project/library/driverlib.h'], unsearched: [], astray: [], reach: an_instance_of( HeaderReach ) )
          .and_return( isolation_in( 'build/test/out/a_test/isolated_headers/xyz' ) )

        expect(@generator).to_not receive(:generate_object_file_c)

        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
        )

        expect( @state.testables[:a_test].search_paths ).to include( 'build/test/out/a_test/isolated_headers/xyz' )
        expect( @state.testables[:a_test].header_isolation.dir ).to eq( 'build/test/out/a_test/isolated_headers/xyz' )
        expect( @quote_include_isolator ).to_not have_received( :write_copies )
      end

      it "does not attempt isolation on a skip when there is no existing .d file yet" do
        allow(@dependinator).to receive(:stale?).with( 'build/foo.o' ).and_return( false )
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( false )

        expect(@gcc_dependency_parser).to_not receive(:parse)
        expect(@generator).to_not receive(:generate_object_file_c)

        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
        )
      end

      # A Partial's own generated content never gives isolation an alternative same-named
      # file for a search path to fall through to, so a redeclaration/conflicting-types
      # failure can survive every attempt here. The build step doctor explains it beside the
      # raw compiler error, which is still raised.
      it "asks the doctor about a failed compile with no isolation to try, then raises" do
        allow(@gcc_dependency_parser).to receive(:parse).and_return(
          { 'a.o' => ['test/a_test.c', '/project/library/gpio.h'] }
        )

        ex = ShellException.new( shell_result: { output: 'redeclaration of struct gpio' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to raise_error( ShellException )

        expect(@build_step_doctor).to have_received(:diagnose).with(
          step: :compile,
          output: 'redeclaration of struct gpio',
          inputs: hash_including(
            tool: @tools_test_compiler, source: 'test/a_test.c', object: 'build/foo.o',
            dependencies: 'build/deps', testable: @state.testables[:a_test]
          )
        )
      end

      # The first attempt's .d file names the real headers. The retry's names the isolated
      # copies, and is never registered.
      it "asks the doctor after a retry that also fails, with the first attempt's .d file" do
        allow_header_copies( 'build/test/out/a_test/isolated_headers/xyz' )

        ex = ShellException.new( shell_result: { output: 'redeclaration of struct gpio' }, name: 'compiler' )
        allow(@generator).to receive(:generate_object_file_c).and_raise( ex )

        expect {
          @executor.send(
            :compile_test_component,
            :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
          )
        }.to raise_error( ShellException )

        expect(@generator).to have_received(:generate_object_file_c).twice
        expect(@build_step_doctor).to have_received(:diagnose).once.with(
          step: :compile, output: 'redeclaration of struct gpio', inputs: hash_including( dependencies: 'build/deps' )
        )
      end

      it "asks the doctor nothing when the compile succeeds" do
        allow_header_copies( 'build/test/out/a_test/isolated_headers/xyz' )
        allow(@generator).to receive(:generate_object_file_c)

        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => 'test/a_test.c', :object => 'build/foo.o', :state => @state
        )

        expect(@build_step_doctor).not_to have_received(:diagnose)
      end
    end

    # Only the compiler can say whether a file reads its generated Partial headers' first form
    context "trying each form of a test's Partial headers" do
      before(:each) do
        allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
        allow(@configurator).to receive(:project_use_mocks).and_return( true )
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )
        allow(@file_wrapper).to receive(:extname).and_return( '.c' )
        keep_files_in_memory()

        @testable                  = @state.testables[:a_test]
        @testable.filepath         = 'test/a_test.c'
        @testable.compile_defines  = ['TEST']
        @testable.paths            = { build: 'build' }
        @testable.partials.configs = { 'foo' => double( "Config" ) }
        @saved_exit_code           = $exit_code
        $exit_code                 = nil
      end

      after(:each) { $exit_code = @saved_exit_code }

      # What the last build left, and room for what each compile writes
      def keep_files_in_memory
        @files = { 'build/foo.o' => 'last build', 'build/deps' => 'src/last_build.h' }
        allow(@file_wrapper).to receive(:exist?) { |path| @files.key?( path ) }
        allow(@file_wrapper).to receive(:exist_with_retry?) { |path| @files.key?( path ) }
        allow(@file_wrapper).to receive(:rm_f) { |path| @files.delete( path ) }
        allow(@file_wrapper).to receive(:read) { |path| @files.fetch( path ) }
        allow(@file_wrapper).to receive(:read_binary) { |path| @files.fetch( path ) }
        allow(@file_wrapper).to receive(:write) { |path, text, _| @files[path] = text }
        allow(@quote_include_isolator).to receive(:copies_named).and_return( [] )
        allow(@gcc_dependency_parser).to receive(:parse) { |text| { 'build/foo.o' => text.split } }
      end

      def failure(output)
        return ShellException.new( shell_result: { output: output, exit_code: 1 }, name: 'compiler' )
      end

      # Compiles `source` against a scripted compiler. An outcome is nil for a pass, or a failure,
      # with the headers that compile reads after it, if any. Returns each compile's form with its
      # .d file, and the failure raised.
      def compile(source, *outcomes)
        compiles = []
        allow(@generator).to receive(:generate_object_file_c) do |**args|
          expect( args[:defines] - ['TEST', Partials::TwoForms::MACRO] ).to be_empty
          expect( @files ).not_to include( 'build/foo.o' => 'last build' )
          compiles << [args[:defines] == ['TEST'] ? :first : :second, args[:dependencies].delete_prefix( 'build/' )]
          outcome, *headers = outcomes.fetch( compiles.length - 1 )
          @files[args[:dependencies]] = "#{headers.join( ' ' )}\n" unless headers.empty?
          raise outcome if outcome
          @files['build/foo.o'] = 'new'
        end

        @executor.send( :compile_test_component, context: :test, test: :a_test, source: source, object: 'build/foo.o', state: @state )
        return compiles, nil
      rescue ShellException => e
        return compiles, e
      end

      let(:both_forms) { [[:first, 'deps'], [:second, 'deps.second_form']] }

      %w[test/a_test.c build/partials/ceedling_partial_foo_impl.c].each do |source|
        context "for #{source}" do
          it "compiles once where the first form works" do
            expect( compile( source, nil ) ).to eq( [[[:first, 'deps']], nil] )
          end

          it "compiles with the second form where the first fails, and passes" do
            expect( compile( source, failure( 'first' ), nil ) ).to eq( [both_forms, nil] )
            expect( $exit_code ).to be_nil
            expect( @build_step_doctor ).not_to have_received( :diagnose )
          end

          # A change to a header only the first form read may let that form compile
          it "names what both forms read in the object's one .d file, before it registers it" do
            registered = nil
            allow(@dependinator).to receive(:register_gcc_deps_file) { |path| registered = @files[path] }

            compile( source, [failure( 'first' ), 'a.h', 'first.h'], [nil, 'a.h', 'second.h'] )

            expect( registered ).to eq( "a.h second.h\na.h first.h\n" )
            expect( @files.keys ).to eq( %w[build/deps build/foo.o] )
            expect( @dependinator ).to have_received( :mark_fresh ).with( 'build/foo.o' )
          end

          it "takes the second form's .d file alone where the first form wrote none" do
            compile( source, failure( 'first' ), [nil, 'second.h'] )
            expect( @files['build/deps'] ).to eq( "second.h\n" )
          end

          it "keeps the first form's .d file where the second form wrote none" do
            compile( source, [failure( 'first' ), 'first.h'], nil )
            expect( @files['build/deps'] ).to eq( "first.h\n" )
          end

          # An ordinary mistake fails both, and the first form's message is the one that explains it
          it "reports the first form's failure where both fail, and leaves only its .d file" do
            first = failure( 'first' )

            expect( compile( source, [first, 'first.h'], [failure( 'second' ), 'second.h'] ).last ).to equal( first )
            expect( $exit_code ).to eq( 1 )
            expect( @files ).to eq( 'build/deps' => "first.h\n" )
            expect( @build_step_doctor ).to have_received( :diagnose ).with(
              hash_including( output: 'first', inputs: hash_including( defines: ['TEST'], dependencies: 'build/deps' ) )
            ).once
          end

          # Its .d file may lack a header only the second form reads. Left in place, the object
          # would look fresh to the next build once every header it does name is as it was.
          it "leaves no object of an earlier build where both forms fail" do
            compile( source, failure( 'first' ), failure( 'second' ) )
            expect( @files ).to be_empty
          end

          it "leaves an object that is up to date alone" do
            allow(@dependinator).to receive(:stale?).and_return( false )
            compile( source )
            expect( @files ).to eq( 'build/foo.o' => 'last build', 'build/deps' => 'src/last_build.h' )
          end
        end
      end

      %w[test/a_test.c src/other.c].each do |source|
        context "for #{source} in a test without Partials" do
          before(:each) { @testable.partials.configs = {} }

          # A failed compile's .d file may lack a header the source reads. An old object beside it
          # would look fresh to the next build, whatever changed in that header.
          it "compiles once, and leaves no object of an earlier build where that fails" do
            @files['build/deps.isolated_retry'] = 'src/last_build.h'
            first = failure( 'first' )

            expect( compile( source, [first, 'first.h'] ) ).to eq( [[[:first, 'deps']], first] )
            expect( @files ).to eq( 'build/deps' => "first.h\n" )
          end

          it "leaves an object that is up to date alone" do
            allow(@dependinator).to receive(:stale?).and_return( false )
            compile( source )
            expect( @files ).to eq( 'build/foo.o' => 'last build', 'build/deps' => 'src/last_build.h' )
          end
        end
      end

      # A source beside a header mocked with inline shadowing compiles from a copy
      it "compiles an isolated copy in both forms, and names the original in the .d file" do
        allow(@executor).to receive(:inline_mocked_sibling_header).and_return( 'src/gpio.h' )
        isolation = QuoteIncludeIsolator::Isolation.new( 'copies', { 'src/other.c' => 'copies/other.c' } )
        allow(@quote_include_isolator).to receive(:within) { |**, &block| block.call( isolation ) }
        restore_paths_for_real()

        expect( compile( 'src/other.c', [failure( 'first' ), 'copies/other.c'], [nil, 'copies/other.c', 'b.h'] ) ).to eq( [both_forms, nil] )
        expect( @files['build/deps'] ).to eq( "src/other.c b.h\nsrc/other.c\n" )
      end

      def restore_paths_for_real
        allow(@quote_include_isolator).to receive(:restore_dependencies) do |isolation, path|
          @files[path] = isolation.restore_paths( @files[path] ) if @files.key?( path )
          []
        end
      end

      # `near.h` sits beside a mocked header and includes it, and so does `far.h` beside another
      context "with real headers to isolate" do
        before(:each) do
          @files['hw1/near.h'] = "#include \"gpio.h\"\n"
          @files['hw2/far.h']  = "#include \"spi.h\"\n"
          @testable.mocks = %w[hw1/gpio.h hw2/spi.h].to_h do |path|
            name = File.basename( path, '.h' )
            [name.to_sym, TestInvokerTypes::MockDetails.new( name: name, filepath: path, path: File.dirname( path ), source: path, input: path, partial: false )]
          end
          @testable.paths        = { build: 'build', mocks: 'mocks' }
          @testable.search_paths = %w[mocks/hw1 mocks/hw2 hw1 hw2]
          %w[mocks/hw1/gpio.h mocks/hw2/spi.h hw1/gpio.h hw2/spi.h].each { |header| @files[header] = '' }

          # Each set of copies takes a new directory
          @staged = []
          allow(@quote_include_isolator).to receive(:isolate_headers) do |headers:, **|
            @staged << headers
            isolation_in( "copies#{@staged.length}", *headers )
          end
          restore_paths_for_real()
        end

        let(:isolated) { [[:first, 'deps.isolated_retry'], [:second, 'deps.isolated_retry.second_form']] }
        let(:near)     { %w[hw1/near.h hw1/gpio.h] }
        let(:far)      { %w[hw2/far.h hw2/spi.h] }

        let(:near_bypass) { HeaderCopySelection::Bypass.new( text: 'gpio.h', mocked: 'hw1/gpio.h', searched: 'near.h', leaves_bodies_out: true ) }

        it "tries only the isolated headers in both forms after a first compile that failed" do
          expect( compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), nil ) ).to eq( [[[:first, 'deps'], *isolated], nil] )
          expect( @staged ).to eq( [['hw1/near.h']] )
        end

        it "tries the isolated headers in both forms after a first compile that passed" do
          expect( compile( 'test/a_test.c', [nil, *near], failure( 'isolated' ), nil ) ).to eq( [[[:first, 'deps'], *isolated], nil] )
          expect( $exit_code ).to be_nil
        end

        # The first compile that searches them needs them on the disk
        it "writes the isolated headers before a compile reads them" do
          written = []
          allow(@quote_include_isolator).to receive(:write_copies) { |isolation| written << [isolation.dir, @files.key?( 'build/deps.isolated_retry' )] }
          compile( 'test/a_test.c', [failure( 'first' ), *near], [nil, *near] )

          expect( written ).to eq( [['copies1', false]] )
        end

        # Each kind decides where a copy stands, or what the other copies name
        it "hands on each header by the kinds of its bypass" do
          bypass  = ->(**kinds) { HeaderCopySelection::Bypass.new( text: 'gpio.h', mocked: 'hw1/gpio.h', **kinds ) }
          headers = { 'hw1/near.h' => bypass.call( searched: 'near.h', near: true ), 'hw1/lost.h' => bypass.call( near: true, astray: true ), 'hw2/far.h' => bypass.call( searched: 'far.h' ) }
          @executor.send( :stage_header_copies, @testable, headers )

          expect( @quote_include_isolator ).to have_received( :isolate_headers ).with(
            hash_including( headers: headers.keys, near: %w[hw1/near.h hw1/lost.h], astray: ['hw1/lost.h'], unsearched: ['hw1/lost.h'] )
          )
        end

        # It would hold the mocked header's real inline functions, and look fresh to the next build
        it "leaves no object where every compile fails" do
          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), failure( 'second' ), failure( 'last' ) )
          expect( @files.keys ).not_to include( 'build/foo.o' )
        end

        # They are the attempt a developer's own fix would have to make work
        it "reports the first form's failure with the isolated headers where every compile fails" do
          shown = failure( 'isolated' )

          expect( compile( 'test/a_test.c', [failure( 'first' ), *near], shown, failure( 'second' ), failure( 'last' ) ).last ).to equal( shown )
          expect( @files.keys.grep( /second_form/ ) ).to be_empty
        end

        # A compile without the copies starts from the form that worked, if one did
        it "goes back to the form that compiled where neither compiles with the isolated headers" do
          failed = [failure( 'isolated' ), failure( 'second' )]

          expect( compile( 'test/a_test.c', [nil, *near], *failed, nil ) ).to eq( [[[:first, 'deps'], *isolated, [:first, 'deps']], nil] )
          expect( compile( 'test/a_test.c', [failure( 'first' ), *near], *failed, nil ) ).to eq( [[[:first, 'deps'], *isolated, [:second, 'deps.second_form']], nil] )
          expect( @testable.search_paths ).to eq( %w[mocks/hw1 mocks/hw2 hw1 hw2] )
          expect( @testable.header_isolation ).to be_nil
        end

        # The first form's failure is no news of the copies where only the second compiles
        it "explains the copies by a failure in the form that then compiled" do
          outputs = []
          allow(@build_step_doctor).to receive(:diagnose) { |outcome:, output:, **| outputs << [outcome, output] }

          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), failure( 'second' ), nil )
          compile( 'test/a_test.c', [nil, *near], failure( 'isolated' ), failure( 'second' ), nil )

          expect( outputs ).to eq( [[:repaired, 'second'], [:repaired, 'isolated']] )
        end

        it "explains nothing where the copies compile in either form" do
          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), nil )
          expect( @build_step_doctor ).not_to have_received( :diagnose )
        end

        # The first form's .d file names the real headers, and is what finds the isolation again
        it "adds what the second form read to the .d file, by the real headers' names" do
          registered = nil
          allow(@dependinator).to receive(:register_gcc_deps_file) { |path| registered = @files[path] }

          compile( 'test/a_test.c', [nil, *near], failure( 'isolated' ), [nil, 'copies1/near.h', 'other.h'] )

          expect( registered ).to eq( "hw1/near.h other.h\nhw1/near.h hw1/gpio.h\n" )
          expect( @files['build/deps'] ).to eq( registered )
        end

        # As with any first form, a change to what only that compile read may let it work
        it "adds what the isolated first form read, where only the second compiles" do
          compile( 'test/a_test.c', [failure( 'first' ), *near], [failure( 'isolated' ), 'copies1/near.h', 'net.h'], [nil, 'other.h'] )

          expect( @files['build/deps'] ).to eq( "other.h\nhw1/near.h net.h\nhw1/near.h hw1/gpio.h\n" )
        end

        it "adds no list an earlier build's isolated compile left" do
          @files['build/deps.isolated_retry'] = "gone.h\n"
          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), [nil, 'other.h'] )

          expect( @files['build/deps'] ).to eq( "other.h\nhw1/near.h hw1/gpio.h\n" )
        end

        it "adds each list once where the second form is compiled again" do
          compile( 'test/a_test.c', [failure( 'first' ), *near], [failure( 'isolated' ), 'net.h'], [nil, *far], [nil, 'other.h'] )

          expect( @files['build/deps'] ).to eq( "other.h\nhw2/far.h hw2/spi.h\nnet.h\nhw1/near.h hw1/gpio.h\n" )
        end

        # A change to a header that only a copy reads must compile the object again
        it "adds what only the isolated headers reached where they compile in their first form" do
          compile( 'test/a_test.c', [nil, *near], [nil, 'copies1/near.h', 'other.h'] )
          expect( @files['build/deps'] ).to eq( "hw1/near.h hw1/gpio.h\nhw1/near.h other.h\n" )
        end

        it "adds nothing where the isolated headers read nothing more" do
          compile( 'test/a_test.c', [nil, *near], [nil, 'copies1/near.h'] )
          expect( @files['build/deps'] ).to eq( "hw1/near.h hw1/gpio.h\n" )
        end

        # A correction to what the compiler rejected must bring the copies back
        it "adds what the rejected headers read, after the compile without them" do
          compile( 'test/a_test.c', [nil, *near], [failure( 'isolated' ), 'copies1/near.h', 'net.h'], failure( 'second' ), [nil, *near] )
          expect( @files['build/deps'] ).to eq( "hw1/near.h hw1/gpio.h\nhw1/near.h net.h\n" )
        end

        it "isolates what only the second form reached, and compiles that in the second form alone" do
          expect( compile( 'test/a_test.c', failure( 'first' ), [nil, *far], nil ) ).to eq( [[*both_forms, isolated.last], nil] )
          expect( @staged ).to eq( [['hw2/far.h']] )
        end

        # Otherwise a real inline function there would answer in place of its mock
        it "isolates again what only the isolated second form reached, with all it had isolated" do
          compiles, raised = compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), [nil, 'copies1/near.h', *far], [nil, 'copies2/far.h'] )

          expect( raised ).to be_nil
          expect( compiles ).to eq( [[:first, 'deps'], *isolated, isolated.last] )
          expect( @staged ).to eq( [%w[hw1/near.h], %w[hw1/near.h hw2/far.h]] )
          expect( @testable.search_paths ).to eq( %w[copies2 mocks/hw1 mocks/hw2 hw1 hw2] )
          expect( @testable.header_isolation.dir ).to eq( 'copies2' )
          expect( @quote_include_isolator ).to have_received( :release ).with( 'copies1' ).once
        end

        it "names the copies of the compile that worked, once each" do
          allow(@quote_include_isolator).to receive(:copies_named) { |isolation, _| isolation.copies.keys }
          read_mocks = %w[mocks/hw1/gpio.h mocks/hw2/spi.h]
          notices = []
          allow(@loginator).to receive(:log_once) { |text, *, **| notices << text[/a copy of '(\S+)'/, 1] }

          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), [nil, *far, *read_mocks], [nil, *read_mocks] )

          expect( notices ).to eq( %w[hw1/near.h hw2/far.h] )
        end

        # Its guard leaves the mock's copy empty where the real header came first
        it "names no copy where the compile read the real mocked header ahead of its mock's copy" do
          allow(@quote_include_isolator).to receive(:copies_named) { |isolation, _| isolation.copies.keys }
          expect(@loginator).to receive(:log_once).once.with( a_string_including( "a copy of 'hw2/far.h'" ), Verbosity::NORMAL, LogLabels::NOTICE, cause: [:header_copy, 'test/a_test.c', 'hw2/far.h'] )

          compile( 'test/a_test.c', [nil, *near, *far], [nil, 'hw1/gpio.h', 'mocks/hw1/gpio.h', 'mocks/hw2/spi.h', 'hw2/spi.h'] )
        end

        it "names no copy of a header whose #include the compile never came to" do
          allow(@quote_include_isolator).to receive(:copies_named) { |isolation, _| isolation.copies.keys }
          expect(@loginator).to_not receive(:log_once)

          compile( 'test/a_test.c', [nil, *near], [nil, 'copies1/near.h'] )
        end

        # The copies a doctor hears of with a failure that stands
        def blamed(*outcomes, source: 'test/a_test.c')
          told = []
          allow(@build_step_doctor).to receive(:diagnose) { |inputs:, outcome: :failure, **| told << [outcome, inputs[:copied]] }
          compile( source, *outcomes )
          return told
        end

        it "tells the doctor which copies the failure that stands was compiled with" do
          expect( blamed( [nil, *near], failure( 'a.h:1:1: error: twice' ), failure( 'second' ), failure( 'c.h:1:1: error: bare' ) ) ).to eq( [[:failure, { 'hw1/near.h' => 'near.h' }]] )
        end

        # That error has nothing to do with the copies
        it "tells of no copies where a compile without them opens with the same error" do
          same = failure( "a.h:1:1: error: twice\nand more\n" )
          expect( blamed( [same, *near], failure( 'a.h:1:1: error: twice' ), failure( 'second' ), failure( 'last' ) ) ).to eq( [[:failure, {}]] )
        end

        # A header read as a copy and as the original meets the mock the same way as one read once, at
        # another path
        it "tells of them where the two errors stand in headers of one name" do
          outcomes = [[failure( 'copies1/../hw1/a.h:1:1: error: twice' ), *near], failure( 'hw1/a.h:1:1: error: twice' ), failure( 'second' ), failure( 'last' )]
          expect( blamed( *outcomes ) ).to eq( [[:failure, { 'hw1/near.h' => 'near.h' }]] )
        end

        # An EDG front end puts both places in one message. The copies led to the mock's copy.
        it "tells of them where the two errors differ in the place of the earlier declaration alone" do
          declared = ->( place ) { failure( "\"hw1/near.h\",3  Error[Pe147]: declaration is incompatible with \"int f(int)\" (declared at line 2 of \"#{place}\")\n" ) }
          outcomes = [[declared.call( 'hw1/gpio.h' ), *near], declared.call( 'mocks/hw1/gpio.h' ), failure( 'second' ), failure( 'last' )]
          expect( blamed( *outcomes ) ).to eq( [[:failure, { 'hw1/near.h' => 'near.h' }]] )
        end

        it "tells of no copies where there were none" do
          expect( blamed( failure( 'first' ), failure( 'second' ) ) ).to eq( [[:failure, {}]] )
        end

        context "with a mock's copy that holds a default outright" do
          before(:each) do
            allow(@quote_include_isolator).to receive(:copies_named) { |isolation, _| isolation.copies.keys }
            allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( HeaderLookup::MockCopyTraits.new( true, true, true ) )
            allow(@quote_include_isolator).to receive(:settled_defaults) { |copy:, **| copy == 'mocks/hw1/gpio.h' ? { 'SIZE' => '16' } : {} }
            @files['config.h'] = "#define SIZE 64\n"
            @files['test/a_test.c'] = @files['src/other.c'] = "#include \"config.h\"\n#include \"near.h\"\n"
            @warned = []
            allow(@loginator).to receive(:log_once) { |text, verbosity, label, cause:| @warned << [text, verbosity, label, cause] if cause.first == :lost_setting }
          end

          let(:warning) do
            ["'test/a_test.c' may use the wrong value of SIZE.\n\n" \
             "HOW THIS HAPPENS: 'hw1/gpio.h' sets SIZE to `16` by default, and 'config.h' sets it to `64`. 'test/a_test.c' mocks 'hw1/gpio.h', " \
             "and test preprocessing wrote the default into the mock's version of that header.\n\n" \
             "Add `SIZE=64` to :defines ↳ :test. If your project has :defines ↳ :preprocess, add it there too. Every file of a test then gets this value, its sources included.\n",
             Verbosity::COMPLAIN, LogLabels::AUTO, [:lost_setting, 'hw1/gpio.h', 'SIZE']]
          end

          it "warns of a setting the test file made ahead of it" do
            compile( 'test/a_test.c', [nil, *near], [nil, 'test/a_test.c', 'config.h', 'copies1/near.h', 'mocks/hw1/gpio.h'] )
            expect( @warned ).to eq( [warning] )
          end

          # The compile reads the header's copy, whose directory is gone once the build is done
          it "names the original of a copied header that made it" do
            @files['hw1/near.h'] = "#define SIZE 64\n#include \"gpio.h\"\n"
            @files['test/a_test.c'] = "#include \"near.h\"\n"
            defaults = { %w[hw1/gpio.h mocks/hw1/gpio.h] => { 'SIZE' => '16' } }
            allow(@quote_include_isolator).to receive(:settled_defaults) { |header:, copy:| defaults.fetch( [header, copy], {} ) }

            compile( 'test/a_test.c', [nil, *near], [nil, 'test/a_test.c', 'copies1/near.h', 'mocks/hw1/gpio.h'] )
            expect( @warned ).to eq( [[warning.first.sub( "'config.h'", "'hw1/near.h'" ), *warning.drop( 1 )]] )
          end

          it "warns of one that another source of the test made" do
            @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' ).tap { |isolation| isolation.reasons = { 'hw1/near.h' => near_bypass } }
            compile( 'src/other.c', [nil, 'src/other.c', 'config.h', 'copies1/near.h', 'mocks/hw1/gpio.h'] )
            expect( @warned ).to eq( [[warning.first.sub( "'test/a_test.c' may", "'src/other.c' may" ), *warning.drop( 1 )]] )
          end

          it "names a source without a leading ./" do
            @files['./src/other.c'] = @files['src/other.c']
            @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' ).tap { |isolation| isolation.reasons = { 'hw1/near.h' => near_bypass } }
            compile( './src/other.c', [nil, './src/other.c', 'config.h', 'copies1/near.h', 'mocks/hw1/gpio.h'] )
            expect( @warned.map( &:first ) ).to match( [start_with( "'src/other.c' may use the wrong value of SIZE." )] )
          end

          it "says nothing where the compile that worked used no copies, or the setting came later" do
            compile( 'test/a_test.c', [nil, 'test/a_test.c', 'config.h', 'mocks/hw1/gpio.h'] )
            @files['test/a_test.c'] = "#include \"near.h\"\n#include \"config.h\"\n"
            compile( 'test/a_test.c', [nil, *near], [nil, 'test/a_test.c', 'copies1/near.h', 'mocks/hw1/gpio.h', 'config.h'] )
            expect( @warned ).to be_empty
          end

          # CMock read the header itself, so its copy keeps the #ifndef
          it "reads no defaults of a header that was not preprocessed" do
            allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( HeaderLookup::MockCopyTraits.new( true, true, false ) )
            compile( 'test/a_test.c', [nil, *near], [nil, 'test/a_test.c', 'config.h', 'copies1/near.h', 'mocks/hw1/gpio.h'] )

            expect( @warned ).to be_empty
            expect( @quote_include_isolator ).to_not have_received( :settled_defaults )
          end
        end

        # A server that was away, or a header added since, would leave a real inline function in use
        { "distcc: failed to connect" => false, "hw1/near.h:2:10: fatal error: net.h: No such file or directory" => false,
          "hw1/near.h:3:8: error: redefinition of 'near'" => true }.each do |output, settled|
          it "#{settled ? 'settles on' : 'has the next build look past'} a compile without the copies after #{output.inspect}" do
            compile( 'test/a_test.c', [nil, *near], failure( output ), failure( output ), nil )

            expect( @dependinator ).to have_received( settled ? :mark_fresh : :invalidate ).with( 'build/foo.o' )
            expect( @dependinator ).to_not have_received( settled ? :invalidate : :mark_fresh )
          end
        end

        # A header can be missing for good, and a compile at every build would never end
        it "settles on a compile without the copies once the compiler repeats itself, and forgets that once they compile" do
          missing = "hw1/near.h:2:10: fatal error: net.h: No such file or directory"
          rejected = -> { compile( 'test/a_test.c', [nil, *near], failure( missing ), failure( missing ), nil ) }

          rejected.call
          expect( @dependinator ).to_not have_received( :mark_fresh )
          rejected.call
          expect( @dependinator ).to have_received( :mark_fresh ).once
          compile( 'test/a_test.c', [nil, *near], nil )
          expect( @files ).to_not include( 'build/deps.rejection' )
          # As a new build starts
          @testable.header_isolation = nil
          rejected.call
          expect( @dependinator ).to have_received( :invalidate ).twice
        end

        # No .d file lists the header, so nothing else would have the copies tried again
        it "compiles again once a header it settled without comes" do
          missing = "hw1/near.h:2:10: fatal error: net.h: No such file or directory"
          2.times { compile( 'test/a_test.c', [nil, *near], failure( missing ), failure( missing ), nil ) }
          allow(@dependinator).to receive(:stale?).and_return( false )

          expect( compile( 'test/a_test.c' ) ).to eq( [[], nil] )
          @files['hw1/net.h'] = ''
          expect( compile( 'test/a_test.c', [nil, *near], nil ).first.length ).to eq( 2 )
          expect( @files ).to_not include( 'build/deps.rejection' )
        end

        # A compiler can search from any file on the way to the one that asked
        { 'a search path' => 'lib/net.h', 'the directory of a file that the .d file lists' => 'sub/net.h' }.each do |where, found|
          it "compiles again once a header it settled without comes to #{where}" do
            @testable.search_paths = [*@testable.search_paths, 'lib']
            missing = "hw1/near.h:2:10: fatal error: net.h: No such file or directory"
            2.times { compile( 'test/a_test.c', [nil, *near, 'sub/part.h'], failure( missing ), failure( missing ), nil ) }
            allow(@dependinator).to receive(:stale?).and_return( false )
            @files[found] = ''

            expect( compile( 'test/a_test.c', [nil, *near], nil ).first.length ).to eq( 2 )
          end
        end

        it "has the next build look past any of the steps back that the source did not cause" do
          @files['hw3/up.h'] = "#include \"../hw1/gpio.h\"\n"
          @files['mocks/hw3/../hw1/gpio.h'] = ''
          @files['hw1/gpio.h'] = ''
          @testable.search_paths  = %w[mocks/hw1 mocks/hw3 hw1 hw3]
          @testable.partials.configs = {}
          compile( 'test/a_test.c', [nil, 'hw3/up.h', *near], failure( "hw3/up.h:3:8: error: bad" ), failure( 'failed to connect' ), nil )

          expect( @staged ).to eq( [%w[hw3/up.h hw1/near.h], %w[hw1/near.h]] )
          expect( @dependinator ).to have_received( :invalidate ).with( 'build/foo.o' )
        end

        # Those still kept have done their part
        it "explains only the copies given up" do
          bypass   = ->( mocked, body ) { HeaderCopySelection::Bypass.new( text: 'x.h', mocked: mocked, searched: 'x.h', leaves_bodies_out: body ) }
          rejected = { 'hw1/near.h' => bypass.call( 'hw1/gpio.h', true ), 'hw2/far.h' => bypass.call( 'hw2/spi.h', false ) }
          trial    = TestBuildExecutor::CopyTrial.new(
            attempt: CompilationRetryinator::Attempt.new( name: :near_copies ), used: [], lost: [], rejected: rejected, failure: failure( 'isolated' )
          )
          @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' ).tap { |isolation| isolation.reasons = rejected.slice( 'hw1/near.h' ) }
          settle = -> { @executor.send( :settle_copies, trial, { dependencies: 'build/deps', source: 'test/a_test.c' }, @testable ) }

          settle.call
          expect( @build_step_doctor ).not_to have_received( :diagnose )

          rejected['hw2/far.h'].leaves_bodies_out = true
          settle.call
          expect( @build_step_doctor ).to have_received( :diagnose ).once.with( hash_including( inputs: hash_including( copied: { 'hw2/far.h' => 'x.h' }, copies_kept: true ) ) )
        end

        # The test may then read the original by the longer path, and its real inline function
        it "counts a copy as given up once a longer path no longer finds it, unless the compile that worked used it" do
          bypass = HeaderCopySelection::Bypass.new( text: 'gpio.h', mocked: 'hw1/gpio.h', searched: 'hw1/near.h', leaves_bodies_out: true, near: true )
          trial  = TestBuildExecutor::CopyTrial.new( used: [], rejected: { 'hw1/near.h' => bypass } )
          @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' ).tap do |isolation|
            isolation.reasons = { 'hw1/near.h' => bypass.dup.tap { |kept| kept.searched = nil } }
          end

          expect( @executor.send( :copies_given_up, trial, @testable ).keys ).to eq( ['hw1/near.h'] )
          trial.used = ['hw1/near.h']
          expect( @executor.send( :copies_given_up, trial, @testable ) ).to be_empty
        end

        # Only a mock with a body left out can be bypassed to any effect
        it "explains no rejected copies where the mocked header has no inline function" do
          allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( HeaderLookup::MockCopyTraits.new( false, false ) )
          compile( 'test/a_test.c', [nil, *near], failure( 'isolated' ), failure( 'second' ), nil )

          expect( @build_step_doctor ).not_to have_received( :diagnose )
          expect( @files['build/deps.isolation'] ).to eq( 'no_copies' )
        end

        # Compiling without the copies would settle on the real inline functions for good
        it "stops at a compiler that a signal ended, and records no step" do
          killed = ShellException.new( shell_result: { output: '', exit_code: nil }, name: 'compiler' )
          compiles, raised = compile( 'test/a_test.c', [nil, *near], killed )

          expect( raised ).to equal( killed )
          expect( compiles.length ).to eq( 2 )
          expect( @files.keys ).to_not include( 'build/deps.isolation', 'build/foo.o' )
        end

        # Nothing can be given up yet, and the copies are the better compile
        it "goes on to the copies after a compiler that a signal ended ahead of them" do
          killed = ShellException.new( shell_result: { output: '', exit_code: nil }, name: 'compiler' )
          compiles, raised = compile( 'test/a_test.c', [killed, *near], nil )

          expect( raised ).to be_nil
          expect( compiles ).to eq( [[:first, 'deps'], isolated.first] )
          expect( @files.keys ).to_not include( 'build/deps.isolation' )
        end

        # The next build works out the same isolation from the .d file, so nothing compiles again
        it "isolates the same headers when nothing is out of date" do
          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), [nil, *far], nil )
          @testable.search_paths, @testable.header_isolation = %w[mocks/hw1 mocks/hw2 hw1 hw2], nil
          allow(@dependinator).to receive(:stale?).and_return( false )

          expect( compile( 'test/a_test.c' ) ).to eq( [[], nil] )
          expect( @staged ).to eq( [%w[hw1/near.h], *[%w[hw1/near.h hw2/far.h]] * 2] )
        end

        # The second form got past the first form's error, so it goes back to that form alone
        it "goes back to the second form where that compiled, but not with the headers it reached" do
          compiles = [*both_forms, isolated.last, both_forms.last]
          expect( compile( 'test/a_test.c', failure( 'first' ), [nil, *far], failure( 'isolated' ), nil ) ).to eq( [compiles, nil] )
        end

        # The first copies compiled, and still must go, since each build copies one whole step
        it "goes back to no copies where the second form fails with those of a second look" do
          outcomes = [[failure( 'first' ), *near], failure( 'isolated' ), [nil, *far], failure( 'second' ), nil]
          expect( compile( 'test/a_test.c', *outcomes ) ).to eq( [[[:first, 'deps'], *isolated, isolated.last, both_forms.last], nil] )
          expect( @testable.header_isolation ).to be_nil
        end

        # Another source of the test compiles with the copies the test's own compile settled on
        context "for another source of a test that has copies" do
          let(:copied) { %w[copies1 mocks/hw1 hw1] }
          let(:bare)   { %w[mocks/hw1 hw1] }

          before(:each) do
            @testable.compile_flags    = ['-O0']
            @testable.search_paths     = copied
            @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' )
            @testable.header_isolation.reasons = { 'hw1/near.h' => near_bypass }
          end

          # Each compile's search paths and file, its form and .d file, and the failure raised
          def search(*outcomes)
            tried = []
            compiles, raised = compile( 'src/other.c', *outcomes )
            expect( @generator ).to have_received( :generate_object_file_c ).at_least( :once ) do |**args|
              tried << [args[:search_paths], args[:compile_source]].compact
            end
            return tried.last( compiles.length ).zip( compiles ).map( &:flatten ), raised
          end

          def explained(output)
            return { step: :compile, outcome: :repaired, output: output, inputs: hash_including(
              testable: @testable, tool: @tools_test_compiler, source: 'src/other.c', object: 'build/foo.o', flags: ['-O0'], defines: ['TEST'],
              search_paths: copied, dependencies: 'build/deps', copied: { 'hw1/near.h' => 'near.h' }, copies_kept: false
            ) }
          end

          it "compiles without them where both forms fail, and explains that by the same form's failure" do
            expect( search( failure( 'a' ), failure( 'b' ), nil ) ).to eq(
              [[[*copied, :first, 'deps'], [*copied, :second, 'deps.second_form'], [*bare, :first, 'deps.isolated_retry']], nil]
            )
            expect( @build_step_doctor ).to have_received( :diagnose ).once.with( explained( 'a' ) )

            expect( search( failure( 'c' ), failure( 'd' ), failure( 'e' ), nil ).first.last ).to eq( [*bare, :second, 'deps.isolated_retry.second_form'] )
            expect( @build_step_doctor ).to have_received( :diagnose ).with( explained( 'd' ) )
          end

          it "tells the doctor of the copies where every compile fails, unless a bare one opens with the same error" do
            error = "a.h:1:1: error: twice"
            expect( blamed( failure( error ), failure( 'b' ), failure( 'c' ), failure( 'd' ), source: 'src/other.c' ) ).to eq( [[:failure, { 'hw1/near.h' => 'near.h' }]] )
            expect( blamed( failure( error ), failure( 'b' ), failure( error ), failure( 'd' ), source: 'src/other.c' ) ).to eq( [[:failure, {}]] )
          end

          # One it never read can't have been why, and gives it no real inline function
          it "explains only the copies that the failed compile read, or, where its .d file names none, those of headers the one that worked read" do
            @testable.header_isolation.reasons = { 'hw1/near.h' => near_bypass, 'hw2/far.h' => near_bypass.dup.tap { |far| far.leaves_bodies_out = false } }
            allow(@quote_include_isolator).to receive(:copies_named).with( @testable.header_isolation, 'build/deps' ).and_return( ['hw2/far.h'], [] )
            search( failure( 'a' ), failure( 'b' ), nil )
            expect( @build_step_doctor ).not_to have_received( :diagnose )

            search( failure( 'a' ), failure( 'b' ), [nil, 'hw2/far.h'] )
            expect( @build_step_doctor ).not_to have_received( :diagnose )

            search( failure( 'a' ), failure( 'b' ), [nil, 'hw1/near.h', 'hw2/far.h'] )
            expect( @build_step_doctor ).to have_received( :diagnose ).once
          end

          it "compiles without them in a test with no Partials" do
            @testable.partials.configs = {}
            expect( search( failure( 'a' ), nil ) ).to eq( [[[*copied, :first, 'deps'], [*bare, :first, 'deps.isolated_retry']], nil] )
            expect( @build_step_doctor ).to have_received( :diagnose ).once.with( explained( 'a' ) )
          end

          # That directory has another name at each build
          it "looks for a header that the compiler missed everywhere but among the copies" do
            @files['copies1/net.h'] = ''
            search( failure( 'hw1/near.h:2:10: fatal error: net.h: No such file or directory' ), failure( 'b' ), nil )
            @files.delete( 'copies1/net.h' )

            expect( @executor.send( :rejection_record, @testable, 'build/deps', @testable.search_paths ) ).to_not be_outdated
          end

          # A change to what a failed compile alone read may let it work
          it "names what each compile read in the object's one .d file, the last first, by the originals" do
            search( [failure( 'a' ), 'copies1/near.h', 'a.h'], [failure( 'b' ), 'copies1/near.h', 'b.h'], [failure( 'c' ), 'c.h'], [nil, 'd.h'] )

            expect( @files['build/deps'] ).to eq( "d.h\nc.h\nhw1/near.h b.h\nhw1/near.h a.h\n" )
            expect( @files.keys.grep( /\Abuild/ ) ).to eq( %w[build/deps build/foo.o build/deps.rejection] )
            expect( @file_wrapper ).not_to have_received( :rm_f ).with( nil )
          end

          it "raises the first failure where nothing compiles, and leaves that compile's .d file alone" do
            outcomes = %w[a b c d].map { |text| [failure( text ), "#{text}.h"] }

            expect( search( *outcomes ).last ).to equal( outcomes.first.first )
            expect( @build_step_doctor ).to have_received( :diagnose ).once.with( hash_excluding( :outcome ) )
            expect( @files.select { |path, _| path.start_with?( 'build' ) } ).to eq( 'build/deps' => "a.h\n" )
          end

          # The next compile could work, and the build would settle on the real inline functions
          it "stops at a compiler that a signal ended" do
            killed = ShellException.new( shell_result: { output: '', exit_code: nil }, name: 'compiler' )
            expect( search( killed ) ).to eq( [[[*copied, :first, 'deps']], killed] )
          end

          it "keeps its own isolated copy when it goes without them" do
            allow(@executor).to receive(:inline_mocked_sibling_header).and_return( 'src/gpio.h' )
            own = QuoteIncludeIsolator::Isolation.new( 'own', { 'src/other.c' => 'own/other.c' } )
            allow(@quote_include_isolator).to receive(:within) { |**, &block| block.call( own ) }

            expect( search( failure( 'a' ), failure( 'b' ), nil ).first.last ).to eq( [*bare, 'src', 'own/other.c', :first, 'deps.isolated_retry'] )
          end
        end

        # That object holds the real inline functions, and would look fresh to the next build
        it "leaves no object where the first compile passed and every later one fails" do
          compile( 'test/a_test.c', [nil, *near], [failure( 'isolated' ), 'copies1/near.h'], [failure( 'second' ), 'copies1/near.h'], failure( 'last' ) )
          expect( @files.keys.grep( /\Abuild/ ) ).to eq( ['build/deps'] )
        end

        # Settling on none is worth keeping only as long as the test's files say so
        it "records a step back to no copies, keeps to it while nothing is out of date, and forgets it on the next compile" do
          registered = nil
          allow(@dependinator).to receive(:register_gcc_deps_file) { |path| registered = @files[path] }
          compile( 'test/a_test.c', [nil, *near], failure( 'isolated' ), failure( 'second' ), [nil, 'last.h', *near] )

          expect( registered ).to eq( "last.h hw1/near.h hw1/gpio.h\n" )
          expect( @files['build/deps.isolation'] ).to eq( 'no_copies' )
          expect( @build_step_doctor ).to have_received( :diagnose ).once.with( hash_including( inputs: hash_including( testable: @testable, copies_kept: false ) ) )

          allow(@dependinator).to receive(:stale?).and_return( false )
          compile( 'test/a_test.c' )
          expect( @staged.length ).to eq( 1 )

          allow(@dependinator).to receive(:stale?).and_return( true )
          compile( 'test/a_test.c', [nil, *near], nil )
          expect( @files ).not_to have_key( 'build/deps.isolation' )
        end

        # `up.h` is in another directory than the mocked header it names, so only the first step copies it
        context "and one that is not near a mocked header" do
          let(:up) { %w[hw3/up.h hw1/near.h hw1/gpio.h] }

          before(:each) do
            @files['hw3/up.h'] = "#include \"../hw1/gpio.h\"\n"
            @files['mocks/hw3/../hw1/gpio.h'] = ''
            @files['hw1/gpio.h'] = ''
            @testable.search_paths = %w[mocks/hw1 mocks/hw2 mocks/hw3 hw1 hw2 hw3]
          end

          it "steps back to the near copies alone, says so, and makes those again when nothing is out of date" do
            outcomes = [[nil, *up], [failure( 'every' ), 'copies1/up.h'], failure( 'second' ), nil]

            expect( compile( 'test/a_test.c', *outcomes ) ).to eq( [[[:first, 'deps'], *isolated, isolated.first], nil] )
            expect( @files['build/deps.isolation'] ).to eq( 'near_copies_by_name' )
            expect( @build_step_doctor ).to have_received( :diagnose ).once.with(
              step: :compile, outcome: :repaired, output: 'every',
              inputs: hash_including( testable: @testable, copied: { 'hw3/up.h' => 'up.h' }, copies_kept: true )
            )

            allow(@dependinator).to receive(:stale?).and_return( false )
            compile( 'test/a_test.c' )
            expect( @staged ).to eq( [%w[hw3/up.h hw1/near.h], %w[hw1/near.h], %w[hw1/near.h]] )
          end

          it "looks again for near headers alone after that step, and still records it" do
            outcomes = [[nil, *up], failure( 'every' ), failure( 'second' ), failure( 'near' ), [nil, *far], nil]

            expect( compile( 'test/a_test.c', *outcomes ).last ).to be_nil
            expect( @staged ).to eq( [%w[hw3/up.h hw1/near.h], %w[hw1/near.h], %w[hw1/near.h hw2/far.h]] )
            expect( @files['build/deps.isolation'] ).to eq( 'near_copies_by_name' )
          end

          # Each list names copies that go with their own step
          it "keeps what a rejected step read, by the originals, and nothing of the copies" do
            outcomes = [[nil, *up], [failure( 'every' ), 'copies1/up.h', 'net.h'], [failure( 'second' ), 'copies1/near.h'], failure( 'near' ), nil]
            compile( 'test/a_test.c', *outcomes )

            expect( @files['build/deps'] ).to eq( "hw3/up.h hw1/near.h hw1/gpio.h\nhw3/up.h net.h\nhw1/near.h\n" )
            expect( @file_wrapper ).to have_received( :write ).with( 'build/deps', @files['build/deps'], 'wb' )
          end

          it "goes straight to no copies where the second step has none" do
            outcomes = [[nil, 'hw3/up.h', 'hw1/gpio.h'], failure( 'every' ), failure( 'second' ), nil]

            expect( compile( 'test/a_test.c', *outcomes ).first.last ).to eq( [:first, 'deps'] )
            expect( @files['build/deps.isolation'] ).to eq( 'no_copies' )
          end
        end

        # A copy can reach a header that bypasses another mock
        it "isolates again what only the isolated first form reached" do
          compiles, = compile( 'test/a_test.c', [nil, *near], [nil, 'copies1/near.h', *far], nil )

          expect( compiles ).to eq( [[:first, 'deps'], *[isolated.first] * 2] )
          expect( @staged ).to eq( [%w[hw1/near.h], %w[hw1/near.h hw2/far.h]] )
        end

        # The search paths lead to the copies of the first look by then
        it "finds a header's original past its own copy on a second look" do
          allow(@quote_include_isolator).to receive(:isolate_headers) do |headers:, **|
            @staged << headers
            isolation_in( "copies#{@staged.length}", *headers ).tap { |isolation| isolation.copies.each_value { |copy| @files[copy] = '' } }
          end
          compile( 'test/a_test.c', [failure( 'first' ), *near], failure( 'isolated' ), [nil, *far], nil )

          expect( @staged.last ).to contain_exactly( 'hw1/near.h', 'hw2/far.h' )
        end

        # An empty directory of copies would change the search paths each object's staleness weighs
        it "makes no directory for no copies when nothing is out of date" do
          @files['build/deps'] = "hw1/gpio.h\n"
          allow(@dependinator).to receive(:stale?).and_return( false )
          compile( 'test/a_test.c' )

          expect( @staged ).to be_empty
        end

        context "saying which copies were used" do
          before(:each) do
            @notices = []
            allow(@loginator).to receive(:log_once) { |*args, **options| @notices << [*args, options] }
          end

          def notice(header, text, where)
            message = "'test/a_test.c' builds with a copy of '#{header}', so that its #include \"#{text}\" reaches " \
                      "this test's mock of 'hw1/gpio.h' and not the real header#{where}."
            return [message, Verbosity::NORMAL, LogLabels::NOTICE, { cause: [:header_copy, 'test/a_test.c', header] }]
          end

          it "names each copy that the .d file of the compile that worked names, and why it was made" do
            text = "#include \"../hw1/gpio.h\"\n"
            @files.merge!( 'hw3/up.h' => text, './hw3/up.h' => text, 'mocks/hw3/../hw1/gpio.h' => '', 'hw1/gpio.h' => '' )
            @testable.search_paths = %w[mocks/hw1 mocks/hw2 mocks/hw3 hw1 hw2 hw3]
            allow(@quote_include_isolator).to receive(:copies_named) { |isolation, path| path == 'build/deps.isolated_retry' ? isolation.copies.keys : [] }
            compile( 'test/a_test.c', [nil, './hw3/up.h', *near], [nil, 'mocks/hw1/gpio.h'] )

            expect( @notices ).to eq( [notice( 'hw3/up.h', '../hw1/gpio.h', '' ), notice( 'hw1/near.h', 'gpio.h', ' beside it' )] )
          end

          it "asks for no names where the test has no copies" do
            expect(@quote_include_isolator).not_to receive(:copies_named)
            compile( 'test/a_test.c', nil )
          end

          it "names those another source read, unless it fails" do
            @testable.header_isolation = isolation_in( 'copies1', 'hw1/near.h' )
            @testable.header_isolation.reasons = { 'hw1/near.h' => near_bypass }
            allow(@quote_include_isolator).to receive(:copies_named) { |isolation, path| path == 'build/deps' ? isolation.copies.keys : [] }
            compile( 'src/other.c', [failure( 'first' ), 'mocks/hw1/gpio.h'], failure( 'second' ) )
            expect( @notices ).to be_empty

            compile( 'src/other.c', [nil, 'mocks/hw1/gpio.h'] )
            expect( @notices ).to eq( [notice( 'hw1/near.h', 'gpio.h', ' beside it' )] )
          end
        end
      end
    end

    # The isolation directory takes a new name every build. A later object's staleness
    # weighs the isolated originals in its place, so an unchanged rebuild compiles nothing.
    context "an object compiled after its test's header isolation" do
      let(:isolation) do
        QuoteIncludeIsolator::Isolation.new(
          'build/test/out/a_test/d1', { '/project/library/driverlib.h' => 'build/test/out/a_test/d1/driverlib.h' }
        )
      end

      before(:each) do
        allow(@configurator).to receive(:test_build_use_assembly).and_return( true )
        allow(@configurator).to receive(:collection_paths_support).and_return( [] )
        allow(@generator).to receive(:generate_object_file_c)
        allow(@generator).to receive(:generate_object_file_asm)
        allow(@quote_include_isolator).to receive(:restore_dependencies).and_return( [] )

        @state.testables[:a_test].filepath         = 'test/a_test.c'
        @state.testables[:a_test].search_paths     = ['build/test/out/a_test/d1', 'test/support']
        @state.testables[:a_test].header_isolation = isolation
      end

      def compile(source)
        @executor.send(
          :compile_test_component,
          :context => :test, :test => :a_test, :source => source, :object => 'build/other.o', :state => @state
        )
      end

      # The test file's own compile may have been skipped, and written none
      it "writes the header copies before the compile of a C source" do
        expect(@quote_include_isolator).to receive(:write_copies).with( isolation ).ordered
        expect(@generator).to receive(:generate_object_file_c).ordered

        compile( 'src/other.c' )
      end

      # A mock answers C calls alone, and an assembler can reject what CMock wrote
      it "assembles with the headers as they stand" do
        expect(@dependinator).to receive(:register).with( 'build/other.o', files: ['src/start.asm'], meta: hash_including( search_paths: ['test/support'] ) ) do |_, meta:, **|
          expect( meta ).to_not have_key( :isolated )
        end
        expect(@generator).to receive(:generate_object_file_asm).with( hash_including( search_paths: ['test/support'] ) )
        expect(@quote_include_isolator).to_not receive(:write_copies)

        compile( 'src/start.asm' )
      end

      it "assembles under the doctor's attention, and raises a failure" do
        failed = ShellException.new( shell_result: { output: 'no header' }, name: 'assembler' )
        allow(@generator).to receive(:generate_object_file_asm).and_raise( failed )

        expect { compile( 'src/start.asm' ) }.to raise_error( failed )
        expect( @build_step_doctor ).to have_received( :attend ).with(
          step: :assemble, inputs: hash_including( source: 'src/start.asm', object: 'build/other.o', search_paths: ['test/support'], testable: @state.testables[:a_test] )
        )
      end

      it "writes no header copies for an object that is up to date, or a source that searches none" do
        compile( File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE ) )
        allow(@dependinator).to receive(:stale?).and_return( false )
        compile( 'src/other.c' )

        expect( @quote_include_isolator ).to_not have_received( :write_copies )
      end

      it "registers the isolated originals in place of the isolation directory" do
        expect(@dependinator).to receive(:register).with(
          'build/other.o', files: ['src/other.c'],
          meta: hash_including( search_paths: ['test/support'], isolated: ['/project/library/driverlib.h'] )
        )

        compile( 'src/other.c' )
      end

      it "leaves the isolation out of an object whose search paths never held it" do
        expect(@dependinator).to receive(:register) do |_object, meta:, **|
          expect( meta ).not_to have_key( :isolated )
        end

        compile( File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE ) )
      end

      # A runner calls no mocked function, whatever headers it reads
      { 'src/other.c' => 1, 'build/runner.c' => 0 }.each do |source, notices|
        it "says #{notices.zero? ? 'nothing' : 'once'} of the copy that #{source} read" do
          copy = 'build/test/out/a_test/d1/driverlib.h'
          isolation.reasons = { '/project/library/driverlib.h' => HeaderCopySelection::Bypass.new( text: 'gpio.h', mocked: '/project/library/gpio.h' ) }
          testable = @state.testables[:a_test]
          testable.runner = TestInvokerTypes::RunnerInfo.new( output_filepath: 'build/runner.c' )
          testable.paths  = { mocks: 'mocks' }
          testable.mocks  = { gpio: TestInvokerTypes::MockDetails.new( name: 'gpio', path: 'library', source: '/project/library/gpio.h', input: '/project/library/gpio.h', partial: false ) }
          allow(@configurator).to receive(:test_build_use_assembly).and_return( false )
          allow(@quote_include_isolator).to receive(:copies_named).with( isolation, 'build/deps' ).and_return( ['/project/library/driverlib.h'] )
          allow(@file_wrapper).to receive(:read).with( 'build/deps' ).and_return( '' )
          allow(@gcc_dependency_parser).to receive(:parse).and_return( { 'build/other.o' => [copy, 'mocks/library/gpio.h'] } )

          expect(@loginator).to receive(:log_once).exactly( notices ).times.with( a_string_including( "a copy of '/project/library/driverlib.h'" ), Verbosity::NORMAL, LogLabels::NOTICE, cause: anything )
          compile( source )
        end
      end

      it "restores the dependency file to the originals before registering it" do
        allow(@file_wrapper).to receive(:exist_with_retry?).with( 'build/deps' ).and_return( true )

        expect(@quote_include_isolator).to receive(:restore_dependencies).with( isolation, 'build/deps' ).ordered.and_return( [] )
        expect(@dependinator).to receive(:register_gcc_deps_file).with( 'build/deps' ).ordered

        compile( 'src/other.c' )
      end
    end
  end

  context "#header_copies_by_step" do
    # `src/drivers/foo.h` is mocked. Its copy stands in the test's mock root.
    before(:each) do
      @files = { 'build/deps' => '', 'mocks/drivers/foo.h' => '', 'src/drivers/foo.h' => '' }
      allow(@file_wrapper).to receive(:exist?) { |path| @files.key?( path.delete_prefix( './' ) ) }
      allow(@file_wrapper).to receive(:read) { |path| @files.fetch( path.delete_prefix( './' ) ) }
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )

      @testable = TestInvokerTypes::Testable.new(
        name: 'a_test', filepath: 'test/a_test.c', search_paths: %w[mocks mocks/drivers src/drivers],
        paths: { build: 'build/test/out/a_test', mocks: 'mocks' },
        mocks: { mock_foo: mock_of( 'src/drivers/foo.h' ) }
      )
    end

    def mock_of(header, partial: false)
      return TestInvokerTypes::MockDetails.new(
        name: "mock_#{File.basename( header, '.h' )}", path: File.basename( File.dirname( header ) ), source: header, input: header, partial: partial
      )
    end

    def bypass(text, mocked, searched, **more)
      return HeaderCopySelection::Bypass.new( text: text, mocked: mocked, searched: searched, leaves_bodies_out: !text.nil?, near: true, astray: false, **more )
    end

    # What each step copies where the test's compile read `files`, each with its text
    def copies(files)
      @files.merge!( files.transform_keys { |path| path.tr( '\\', '/' ).delete_prefix( './' ) } )
      allow(@gcc_dependency_parser).to receive(:parse).and_return( { 'a.o' => ['test/a_test.c', *files.keys] } )
      return @executor.send( :header_copies_by_step, @testable, 'build/deps' )
    end

    let(:foo)    { { 'src/drivers/foo.h' => '' } }
    let(:helper) { { 'src/drivers/helper.h' => %(#include "foo.h"\n) } }

    it "copies a header that names the mocked one beside it, and says how, at every step" do
      copied = { 'src/drivers/helper.h' => bypass( 'foo.h', 'src/drivers/foo.h', 'helper.h' ) }
      expect( copies( { **foo, **helper } ) ).to eq( every_copy: copied, near_copies: copied, near_copies_by_name: copied )
    end

    # The mock's copy then says what the header does, and a copy could only do harm
    it "copies only a header right beside the mocked one where a guard is shared and the mock's copy has every body" do
      traits = ->(*given) { allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( HeaderLookup::MockCopyTraits.new( *given ) ) }
      apart  = { 'src/board/board.h' => %(#include "../drivers/foo.h"\n) }
      @testable.search_paths << 'src/board'
      @files['mocks/drivers/../drivers/foo.h'] = ''

      traits.call( false, true )
      expect( copies( { **foo, **helper, **apart } ).values.map( &:keys ) ).to eq( [['src/drivers/helper.h']] * 3 )

      traits.call( false, false )
      expect( copies( { **foo, **helper, **apart } )[:every_copy].transform_values( &:leaves_bodies_out ) ).to eq( 'src/drivers/helper.h' => false, 'src/board/board.h' => false )
      expect( @quote_include_isolator ).to have_received( :mock_copy_traits ).with( header: 'src/drivers/foo.h', input: 'src/drivers/foo.h', copy: 'mocks/drivers/foo.h' ).at_least( :once )
    end

    it "never reads the dependency file of a test that mocks nothing" do
      @testable.mocks = {}
      expect(@file_wrapper).not_to receive(:read)

      expect( @executor.send( :header_copies_by_step, @testable, 'build/deps' ) ).to eq( {} )
    end

    it "copies nothing where the compile never read the real mocked header" do
      expect( copies( helper ) ).to eq( {} )
    end

    # Most projects keep many headers in one directory, and few of them include the mocked one
    { 'that does not include the mocked one' => "#include <stdint.h>\n",
      'that names it in angle brackets' => "#include <foo.h>\n" }.each do |what, text|
      it "leaves a header beside it alone #{what}" do
        expect( copies( { **foo, 'src/drivers/helper.h' => text } ).values ).to all( be_empty )
      end
    end

    it "leaves alone the test file, and a mocked header beside another" do
      @testable.filepath = 'src/drivers/test_foo.c'
      @testable.mocks[:mock_bar] = mock_of( 'src/drivers/bar.h' )
      read = { **foo, 'src/drivers/test_foo.c' => %(#include "foo.h"\n), 'src/drivers/bar.h' => %(#include "foo.h"\n) }

      expect( copies( read ).values ).to all( be_empty )
    end

    # A mock's copy, or a source beside it, may have only that name to find it by
    { "the search paths don't find" => [%w[mocks mocks/drivers], %(#include "foo.h"\n), 'foo.h'],
      'names the mocked one in a comment' => [%w[mocks mocks/drivers src/drivers], %(// #include "foo.h"\n), nil],
      'reaches the mocked one by a path that no mock answers' => [%w[mocks mocks/drivers src/drivers], %(#include "../drivers/foo.h"\n), nil] }.each do |what, (paths, text, past)|
      it "has the copy of a near header that #{what} answer to its filename alone" do
        @testable.search_paths = paths
        near = { 'src/drivers/helper.h' => bypass( past, 'src/drivers/foo.h', nil ) }

        expect( copies( { **foo, 'src/drivers/helper.h' => text } ) ).to eq( every_copy: near, near_copies: near, near_copies_by_name: near )
        expect( copies( { **foo, './src/drivers/helper.h' => text } ).values ).to all( be_empty ) if past.nil? or paths.length < 3
      end
    end

    # The mock's copy of foo.h wants the port.h beside foo.h, and would read the one in `lib`
    it "keeps a near header's copy off the search paths where it could lead to another file than the mocked header's neighbor" do
      @testable.search_paths = %w[mocks mocks/drivers lib src/drivers]
      port = %(#include "port.h"\n)
      @files['mocks/drivers/foo.h'] = port
      @files['lib/port.h'] = ''
      read = { 'src/drivers/foo.h' => port, 'src/drivers/port.h' => '', **helper }

      expect( copies( read )[:near_copies] ).to eq( 'src/drivers/helper.h' => bypass( 'foo.h', 'src/drivers/foo.h', nil ) )
    end

    # Of two copies with one filename, the last answers to it
    it "puts near headers in the order of the test's mocks, by the first mocked header each names" do
      @testable.mocks = { bar: mock_of( 'src/board/bar.h' ), foo: mock_of( 'src/drivers/foo.h' ), baz: mock_of( 'src/board/baz.h' ) }
      %w[mocks/board/bar.h mocks/board/baz.h].each { |path| @files[path] = '' }
      read = { **foo, **helper, 'src/board/bar.h' => '', 'src/board/baz.h' => '', 'src/board/util.h' => %(#include "bar.h"\n) }

      expect( copies( read )[:near_copies].keys ).to eq( %w[src/board/util.h src/drivers/helper.h] )
      expect( copies( { **read, 'src/board/util.h' => %(#include "bar.h"\n#include "baz.h"\n) } )[:near_copies].keys ).to eq( %w[src/board/util.h src/drivers/helper.h] )
    end

    # The compile reads them the other way round
    it "keeps near headers in the order of the test's mocks at every step, though the compile listed them in another" do
      @testable.search_paths = %w[mocks mocks/drivers mocks/board src/drivers src/board]
      @testable.mocks[:bar]  = mock_of( 'src/board/bar.h' )
      @files['mocks/board/bar.h'] = ''
      read = { 'src/board/bar.h' => '', 'src/board/helper.h' => %(#include "bar.h"\n), **foo, **helper }

      expect( copies( read ).values.map( &:keys ) ).to eq( [%w[src/drivers/helper.h src/board/helper.h]] * 3 )
    end

    # `#pragma once` takes a copy and its original for two headers, so a test can need to meet one alone
    it "leaves the filename as the only way to a near copy at the last step" do
      @testable.search_paths = %w[mocks mocks/drivers src src/drivers]
      steps = copies( { **foo, **helper } )

      expect( steps.values.map { |headers| headers.values.map( &:searched ) } ).to eq( [['drivers/helper.h'], ['drivers/helper.h'], [nil]] )
      expect( @executor.send( :steps_that_copy, TestBuildExecutor::COPY_STEPS, steps ).map( &:first ) ).to eq( %i[near_copies near_copies_by_name] )
    end

    # top.h names mid.h, and that names helper.h, whose copy could lead to `lib/port.h` through the
    # mock's copy of foo.h. A near copy names every copy beside it, and so leads wherever helper.h does.
    # bar.h has no such neighbor, and neither has the header that names it alone.
    { 'src/drivers' => ['one.h'], 'src' => ['drivers/one.h'] }.each do |dir, searched|
      it "keeps the headers that could lead to a wrong file to their filenames, where the search path is #{dir}" do
        @testable.search_paths = ['mocks', 'mocks/drivers', 'lib', dir]
        @testable.mocks[:bar]  = mock_of( 'src/drivers/bar.h' )
        port = %(#include "port.h"\n)
        @files.merge!( 'mocks/drivers/foo.h' => port, 'lib/port.h' => '', 'mocks/drivers/bar.h' => '' )
        read  = { 'src/drivers/foo.h' => port, 'src/drivers/port.h' => '', **helper, 'src/drivers/bar.h' => '', 'src/drivers/one.h' => %(#include "bar.h"\n),
                  'src/drivers/mid.h' => %(#include "bar.h"\n#include "helper.h"\n), 'src/drivers/top.h' => %(#include "bar.h"\n#include "mid.h"\n) }

        expect( copies( read )[:near_copies].values.filter_map( &:searched ) ).to eq( searched )
      end
    end

    # Only the copy of a header that isn't near heeds the mark, and a step with none has no use for it
    { 'where a header that is not near names it' => %(#include "helper.h"\n), 'but not where none does' => '' }.each do |where, leading|
      it "marks a near copy that could lead astray #{where}" do
        @testable.search_paths = %w[mocks mocks/drivers lib src/drivers]
        @testable.mocks[:bar]  = mock_of( 'src/drivers/bar.h' )
        port = %(#include "port.h"\n)
        @files.merge!( 'mocks/drivers/foo.h' => port, 'lib/port.h' => '', 'mocks/drivers/bar.h' => '' )
        read = { 'src/drivers/foo.h' => port, 'src/drivers/port.h' => '', **helper, 'src/drivers/bar.h' => '',
                 './src/drivers/top.h' => %(#{leading}#include "bar.h"\n), 'src/drivers/one.h' => %(#include "bar.h"\n) }

        steps  = copies( read )
        marked = steps.transform_values { |headers| headers.select { |_, bypass| bypass.astray }.keys }
        expect( steps[:every_copy].keys ).to include( './src/drivers/top.h' )
        expect( marked ).to eq( every_copy: leading.empty? ? [] : ['src/drivers/helper.h'], near_copies: [], near_copies_by_name: [] )
      end
    end

    # One header can reach the mocked one by `./foo.h`, and the compiler lists both paths
    it "takes a header as near where any path the compile listed for the mocked one is spelled alike" do
      expect( copies( { './src/drivers/foo.h' => '', **foo, **helper } )[:near_copies].keys ).to eq( ['src/drivers/helper.h'] )
    end

    # The test reads another of each name in `lib`, so the search paths find no copy. The copy of
    # board.h names helper.h beside its original, and that one's copy names next.h.
    { %(#include "helper.h"\n) => %w[./src/drivers/next.h ./src/drivers/helper.h src/drivers/board.h], '' => %w[src/drivers/board.h] }.each do |leading, copied|
      it "copies headers whose names the test reads elsewhere #{leading.empty? ? 'only where' : 'where'} another copy leads to them" do
        @testable.search_paths = %w[mocks mocks/drivers lib src/drivers]
        read = {
          **foo, './src/drivers/next.h' => %(#include "foo.h"\n), './src/drivers/helper.h' => %(#include "next.h"\n#include "foo.h"\n),
          'src/drivers/board.h' => %(#{leading}#include "foo.h"\n), 'lib/helper.h' => '', 'lib/next.h' => ''
        }

        expect( copies( read )[:every_copy].keys ).to eq( copied )
      end
    end

    # A compile with copies can reach further headers, so the test asks again with those in place
    it "picks the same headers while a test's copies are on its search paths" do
      before = copies( { **foo, **helper } )
      @testable.header_isolation = isolation_in( 'copies', 'src/drivers/helper.h' )
      @testable.search_paths     = ['copies', *@testable.search_paths]
      @files['copies/helper.h']  = %(#include "foo.h"\n)

      expect( copies( { **foo, **helper } ) ).to eq( before )
      expect( before[:near_copies]['src/drivers/helper.h'].searched ).to eq( 'helper.h' )
    end

    it "knows a header by any spelling, and copies it once" do
      copied = copies( { './src/drivers/../drivers/foo.h' => '', './src/drivers/helper.h' => %(#include "foo.h"\n), File.expand_path( 'src/drivers/helper.h' ) => '' } )
      expect( copied[:every_copy].keys ).to eq( ['./src/drivers/helper.h'] )
    end

    # Clang writes them there
    it "reads a `\\` in the dependency file as a separator on Windows" do
      stub_const( 'ProjectPaths::WINDOWS', true )
      expect( copies( { 'src\\drivers\\foo.h' => '', 'src\\drivers\\helper.h' => %(#include "foo.h"\n) } )[:every_copy].keys ).to eq( ['src/drivers/helper.h'] )
    end

    # Of the two, only the last mocked has a copy beside it that takes a filename for its own
    it "copies beside each of two mocked headers of one filename" do
      @testable.mocks[:other] = mock_of( 'src/board/foo.h' )
      @testable.search_paths  = %w[mocks/drivers mocks/board src/drivers src/board]
      @files['mocks/board/foo.h'] = ''
      copied = copies( { **foo, **helper, 'src/board/foo.h' => '', 'src/board/near.h' => %(#include "foo.h"\n) } )

      expect( copied[:every_copy] ).to eq(
        'src/drivers/helper.h' => bypass( 'foo.h', 'src/drivers/foo.h', 'helper.h', near: nil, astray: nil ), 'src/board/near.h' => bypass( 'foo.h', 'src/board/foo.h', 'near.h' )
      )
    end

    it "leaves the filename alone beside a mocked header whose own filename a later one has, though the compile reads the first only" do
      traits = HeaderLookup::MockCopyTraits.new( false, true )
      allow(@quote_include_isolator).to receive(:mock_copy_traits).and_return( traits )
      @testable.mocks[:other] = mock_of( 'src/board/foo.h' )

      expect( copies( { **foo, **helper } ) ).to eq( every_copy: {}, near_copies: {}, near_copies_by_name: {} )
    end

    # Two of the three name foo.h, whose mock's copy holds every body. Preprocessed, that copy can
    # lack a default that foo.h takes from the files around it.
    { "gains nothing, where CMock read the header itself" => [false, %w[drivers/one.h drivers/two.h]], 'is worse than the header' => [true, %w[drivers/one.h]] }.each do |what, (preprocessed, searched)|
      it "weighs each mock's copy that a near copy reads before it answers to a longer path, where one #{what}" do
        @testable.search_paths = %w[mocks mocks/drivers src]
        allow(@quote_include_isolator).to receive(:mock_copy_traits) { |header:, **| HeaderLookup::MockCopyTraits.new( header.end_with?( 'bar.h' ), true, preprocessed ) }
        @testable.mocks[:bar] = mock_of( 'src/drivers/bar.h' )
        @files['mocks/drivers/bar.h'] = ''
        read = { **foo, **helper, 'src/drivers/bar.h' => '', 'src/drivers/one.h' => %(#include "bar.h"\n), 'src/drivers/two.h' => %(#include "bar.h"\n#include "foo.h"\n) }

        near = copies( read )[:near_copies]
        expect( near.keys ).to match_array( %w[src/drivers/helper.h src/drivers/one.h src/drivers/two.h] )
        expect( near.values.filter_map( &:searched ) ).to match_array( searched )
      end
    end

    # Those can share a compile with their originals, so a step back leaves them out
    context "with a header that isn't one of those near a mocked one" do
      { 'reached by another spelling' => { 'src/drivers/foo.h' => '', './src/drivers/helper.h' => %(#include "foo.h"\n) },
        'in another directory' => { 'src/drivers/foo.h' => '', 'src/board/helper.h' => %(#include "../drivers/foo.h"\n) } }.each do |what, read|
        it "copies a header #{what} at the first step alone" do
          # The mock's copy answers the climbing text through this one
          @testable.search_paths = %w[mocks mocks/drivers src/drivers src/board mocks/board]
          @files['mocks/board/../drivers/foo.h'] = ''
          steps = copies( read )

          expect( steps[:every_copy].keys ).to eq( [read.keys.last] )
          expect( steps[:near_copies] ).to be_empty
        end
      end

      # The test would read `lib/port.h` through the mock's copy. A near one is copied all the same.
      it "leaves out one that would lead to another file of the name of the mocked header's neighbor" do
        @testable.search_paths = %w[mocks mocks/drivers lib src/drivers]
        port = %(#include "port.h"\n)
        @files['mocks/drivers/foo.h'] = port
        @files['lib/port.h'] = ''
        read = { 'src/drivers/foo.h' => port, 'src/drivers/port.h' => '', './src/drivers/helper.h' => %(#include "foo.h"\n), 'src/drivers/near.h' => %(#include "foo.h"\n) }

        expect( copies( read ).values.map( &:keys ) ).to eq( [['src/drivers/near.h']] * 3 )
      end

      # Its copy would lead to the mocks' copies of both
      it "leaves out one of whose mocked headers any would mislead it" do
        @testable.search_paths = %w[mocks mocks/drivers mocks/board lib src/drivers src/app]
        @testable.mocks[:bar]  = mock_of( 'src/board/bar.h' )
        port = %(#include "port.h"\n)
        @files.merge!( 'mocks/drivers/../drivers/foo.h' => '', 'mocks/board/../board/bar.h' => port, 'mocks/board/bar.h' => port, 'lib/port.h' => '' )
        read = { **foo, 'src/board/bar.h' => port, 'src/board/port.h' => '' }
        both = %(#include "../drivers/foo.h"\n#include "../board/bar.h"\n)

        expect( copies( { **read, 'src/app/helper.h' => both.lines.first } )[:every_copy].keys ).to eq( ['src/app/helper.h'] )
        expect( copies( { **read, 'src/app/next.h' => both } )[:every_copy] ).to be_empty
      end

      # Its mock's copy finds what the macro names in `lib`, and the mocked header beside itself
      it "leaves out one that names a mocked header with an #include that a macro names, where that could mislead" do
        @testable.search_paths = %w[mocks mocks/drivers lib src/drivers]
        read = { 'src/drivers/foo.h' => %(#define NEXT "port.h"\n#include NEXT\n), 'src/drivers/port.h' => '', './src/drivers/helper.h' => %(#include "foo.h"\n) }
        expect( copies( read )[:every_copy].keys ).to eq( ['./src/drivers/helper.h'] )

        @testable.search_paths = %w[mocks mocks/drivers lib src/drivers .]
        @files['lib/port.h'] = ''
        expect( copies( read )[:every_copy] ).to be_empty
      end

      # A copy elsewhere may not find what a macro names
      it "leaves out one with an #include that a macro names, which a near one may have" do
        text = %(#include "foo.h"\n#include BOARD\n)
        expect( copies( { **foo, './src/drivers/helper.h' => text } ).values ).to all( be_empty )
        expect( copies( { **foo, 'src/drivers/helper.h' => text } ).values.map( &:keys ) ).to eq( [%w[src/drivers/helper.h]] * 3 )
      end
    end

    it "copies nothing for a mock's generated Partial header" do
      @testable.mocks = { mock_foo: mock_of( 'src/drivers/foo.h', partial: true ) }
      expect( copies( { **foo, **helper } ) ).to eq( {} )
    end

    it "looks past a header that needs no copy" do
      copied = copies( { **foo, 'src/drivers/plain.h' => '', **helper } )
      expect( copied.values.map( &:keys ) ).to eq( [%w[src/drivers/helper.h]] * 3 )
    end

    it "copies nothing for a mocked header the compile never read, though it read another" do
      @testable.mocks[:bar] = mock_of( 'src/drivers/bar.h' )
      %w[src/drivers/bar.h mocks/drivers/bar.h].each { |path| @files[path] = '' }
      expect( copies( { **foo, 'src/drivers/helper.h' => %(#include "bar.h"\n) } ).values ).to all( be_empty )
    end

    # CMock can read a preprocessed file in a header's place
    it "compares each mocked header with what its own mock read and wrote" do
      @testable.mocks[:bar] = mock_of( 'src/drivers/bar.h' ).tap { |mock| mock.input = 'pre/bar.h' }
      @files['mocks/drivers/bar.h'] = ''
      copies( { **foo, **helper, 'src/drivers/bar.h' => '', 'src/drivers/near.h' => %(#include "bar.h"\n) } )

      %w[src/drivers/foo.h pre/bar.h].each do |input|
        expected = { header: "src/drivers/#{File.basename( input )}", input: input, copy: "mocks/drivers/#{File.basename( input )}" }
        expect( @quote_include_isolator ).to have_received( :mock_copy_traits ).with( expected ).at_least( :once )
      end
    end

    it "takes a header as near only where the mocked one is spelled alike" do
      steps = copies( { './src/drivers/foo.h' => '', **helper } )
      expect( steps.transform_values( &:keys ) ).to eq( every_copy: ['src/drivers/helper.h'], near_copies: [], near_copies_by_name: [] )
    end

    # Giving up its copy would lose the body of either
    it "says that a body is left out where any mocked header it reaches has one" do
      @testable.mocks[:bar] = mock_of( 'src/drivers/bar.h' )
      %w[src/drivers/bar.h mocks/drivers/bar.h].each { |path| @files[path] = '' }
      allow(@quote_include_isolator).to receive(:mock_copy_traits) { |header:, **| HeaderLookup::MockCopyTraits.new( header.end_with?( 'foo.h' ), true ) }
      copied = copies( { **foo, 'src/drivers/bar.h' => '', 'src/drivers/helper.h' => %(#include "bar.h"\n#include "foo.h"\n) } )

      expect( copied[:near_copies]['src/drivers/helper.h'].leaves_bodies_out ).to be true
    end

    it "gives the #include of the near mocked header as the reason, ahead of another's" do
      @testable.mocks[:bar]  = mock_of( 'src/board/bar.h' )
      @testable.search_paths = %w[mocks mocks/drivers mocks/board src/drivers src/board]
      %w[mocks/board/bar.h mocks/drivers/../board/bar.h].each { |path| @files[path] = '' }
      read = { **foo, 'src/board/bar.h' => '', 'src/drivers/helper.h' => %(#include "../board/bar.h"\n#include "foo.h"\n) }

      expect( copies( read ).values ).to eq( [{ 'src/drivers/helper.h' => bypass( 'foo.h', 'src/drivers/foo.h', 'helper.h' ) }] * 3 )
    end

    it "counts no Partial mock, and no mock without a header, among the mocks that write copies" do
      @testable.mocks.merge!( part: mock_of( 'src/drivers/part.h', partial: true ), none: TestInvokerTypes::MockDetails.new( name: 'none', partial: false ) )
      expect( @executor.send( :mock_copies, @testable ) ).to eq( ListedPath.place( 'src/drivers/foo.h' ) => 'mocks/drivers/foo.h' )
    end

    it "keeps a `\\` in a filename where it separates nothing" do
      stub_const( 'ProjectPaths::WINDOWS', false )
      allow(@gcc_dependency_parser).to receive(:parse).and_return( { 'a.o' => ['src/a\\b.h'] } )
      expect( @executor.send( :listed_dependencies, 'build/deps' ).values ).to eq( ['src/a\\b.h'] )
    end

    # CMock then writes no copy of its own, so the real header would be read all the same
    it "copies nothing when inline handling excludes inline functions" do
      allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude )
      expect( copies( { **foo, **helper } ) ).to eq( {} )
    end

    # A Partial writes no file under its module header's name either
    it "copies nothing beside a Partialized header" do
      @testable.mocks    = {}
      @testable.partials = TestInvokerTypes::TestablePartials.new(
        configs: { foo: double( "PartialConfig", header: double( "HeaderFile", filepath: 'src/drivers/foo.h' ) ) }, tests: [], mocks: []
      )
      expect( copies( { **foo, **helper } ) ).to eq( {} )
    end
  end

  context "#stage_build_objects" do
    before(:each) do
      stub_batchinator_exec()

      allow(@file_finder).to receive(:find_build_input_file).and_return( 'src/foo.c' )
      allow(@file_wrapper).to receive(:extname).and_return( '.c' )
      allow(@configurator).to receive(:test_build_use_assembly).and_return( false )

      @testable = TestInvokerTypes::Testable.new(
        :name              => 'a_test',
        :compile_defines   => [], :search_paths => [], :compile_flags => []
      )
      @state = TestInvokerTypes::PipelineState.new(
        :testables   => { :a_test => @testable },
        :objects_list => [ TestInvokerTypes::ObjectWork.new( test: :a_test, obj: 'build/foo.o' ) ],
        :lock => Mutex.new, :context => :test, :options => []
      )
    end

    it "logs a summary line stating how many objects were recalled from cache" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping compilation for 1 object (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping compilation for 1 object (nothing changed)..." )
      @executor.stage_build_objects( @state )
    end

    it "logs no summary line when every object needed compiling" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_object_file_c)

      expect(@loginator).to_not receive(:log).with( /Skipping compilation/ )

      @executor.stage_build_objects( @state )
    end

    # A test's own file compiles in a batch fully completed before any other object
    # starts -- any search-path fix-up sibling isolation makes during that first
    # compile needs to be visible to every other object in the same test's build,
    # and parallel compilation gives no other guarantee that it lands before them.
    it "compiles the test's own file fully before any other object in the same test begins" do
      @testable.filepath = 'test/a_test.c'
      @testable.paths    = { build: 'build/test/out/a_test' }

      @state.objects_list = [
        TestInvokerTypes::ObjectWork.new( test: :a_test, obj: 'build/other.o' ),
        TestInvokerTypes::ObjectWork.new( test: :a_test, obj: 'build/a_test.o' )
      ]

      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'build/other.o', context: :test, test: :a_test ).and_return( 'src/other.c' )
      allow(@file_finder).to receive(:find_build_input_file)
        .with( filepath: 'build/a_test.o', context: :test, test: :a_test ).and_return( 'test/a_test.c' )

      order = []
      allow(@generator).to receive(:generate_object_file_c) do |**args|
        order << args[:source]
      end

      @executor.stage_build_objects( @state )

      expect( order ).to eq( ['test/a_test.c', 'src/other.c'] )
    end

    it "removes a testable's isolated headers directory once, after both batches complete" do
      @testable.header_isolation = isolation_in( 'build/test/out/a_test/isolated_headers/xyz' )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@quote_include_isolator).to receive(:release).with( 'build/test/out/a_test/isolated_headers/xyz' ).once

      @executor.stage_build_objects( @state )
    end

    it "removes a testable's isolated headers directory when a compile fails" do
      @testable.header_isolation = isolation_in( 'build/test/out/a_test/isolated_headers/xyz' )
      allow(@generator).to receive(:generate_object_file_c).and_raise(
        ShellException.new( shell_result: { output: 'error' }, name: 'compiler' )
      )

      expect(@quote_include_isolator).to receive(:release).with( 'build/test/out/a_test/isolated_headers/xyz' ).once

      expect { @executor.stage_build_objects( @state ) }.to raise_error( ShellException )
    end

    it "attempts no cleanup for a testable that never isolated anything" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@quote_include_isolator).to_not receive(:release)

      @executor.stage_build_objects( @state )
    end
  end

  context "#stage_build_executables" do
    before(:each) do
      stub_batchinator_exec()

      allow(@configurator).to receive(:project_config_hash).and_return( {} )
      allow(@file_path_utils).to receive(:form_test_build_map_filepath).and_return( 'build/map' )

      allow(@generator).to receive(:generate_test_executable_manifest)

      @testable = TestInvokerTypes::Testable.new(
        :name       => 'a_test',
        :filepath   => 'test/a_test.c',
        :objects    => ['build/foo.o'],
        :executable => 'build/a_test.out',
        :link_flags => [],
        :paths      => { :build => 'build/test' }
      )
      @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :lock => Mutex.new, :context => :test, :options => [] )
    end

    it "links and marks the executable fresh, and records that it was rebuilt, when the dependency tracker reports it stale" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      expect(@generator).to receive(:generate_executable_file)
      expect(@dependinator).to receive(:mark_fresh).with('build/a_test.out')

      @executor.stage_build_executables( @state )

      expect( @testable.executable_rebuilt ).to be(true)
    end

    it "skips linking and records that it was not rebuilt when the dependency tracker reports it unchanged" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      expect(@generator).to_not receive(:generate_executable_file)
      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.stage_build_executables( @state )

      expect( @testable.executable_rebuilt ).to be(false)
    end

    # An executable linked by an earlier build still needs its manifest
    it "provides each executable its manifest, whether linked or skipped" do
      allow(@generator).to receive(:generate_executable_file)

      [true, false].each do |stale|
        allow(@dependinator).to receive(:stale?).and_return( stale )
        expect(@generator).to receive(:generate_test_executable_manifest).with( executable: 'build/a_test.out', test_filepath: 'test/a_test.c' )

        @executor.stage_build_executables( @state )
      end
    end

    it "resolves the link tool/flags through pre_test_link_register before registering staleness meta, and uses the resolved values for the real link" do
      allow(@dependinator).to receive(:stale?).and_return( true )

      swapped_tool = { name: 'fake bullseye linker' }
      allow(@plugin_manager).to receive(:pre_test_link_register) do |arg_hash|
        arg_hash[:tool] = swapped_tool
      end

      expect(@dependinator).to receive(:register).with(
        'build/a_test.out',
        files: ['build/foo.o'],
        meta:  hash_including( tools: [swapped_tool] )
      )
      expect(@generator).to receive(:generate_executable_file) do |tool, *_rest|
        expect( tool ).to eq( swapped_tool )
      end

      @executor.stage_build_executables( @state )
    end

    it "registers the configured test linker tool as meta, alongside link flags and library arguments" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@dependinator).to receive(:register).with(
        'build/a_test.out',
        files: ['build/foo.o'],
        meta:  { flags: [], lib_args: [], lib_paths: [], tools: [@tools_test_linker], objects: ['build/foo.o'], libraries: [] }
      )

      @executor.stage_build_executables( @state )
    end

    # Stage 14 records the originals' objects by their sources. A long source root is shortened
    # in the build tree, so an object's own path can't say whether it is an original.
    it "leaves out of the link exactly the originals' objects stage 14 recorded, whatever their paths" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      original = 'build/test/out/a_test/_t_/_drivers_B0D837B0/uart/config.o'
      @testable.objects          = ['build/foo.o', original]
      @testable.original_objects = [original]

      expect(@dependinator).to receive(:register).with( 'build/a_test.out', files: ['build/foo.o'], meta: hash_including( objects: ['build/foo.o'] ) )

      @executor.stage_build_executables( @state )
    end

    it "links every object of a test with no Partial originals" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      @testable.original_objects = []

      expect(@dependinator).to receive(:register).with( 'build/a_test.out', files: ['build/foo.o'], meta: hash_including( objects: ['build/foo.o'] ) )

      @executor.stage_build_executables( @state )
    end

    # GH #1368: a library rebuilt under the same name changed nothing a link registered
    it "registers the library files its libraries resolve to, as files and as meta" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      allow(@configurator).to receive(:project_config_hash).and_return( { libraries_test: ['x'] } )
      stub_const( 'LIBRARIES_SYSTEM', ['m', 'fusion'] )

      expect(@library_resolver).to receive(:link_files).with( ['x', 'm', 'fusion'] ).and_return( ['vendor/lib/libx.a', 'build/deps/libfusion.so.1'] )
      expect(@dependinator).to receive(:register).with(
        'build/a_test.out',
        files: ['build/foo.o', 'vendor/lib/libx.a', 'build/deps/libfusion.so.1'],
        meta:  hash_including( libraries: ['vendor/lib/libx.a', 'build/deps/libfusion.so.1'] )
      )

      @executor.stage_build_executables( @state )
    end

    # Staleness checks only the objects registered this build, so an object dropped from the
    # link changes nothing they see. The list itself, as meta, does change (a source deleted,
    # excluded, or moved out of the configured paths).
    it "registers the objects it links as meta, as a plain list" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      @testable.objects = PathList.new( ['build/foo.o'] )

      expect(@dependinator).to receive(:register).with( 'build/a_test.out', files: ['build/foo.o'], meta: hash_including( objects: ['build/foo.o'] ) ) do |_, meta:, **|
        expect(meta[:objects]).to be_an_instance_of( Array )
      end

      @executor.stage_build_executables( @state )
    end

    it "logs a summary line stating how many executables were recalled from cache" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping linking for 1 executable (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping linking for 1 executable (nothing changed)..." )
      @executor.stage_build_executables( @state )
    end
  end

  context "#generate_executable" do
    before(:each) do
      allow(@file_path_utils).to receive(:form_test_build_map_filepath).and_return( 'build/map' )
      @testable = @state.testables[:a_test]
    end

    def build_args
      {
        context:    :test,
        build_path: 'build/test',
        executable: 'build/a_test.out',
        objects:    ['build/foo.o'],
        flags:      [],
        lib_args:   [],
        lib_paths:  [],
        tool:       { name: 'fake linker' },
        testable:   @testable
      }
    end

    it "links under the doctor's attention, with its inputs, and raises a failed link" do
      ex = ShellException.new( shell_result: { output: 'undefined reference to symbol foo' }, name: 'linker' )
      allow(@generator).to receive(:generate_executable_file).and_raise( ex )

      expect {
        @executor.generate_executable( **build_args )
      }.to raise_error( ex )

      expect(@build_step_doctor).to have_received(:attend).with(
        step: :link,
        inputs: {
          tool: { name: 'fake linker' }, objects: ['build/foo.o'], executable: 'build/a_test.out',
          flags: [], lib_args: [], lib_paths: [], testable: @testable, mocked_headers: {}
        }
      )
    end

    # Only then does CMock write such copies
    it "tells the doctor of each mock's source and the copy beside it under :treat_inlines: :include" do
      @testable.paths = { build: 'build', mocks: 'mocks' }
      @testable.mocks = { gpio: TestInvokerTypes::MockDetails.new( name: 'mock_gpio', filepath: 'src/gpio.h', path: 'src', source: 'src/gpio.h', input: 'pre/gpio.h', partial: false ) }
      told = []
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@generator).to receive(:generate_executable_file)
      allow(@build_step_doctor).to receive(:attend) { |inputs:, **| told << inputs[:mocked_headers] }

      [:exclude, :include].each do |inlines|
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( inlines )
        @executor.generate_executable( **build_args )
      end
      expect( told ).to match( [{}, { 'src/gpio.h' => match( [%r{\Amocks/(?:.*/)?gpio\.h\z}, %r{\Amocks/(?:.*/)?mock_gpio\.c\z}] ) }] )
    end

    # The doctor looks for a function there, and finds none in a file that isn't
    it "finds each mock's source beside the copy of its header" do
      @testable.paths = { build: 'build', mocks: 'mocks' }
      @testable.mocks = { gpio: TestInvokerTypes::MockDetails.new( name: 'mock_gpio', filepath: 'src/gpio.h', path: 'src', source: 'src/gpio.h', input: 'src/gpio.h', partial: false ) }
      allow(@configurator).to receive_messages( project_use_mocks: true, cmock_treat_inlines: :include )

      copy, source = @executor.send( :generated_for_headers, @testable ).fetch( 'src/gpio.h' )
      expect( [File.basename( copy ), source] ).to eq( ['gpio.h', File.join( File.dirname( copy ), 'mock_gpio.c' )] )
    end

    # An argument that holds `${1}` is repeated for each item only of an Array
    it "hands the linker an Array of its objects, each in quotes" do
      expect(@generator).to receive(:generate_executable_file) do |_tool, _context, objects, *_rest|
        expect(objects).to be_an_instance_of( Array )
        expect(objects).to eq( ['"build/foo.o"', '"build/b[1].o"'] )
      end

      @executor.generate_executable( **build_args, objects: PathList.new( ['build/foo.o', 'build/b[1].o'] ) )
    end

    it "links once when the linker succeeds" do
      expect(@generator).to receive(:generate_executable_file).once

      expect { @executor.generate_executable( **build_args ) }.to_not raise_error
    end
  end

  context "#stage_execute" do
    before(:each) do
      stub_batchinator_exec()
      allow(@plugin_manager).to receive(:post_test)
      # Flushed once after every testable in this stage has executed -- see
      # `report_gdb_attach_health`'s own spec for its actual behavior.
      allow(@generator).to receive(:report_gdb_attach_health)

      # This context's own tests are about executable_rebuilt/force_rerun/shuffle
      # deciding whether a fixture reruns, so the fixture-target's own staleness
      # (the tool-config trigger) defaults to fresh here -- see the dedicated
      # "tool configuration changed" examples below for that case on its own.
      allow(@dependinator).to receive(:stale?).and_return( false )
      allow(@file_wrapper).to receive(:touch)

      # A stale prior result to clear, listed in place of the results directory
      @stale_results = ['build/test/results/a_test.pass']
      allow(Dir).to receive(:glob).with( File.join( 'build/test/results', 'a_test.*' ) ).and_return( @stale_results )

      @testable = TestInvokerTypes::Testable.new(
        :name         => 'a_test',
        :filepath     => 'test/TestFoo.c',
        :executable   => 'build/a_test.out',
        :results_pass => 'build/a_test.pass',
        :paths        => { :results => 'build/test/results' }
      )
      @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :lock => Mutex.new, :context => :test, :options => [] )
      @fixture_target = 'build/test/results/a_test.fixture_run'
    end

    it "runs the test fixture when stage 16 rebuilt the executable, first clearing any stale prior result" do
      @testable.executable_rebuilt = true
      allow(@file_wrapper).to receive(:rm_f)
      expect(@file_wrapper).to receive(:rm_f).with( @stale_results )
      expect(@generator).to receive(:generate_test_results).with( hash_including( skipped: false ) )

      @executor.stage_execute( @state )
    end

    it "clears stale results in a directory whose name holds brackets, reading none of them as a pattern" do
      @testable.executable_rebuilt = true
      @testable.paths[:results] = 'build[x]/test/results'
      allow(Dir).to receive(:glob).with( 'build\\[x\\]/test/results/a_test.*' ).and_return( ['build[x]/test/results/a_test.fail'] )
      allow(@generator).to receive(:generate_test_results)
      allow(@file_wrapper).to receive(:rm_f)

      @executor.stage_execute( @state )
      expect(@file_wrapper).to have_received(:rm_f).with( ['build[x]/test/results/a_test.fail'] )
    end

    # A skipped run reuses the result file, so the fixture target vouches for it. Damage
    # to that file then reads as stale and the test reruns instead of reusing it.
    it "registers the result files as outputs of the fixture target before marking it fresh after a real run" do
      @testable.executable_rebuilt = true
      allow(@file_wrapper).to receive(:rm_f)
      allow(@generator).to receive(:generate_test_results)

      expect(@dependinator).to receive(:register).with( @fixture_target, outputs: ['build/a_test.pass', 'build/a_test.fail'] ).ordered
      expect(@dependinator).to receive(:mark_fresh).with( @fixture_target ).ordered

      @executor.stage_execute( @state )
    end

    it "registers no outputs on a skipped run" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)

      expect(@dependinator).to_not receive(:register).with( @fixture_target, hash_including( :outputs ) )

      @executor.stage_execute( @state )
    end

    it "reports the cached result instead of running the test fixture when stage 16 found the executable unchanged, and does not touch the cached result file" do
      @testable.executable_rebuilt = false
      expect(@generator).to receive(:generate_test_results).with( hash_including( skipped: true ) )
      expect(@file_wrapper).to_not receive(:rm_f)

      @executor.stage_execute( @state )
    end

    it "runs the test fixture and clears any stale prior result when :force_test_rerun is enabled, even though the executable is unchanged" do
      @testable.executable_rebuilt = false
      allow(@configurator).to receive(:force_test_rerun).and_return( true )
      allow(@file_wrapper).to receive(:rm_f)
      expect(@file_wrapper).to receive(:rm_f).with( @stale_results )
      expect(@generator).to receive(:generate_test_results).with( hash_including( skipped: false ) )

      @executor.stage_execute( @state )
    end

    it "runs the test fixture and clears any stale prior result when :unity ↳ :shuffle_tests is enabled, even though the executable is unchanged" do
      @testable.executable_rebuilt = false
      allow(@configurator).to receive(:unity_shuffle_tests).and_return( true )
      allow(@file_wrapper).to receive(:rm_f)
      expect(@file_wrapper).to receive(:rm_f).with( @stale_results )
      expect(@generator).to receive(:generate_test_results).with( hash_including( skipped: false ) )

      @executor.stage_execute( @state )
    end

    it "logs a NOTICE that shuffling is overriding a delta-build skip when :unity ↳ :shuffle_tests is enabled and the executable is unchanged" do
      @testable.executable_rebuilt = false
      allow(@configurator).to receive(:unity_shuffle_tests).and_return( true )
      allow(@generator).to receive(:generate_test_results)
      allow(@file_wrapper).to receive(:rm_f)

      expect(@loginator).to receive(:log)
        .with( /1 already up-to-date test executable/, Verbosity::NORMAL, LogLabels::NOTICE )

      @executor.stage_execute( @state )
    end

    it "does not log the shuffling NOTICE when :unity ↳ :shuffle_tests is enabled but the executable was already rebuilt (nothing to override)" do
      @testable.executable_rebuilt = true
      allow(@configurator).to receive(:unity_shuffle_tests).and_return( true )
      allow(@generator).to receive(:generate_test_results)
      allow(@file_wrapper).to receive(:rm_f)

      expect(@loginator).to_not receive(:log).with( /shuffl/i, any_args )

      @executor.stage_execute( @state )
    end

    it "does not log the shuffling NOTICE when :force_test_rerun (not shuffling) is what forces the rerun" do
      @testable.executable_rebuilt = false
      allow(@configurator).to receive(:force_test_rerun).and_return( true )
      allow(@generator).to receive(:generate_test_results)
      allow(@file_wrapper).to receive(:rm_f)

      expect(@loginator).to_not receive(:log).with( /shuffl/i, any_args )

      @executor.stage_execute( @state )
    end

    it "always fires the post_test plugin hook, rebuilt or not" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)
      expect(@plugin_manager).to receive(:post_test).with('test/TestFoo.c')

      @executor.stage_execute( @state )
    end

    it "logs a summary line stating how many tests reused a cached result" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping test execution for 1 test (reusing cached results)..." )

      expect(@loginator).to receive(:log).with( "Skipping test execution for 1 test (reusing cached results)..." )
      @executor.stage_execute( @state )
    end

    it "resolves the fixture tool through pre_test_fixture_register before registering staleness meta, and uses the resolved value for the real run" do
      @testable.executable_rebuilt = false

      swapped_tool = { name: 'fake valgrind wrapper' }
      allow(@plugin_manager).to receive(:pre_test_fixture_register) do |arg_hash|
        expect( arg_hash[:target] ).to eq( @fixture_target )
        arg_hash[:tool] = swapped_tool
      end

      expect(@dependinator).to receive(:register).with(
        @fixture_target,
        files: ['build/a_test.out'],
        meta:  hash_including( tools: [swapped_tool] )
      )
      expect(@generator).to receive(:generate_test_results) do |**args|
        expect( args[:tool] ).to eq( swapped_tool )
      end

      @executor.stage_execute( @state )
    end

    it "registers a dedicated marker target separate from the executable, with the executable as antecedent and the test fixture tool as meta" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)

      expect(@dependinator).to receive(:register).with(
        @fixture_target,
        files: ['build/a_test.out'],
        meta:  hash_including( tools: [@tools_test_fixture] )
      )

      @executor.stage_execute( @state )
    end

    # :use_backtrace doesn't swap the fixture tool itself -- it only selects what
    # generator.rb does *after* a crash is detected (see this call site's own comment
    # in test_build_executor.rb). Without capturing it (and the tool config(s) it
    # drives) as meta here, toggling it would never invalidate a cached-fresh
    # fixture_target, so a delta build would keep reusing a stale crash-diagnosis result.
    it "registers :use_backtrace and the gdb backtrace tool as meta when :use_backtrace is :gdb" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)
      allow(@configurator).to receive(:project_config_hash).and_return( { project_use_backtrace: :gdb } )
      allow(@configurator).to receive(:tools_test_backtrace_gdb).and_return( @tools_test_backtrace_gdb )

      expect(@dependinator).to receive(:register).with(
        @fixture_target,
        files: ['build/a_test.out'],
        meta:  {
          tools: [@tools_test_fixture],
          use_backtrace: :gdb,
          backtrace_tools: [@tools_test_fixture_simple_backtrace, @tools_test_backtrace_gdb],
          include_test_case: '',
          exclude_test_case: ''
        }
      )

      @executor.stage_execute( @state )
    end

    # Regression guard: tools_test_backtrace_gdb only exists on the real Configurator
    # when :use_backtrace is :gdb (Configurator only merges its defaults in that case) --
    # calling it unconditionally raised NoMethodError against a real project configured
    # for :simple or :none. @configurator here is a plain double with no stub for
    # tools_test_backtrace_gdb, so it fails the same way a real run would if this
    # regressed.
    it "registers only the simple backtrace tool as meta, and never reads the gdb tool's config, when :use_backtrace is :simple" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)
      allow(@configurator).to receive(:project_config_hash).and_return( { project_use_backtrace: :simple } )

      expect(@dependinator).to receive(:register).with(
        @fixture_target,
        files: ['build/a_test.out'],
        meta:  {
          tools: [@tools_test_fixture],
          use_backtrace: :simple,
          backtrace_tools: [@tools_test_fixture_simple_backtrace],
          include_test_case: '',
          exclude_test_case: ''
        }
      )

      @executor.stage_execute( @state )
    end

    # An executable linked with command line arguments enabled is the same with or without
    # a filter, so only the filter tells one run's results from another's (GH #1360)
    it "registers the command line test case filters as meta" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)
      allow(@configurator).to receive(:include_test_case).and_return( 'test_one' )
      allow(@configurator).to receive(:exclude_test_case).and_return( 'test_two' )

      expect(@dependinator).to receive(:register).with(
        @fixture_target,
        files: ['build/a_test.out'],
        meta:  hash_including( include_test_case: 'test_one', exclude_test_case: 'test_two' )
      )

      @executor.stage_execute( @state )
    end

    it "reruns the test fixture when only the :tools ↳ :test_fixture configuration changed, even though the executable is unchanged" do
      @testable.executable_rebuilt = false
      allow(@dependinator).to receive(:stale?).with(@fixture_target).and_return( true )
      allow(@file_wrapper).to receive(:rm_f)

      expect(@file_wrapper).to receive(:rm_f).with( @stale_results )
      expect(@generator).to receive(:generate_test_results).with( hash_including( skipped: false ) )
      expect(@dependinator).to receive(:mark_fresh).with(@fixture_target)

      @executor.stage_execute( @state )
    end

    # The whole reason this target is a dedicated marker file rather than the test's own
    # outcome-dependent .pass/.fail result file: a failing test never writes the .pass
    # path, and DependencyTracker#mark_fresh would otherwise crash trying to hash a target
    # that doesn't exist -- exactly the CI failure this scenario guards against regressing.
    it "marks the marker target fresh after a real run even when the test itself fails" do
      @testable.executable_rebuilt = true
      allow(@file_wrapper).to receive(:rm_f)
      allow(@generator).to receive(:generate_test_results).and_return( { results: { counts: { failed: 1 } } } )

      expect(@file_wrapper).to receive(:touch).with(@fixture_target)
      expect(@dependinator).to receive(:mark_fresh).with(@fixture_target)

      @executor.stage_execute( @state )
    end

    it "does not mark the fixture target fresh when the run was skipped" do
      @testable.executable_rebuilt = false
      allow(@generator).to receive(:generate_test_results)

      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.stage_execute( @state )
    end
  end

  context "#stage_preprocess_mocks" do
    before(:each) do
      stub_batchinator_exec()

      allow(@configurator).to receive(:test_build_preprocess_directives_only_available).and_return( false )
      allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude )
      allow(@configurator).to receive(:project_build_vendor_ceedling_path).and_return( 'build/vendor/ceedling' )
      allow(@file_path_utils).to receive(:form_preprocessed_file_filepath).and_return( 'build/preprocess/MockFoo.h' )

      @testable = TestInvokerTypes::Testable.new(
        :name             => 'a_test',
        :paths            => {},
        :preprocess_flags => [], :preprocess_defines => [], :search_paths => []
      )
      mock = TestInvokerTypes::MockWork.new(
        :details  => TestInvokerTypes::MockDetails.new( :source => 'src/Foo.h', :path => 'sub' ),
        :testable => @testable,
        :name     => :MockFoo,
        :directives_only_filepath => nil
      )
      @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :mocks_list => [mock], :context => :test, :options => [] )
      allow(@executor.instance_variable_get( :@mock_locator )).to receive(:header_search).and_return( double( 'HeaderSearch' ) )
      allow(@test_search_paths).to receive(:mock_preprocess_paths).and_return( [] )

      # The full expansion's line markers name the headers the mocked header entered
      allow(@configurator).to receive(:project_build_root).and_return( 'build' )
      allow(@file_path_utils).to receive(:form_preprocessed_file_full_expansion_filepath).with( 'src/Foo.h', 'a_test' ).and_return( 'build/preprocess/full/Foo.h' )
      allow(@preprocessinator).to receive(:preprocessed_dependencies).and_return( [] )
    end

    context "with the headers its full expansion entered" do
      before(:each) do
        allow(@preprocessinator).to receive(:preprocessed_dependencies).with( preprocessed_filepath: 'build/preprocess/full/Foo.h' )
          .and_return( ['src/Foo.h', 'src/drivers/bar.h', 'build/vendor/ceedling/ceedling.h'] )
      end

      # An edit to a header the mocked header includes makes the target stale
      it "registers the previous run's entered project headers before settling staleness" do
        allow(@file_wrapper).to receive(:exist?).with( 'build/preprocess/full/Foo.h' ).and_return( true )

        expect(@dependinator).to receive(:register).with( 'build/preprocess/MockFoo.h', files: ['src/Foo.h', 'src/drivers/bar.h'] ).ordered
        expect(@dependinator).to receive(:stale?).with( 'build/preprocess/MockFoo.h' ).ordered.and_return( false )

        @executor.stage_preprocess_mocks( @state )
      end

      it "registers no entered header before settling staleness when no previous expansion exists" do
        allow(@dependinator).to receive(:stale?).and_return( false )

        expect(@preprocessinator).to_not receive(:preprocessed_dependencies)

        @executor.stage_preprocess_mocks( @state )
      end

      it "registers this run's entered project headers before marking the target fresh" do
        allow(@dependinator).to receive(:stale?).and_return( true )

        expect(@preprocessinator).to receive(:preprocess_mockable_header_file).ordered
        expect(@dependinator).to receive(:register).with( 'build/preprocess/MockFoo.h', files: ['src/Foo.h', 'src/drivers/bar.h'] ).ordered
        expect(@dependinator).to receive(:mark_fresh).with( 'build/preprocess/MockFoo.h' ).ordered

        @executor.stage_preprocess_mocks( @state )
      end
    end

    context "through the test's mock preprocess paths" do
      before(:each) do
        @testable.search_paths = ['build/test/mocks/a_test', 'src']
        allow(@test_search_paths).to receive(:mock_preprocess_paths).with( @testable ).and_return( ['src'] )
        allow(@configurator).to receive(:test_build_preprocess_directives_only_available).and_return( true )
        allow(@dependinator).to receive(:stale?).and_return( true )
        allow(@preprocessinator).to receive(:generate_directives_only_output).and_return( 'build/preprocess/directives_only/Foo.h' )
        allow(@preprocessinator).to receive(:preprocess_mockable_header_file)
      end

      # The mock root holds CMock's copies of headers, which no real header is read through
      it "preprocesses the mockable header through its test's mock preprocess paths, never its full search paths" do
        @executor.stage_preprocess_mocks( @state )

        expect(@preprocessinator).to have_received(:generate_directives_only_output).with( hash_including( include_paths: ['src'] ) )
        expect(@preprocessinator).to have_received(:preprocess_mockable_header_file).with( hash_including( include_paths: ['src'] ) )
      end

      it "registers its test's mock preprocess paths as the target's search paths" do
        expect(@dependinator).to receive(:register).with( 'build/preprocess/MockFoo.h', files: ['src/Foo.h'], meta: hash_including( search_paths: ['src'] ) )

        @executor.stage_preprocess_mocks( @state )
      end

      it "composes a test's mock preprocess paths once for all its mocks" do
        bar = @state.mocks_list.first.dup
        bar.details = TestInvokerTypes::MockDetails.new( :source => 'src/Bar.h', :path => 'sub' )
        @state.mocks_list << bar
        allow(@file_path_utils).to receive(:form_preprocessed_file_full_expansion_filepath).with( 'src/Bar.h', 'a_test' ).and_return( 'build/preprocess/full/Bar.h' )

        @executor.stage_preprocess_mocks( @state )

        expect(@test_search_paths).to have_received(:mock_preprocess_paths).once
        expect(@preprocessinator).to have_received(:preprocess_mockable_header_file).with( hash_including( include_paths: ['src'] ) ).twice
      end
    end

    it "preprocesses and marks fresh the mockable header when the dependency tracker reports it stale" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      expect(@preprocessinator).to receive(:preprocess_mockable_header_file)
      expect(@dependinator).to receive(:mark_fresh).with('build/preprocess/MockFoo.h')

      @executor.stage_preprocess_mocks( @state )
    end

    it "hands mockable header preprocessing the test's header search" do
      search = double( 'HeaderSearch' )
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@dependinator).to receive(:mark_fresh)
      allow(@executor.instance_variable_get( :@mock_locator )).to receive(:header_search).with( @testable ).and_return( search )

      expect(@preprocessinator).to receive(:preprocess_mockable_header_file).with( hash_including( include_search: search ) )

      @executor.stage_preprocess_mocks( @state )
    end

    it "skips preprocessing the mockable header when the dependency tracker reports it unchanged" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      expect(@preprocessinator).to_not receive(:preprocess_mockable_header_file)
      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.stage_preprocess_mocks( @state )
    end

    it "logs a summary line stating how many mocks' preprocessing was recalled from cache" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping mock preprocessing for 1 mock (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping mock preprocessing for 1 mock (nothing changed)..." )
      @executor.stage_preprocess_mocks( @state )
    end

    it "registers every preprocessor tool the stage runs, and the fallback setting, as meta" do
      allow(@preprocessinator).to receive(:preprocess_mockable_header_file)

      expect(@dependinator).to receive(:register).with(
        'build/preprocess/MockFoo.h',
        files: ['src/Foo.h'],
        meta:  {
          flags: [], defines: [], search_paths: [], extras: false,
          tools: [@tools_test_bare_includes_preprocessor, @tools_test_file_directives_only_preprocessor, @tools_test_file_full_preprocessor],
          preprocess_force_fallback: false
        }
      )

      @executor.stage_preprocess_mocks( @state )
    end

    it "runs the extra treat-inlines-aware pass for an ordinary mock when the project configures :treat_inlines: :include" do
      allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )
      allow(@preprocessinator).to receive(:preprocess_mockable_header_file)

      expect(@dependinator).to receive(:register).with(
        'build/preprocess/MockFoo.h',
        files: anything,
        meta:  hash_including( extras: true )
      )

      @executor.stage_preprocess_mocks( @state )
    end

    # CMock reads a Partial mock's generated interface header itself, so stage 9 has nothing to do for one
    it "never registers or preprocesses a Partial mock's header" do
      allow(@configurator).to receive(:test_build_preprocess_directives_only_available).and_return( true )
      @state.mocks_list.first.details.partial = true

      expect(@dependinator).to_not receive(:register)
      expect(@preprocessinator).to_not receive(:generate_directives_only_output)
      expect(@preprocessinator).to_not receive(:preprocess_mockable_header_file)

      @executor.stage_preprocess_mocks( @state )
    end

    # Preprocessinator logs the warning
    it "falls back without a message of its own when the directives-only run fails" do
      allow(@configurator).to receive(:test_build_preprocess_directives_only_available).and_return( true )
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@dependinator).to receive(:mark_fresh)
      allow(@preprocessinator).to receive(:generate_directives_only_output).and_return( nil )
      allow(@preprocessinator).to receive(:preprocess_mockable_header_file)
      allow(@loginator).to receive(:log)

      @executor.stage_preprocess_mocks( @state )

      expect(@preprocessinator).to have_received(:generate_directives_only_output)
      expect(@loginator).to_not have_received(:log).with( /directive-only/, any_args )
      expect(@state.mocks_list.first.directives_only_filepath).to be_nil
      expect(@preprocessinator).to have_received(:preprocess_mockable_header_file).with( hash_including( fallback: true ) )
    end

    it "preprocesses a plain mock's header beside a Partial mock" do
      partial = @state.mocks_list.first.dup
      partial.details = TestInvokerTypes::MockDetails.new( :source => 'build/test/partials/a_test/foo_interface.h', :partial => true )
      @state.mocks_list.unshift( partial )
      allow(@dependinator).to receive(:stale?).and_return( true )

      expect(@dependinator).to receive(:register).with( 'build/preprocess/MockFoo.h', files: ['src/Foo.h'], meta: anything ).once
      expect(@preprocessinator).to receive(:preprocess_mockable_header_file).with( hash_including( filepath: 'src/Foo.h' ) ).once

      @executor.stage_preprocess_mocks( @state )
    end
  end

  context "#stage_generate_mocks" do
    before(:each) do
      stub_batchinator_exec()

      allow(@configurator).to receive(:project_config_hash).and_return( {} )
      allow(@configurator).to receive(:get_cmock_config).and_return( { mock_prefix: 'Mock' } )
      allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( true )
      allow(@generator).to receive(:mock_generator_name).and_return( 'CMock' )
      allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude )
      allow(@file_wrapper).to receive(:mkdir)
      allow(@file_wrapper).to receive(:exist?).and_return( false )
      allow(@file_wrapper).to receive(:rm_f)
      # Where a mock's files sit is composed in one shared place, so the stage that
      # compiles a mock and the stage that generates it cannot disagree.
      allow(@file_path_utils).to receive(:form_mock_output_path) do |root, subdir|
        subdir.nil? || subdir.empty? ? root : File.join( root, subdir )
      end

      @testable = TestInvokerTypes::Testable.new(
        :name  => 'a_test',
        :paths => { :mocks => 'build/test/mocks' }
      )
      mock = TestInvokerTypes::MockWork.new(
        :details  => TestInvokerTypes::MockDetails.new(
          :source => 'src/Foo.h', :path => 'sub', :input => 'build/preprocess/MockFoo.h', :name => 'MockFoo'
        ),
        :testable => @testable,
        :name     => :MockFoo
      )
      @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :mocks_list => [mock], :lock => Mutex.new, :context => :test, :options => [] )
    end

    it "generates and marks fresh the mock when the dependency tracker reports it stale" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      expect(@generator).to receive(:generate_mock)
      expect(@dependinator).to receive(:mark_fresh).with('build/test/mocks/sub/MockFoo.c')

      @executor.stage_generate_mocks( @state )
    end

    it "skips generating the mock when the dependency tracker reports it unchanged" do
      allow(@dependinator).to receive(:stale?).and_return( false )
      expect(@generator).to_not receive(:generate_mock)
      expect(@dependinator).to_not receive(:mark_fresh)

      @executor.stage_generate_mocks( @state )
    end

    # A prune before stage 4 removes a copy whose mock only the preprocessor names
    context "under :treat_inlines :include" do
      before(:each) do
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )
        allow(@dependinator).to receive(:stale?).and_return( false )
        allow(@dependinator).to receive(:mark_fresh)
        @state.mocks_list.first.details.input = 'build/preprocess/foo.h'
      end

      it "generates a fresh mock again when its header copy is gone" do
        allow(@file_wrapper).to receive(:exist?).with( 'build/test/mocks/sub/foo.h' ).and_return( false )

        expect(@generator).to receive(:generate_mock)

        @executor.stage_generate_mocks( @state )
      end

      it "skips a fresh mock whose header copy is in place" do
        allow(@file_wrapper).to receive(:exist?).with( 'build/test/mocks/sub/foo.h' ).and_return( true )

        expect(@generator).to_not receive(:generate_mock)

        @executor.stage_generate_mocks( @state )
      end

      it "skips a fresh Partial mock, which has no header copy" do
        @state.mocks_list.first.details.partial = true

        expect(@generator).to_not receive(:generate_mock)

        @executor.stage_generate_mocks( @state )
      end
    end

    it "logs a summary line stating how many mocks were recalled from cache" do
      allow(@dependinator).to receive(:stale?).and_return( false )

      allow(@reportinator).to receive(:generate_skip_summary).and_return( "Skipping mock generation for 1 mock (nothing changed)..." )

      expect(@loginator).to receive(:log).with( "Skipping mock generation for 1 mock (nothing changed)..." )
      @executor.stage_generate_mocks( @state )
    end

    it "tracks the mock's own generated header as an output of the mock" do
      # Includes stand-in generation (test_build_setup.rb) can overwrite a mock's
      # generated header with a blank placeholder on a run where only the test file's
      # own bare-includes cache misses. The header's recorded hash is what lets that
      # overwrite be detected and the mock regenerated on the next run.
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)

      expect(@dependinator).to receive(:register).with(
        'build/test/mocks/sub/MockFoo.c',
        files:   ['build/preprocess/MockFoo.h'],
        meta:    anything,
        outputs: ['build/test/mocks/sub/MockFoo.h']
      )

      @executor.stage_generate_mocks( @state )
    end

    # CMock names a mock's header with the header's own extension, which the test's #include repeats
    it "tracks a mock's generated header with the extension its #include names" do
      @state.mocks_list.first.details.include_path = 'sub/MockFoo.hpp'
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)

      expect(@dependinator).to receive(:register).with(
        'build/test/mocks/sub/MockFoo.c',
        files:   anything,
        meta:    anything,
        outputs: ['build/test/mocks/sub/MockFoo.hpp']
      )

      @executor.stage_generate_mocks( @state )
    end

    it "keeps the dots of a mock's name in its generated header's path" do
      @state.mocks_list.first.details.name         = 'MockSensor.44'
      @state.mocks_list.first.details.include_path = 'sub/MockSensor.44.hpp'
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)

      expect(@dependinator).to receive(:register).with(
        'build/test/mocks/sub/MockSensor.44.c',
        files:   anything,
        meta:    anything,
        outputs: ['build/test/mocks/sub/MockSensor.44.hpp']
      )

      @executor.stage_generate_mocks( @state )
    end

    it "registers CMock's actual configuration as meta, not project_config_hash's flattened (and therefore always-empty) :cmock entry" do
      # project_config_hash is flattened -- CMock's settings live there as individual
      # top-level keys like :cmock_mock_prefix, never as a :cmock section -- so a
      # config change (e.g. :cmock ↳ :mock_prefix) can only be detected here via
      # get_cmock_config, the one place CMock's configuration still exists as a
      # single value.
      allow(@configurator).to receive(:get_cmock_config).and_return( { mock_prefix: 'Custom' } )
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)

      expect(@dependinator).to receive(:register).with(
        'build/test/mocks/sub/MockFoo.c',
        files:   anything,
        meta:    hash_including( cmock: { mock_prefix: 'Custom' } ),
        outputs: anything
      )

      @executor.stage_generate_mocks( @state )
    end

    # CMock's verbosity changes only what it prints, and Ceedling sets it anew for each mock
    it "leaves CMock's verbosity out of the mock's record" do
      allow(@configurator).to receive(:get_cmock_config).and_return( { mock_prefix: 'Mock', verbosity: 4 } )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@dependinator).to receive(:register).with( anything, files: anything, meta: hash_including( cmock: { mock_prefix: 'Mock' } ), outputs: anything )

      @executor.stage_generate_mocks( @state )
    end

    # A plugin such as FFF can replace CMock, writing a different file from the same configuration
    it "records which generator writes the mock" do
      allow(@generator).to receive(:mock_generator_name).and_return( 'FffCMockWrapper' )
      allow(@dependinator).to receive(:stale?).and_return( false )

      expect(@dependinator).to receive(:register).with( anything, files: anything, meta: hash_including( generator: 'FffCMockWrapper' ), outputs: anything )

      @executor.stage_generate_mocks( @state )
    end

    # Under :treat_inlines :include CMock writes a copy of the header beside the mock, which a
    # later generation without it would leave for the mock's #include to reach
    context "with a copy of the mocked header beside the mock" do
      before(:each) do
        allow(@generator).to receive(:generate_mock)
        allow(@dependinator).to receive(:mark_fresh)
        @state.mocks_list.first.details.input = 'build/preprocess/Foo.h'
        allow(@file_wrapper).to receive(:exist?).with( 'build/test/mocks/sub/Foo.h' ).and_return( true )
      end

      it "removes the copy before generating the mock again" do
        allow(@dependinator).to receive(:stale?).and_return( true )

        expect(@file_wrapper).to receive(:rm_f).with( 'build/test/mocks/sub/Foo.h' ).ordered
        expect(@generator).to receive(:generate_mock).ordered

        @executor.stage_generate_mocks( @state )
      end

      it "leaves the copy of a mock that is fresh" do
        allow(@dependinator).to receive(:stale?).and_return( false )

        expect(@file_wrapper).to_not receive(:rm_f)

        @executor.stage_generate_mocks( @state )
      end

      it "leaves a Partial mock's files alone, since CMock writes it no copy" do
        allow(@dependinator).to receive(:stale?).and_return( true )
        @state.mocks_list.first.details.partial = true

        expect(@file_wrapper).to_not receive(:rm_f)

        @executor.stage_generate_mocks( @state )
      end
    end

    # A real header named like another mock, as `MockBar.h` is beside a mock of `Bar.h`
    it "never removes another mock's file as a copy" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      details = ->(name, input) { TestInvokerTypes::MockDetails.new( source: 'src/x.h', path: 'sub', input: input, name: name ) }
      @state.mocks_list.replace( [
        TestInvokerTypes::MockWork.new( details: details.( 'MockBar', 'build/preprocess/Bar.h' ), testable: @testable, name: :MockBar ),
        TestInvokerTypes::MockWork.new( details: details.( 'MockMockBar', 'build/preprocess/MockBar.h' ), testable: @testable, name: :MockMockBar )
      ] )

      expect(@file_wrapper).to receive(:rm_f).with( 'build/test/mocks/sub/Bar.h' )
      expect(@file_wrapper).to_not receive(:rm_f).with( 'build/test/mocks/sub/MockBar.h' )

      @executor.stage_generate_mocks( @state )
    end

    it "never removes another mock's header with another extension as a copy" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)
      allow(@file_wrapper).to receive(:exist?).and_return( true )
      details = ->(name, input) { TestInvokerTypes::MockDetails.new( source: 'src/x.hpp', path: 'sub', input: input, name: name, include_path: "sub/#{name}.hpp" ) }
      @state.mocks_list.replace( [
        TestInvokerTypes::MockWork.new( details: details.( 'MockBar', 'build/preprocess/Bar.hpp' ), testable: @testable, name: :MockBar ),
        TestInvokerTypes::MockWork.new( details: details.( 'MockMockBar', 'build/preprocess/MockBar.hpp' ), testable: @testable, name: :MockMockBar )
      ] )

      expect(@file_wrapper).to receive(:rm_f).with( 'build/test/mocks/sub/Bar.hpp' )
      expect(@file_wrapper).to_not receive(:rm_f).with( 'build/test/mocks/sub/MockBar.hpp' )

      @executor.stage_generate_mocks( @state )
    end

    it "never removes the mock's own header as a copy, as an empty mock prefix would name it" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@generator).to receive(:generate_mock)
      allow(@dependinator).to receive(:mark_fresh)
      allow(@file_wrapper).to receive(:exist?).and_return( true )

      expect(@file_wrapper).to_not receive(:rm_f)

      @executor.stage_generate_mocks( @state )
    end

    it "generates an ordinary mock with no configuration override" do
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@dependinator).to receive(:mark_fresh)

      expect(@generator).to receive(:generate_mock).with( hash_including( overrides: {} ) )

      @executor.stage_generate_mocks( @state )
    end

    it "generates a Partial mock with its inline handling disabled, redundant alongside Partials' own" do
      @state.mocks_list.first.details.partial = true
      allow(@dependinator).to receive(:stale?).and_return( true )
      allow(@dependinator).to receive(:mark_fresh)

      expect(@generator).to receive(:generate_mock).with( hash_including( overrides: { treat_inlines: :exclude } ) )

      @executor.stage_generate_mocks( @state )
    end

    # CMock includes a mock's real header by the folder it is given and the header's filename.
    # Stage 5 records another text where the test's search paths reach the header only by it.
    context "with a respelled #include of the mock's real header" do
      before(:each) do
        allow(@dependinator).to receive(:stale?).and_return( true )
        allow(@dependinator).to receive(:mark_fresh)
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :exclude )
        @state.mocks_list.first.details.include_path   = 'drivers/MockFoo.h'
        @state.mocks_list.first.details.header_include = 'foo.h'
      end

      it "has CMock include the header by that text, and passes the text on for an FFF fake" do
        expect(@generator).to receive(:generate_mock)
          .with( hash_including( overrides: { orig_header_include: 'foo.h', orig_header_include_fmt: '#include "foo.h"' } ) )

        @executor.stage_generate_mocks( @state )
      end

      it "puts the text in the project's CMock :orig_header_include_fmt" do
        allow(@configurator).to receive(:get_cmock_config).and_return( { mock_prefix: 'Mock', orig_header_include_fmt: '#include <%s>' } )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( overrides: hash_including( orig_header_include_fmt: '#include <foo.h>' ) ) )

        @executor.stage_generate_mocks( @state )
      end

      # CMock's own text reaches the copy of the header CMock writes beside the mock. A fake
      # writes no copy.
      it "keeps CMock's own #include under :treat_inlines :include, passing the text on for an FFF fake" do
        allow(@configurator).to receive(:cmock_treat_inlines).and_return( :include )

        expect(@generator).to receive(:generate_mock).with( hash_including( overrides: { orig_header_include: 'foo.h' } ) )

        @executor.stage_generate_mocks( @state )
      end

      # A respelling is never weighed with more around it than quotes. A fake writes no format.
      it "keeps CMock's own #include under an :orig_header_include_fmt writing more around the text, passing the text on for an FFF fake" do
        allow(@configurator).to receive(:get_cmock_config).and_return( { mock_prefix: 'Mock', orig_header_include_fmt: '#include "../%s"' } )

        expect(@generator).to receive(:generate_mock).with( hash_including( overrides: { orig_header_include: 'foo.h' } ) )

        @executor.stage_generate_mocks( @state )
      end

      # The text follows the test's search paths, which CMock's configuration doesn't hold
      it "records the text as meta, so a change regenerates the mock" do
        allow(@generator).to receive(:generate_mock)

        expect(@dependinator).to receive(:register).with(
          'build/test/mocks/drivers/MockFoo.c',
          files:   anything,
          meta:    { cmock: { mock_prefix: 'Mock' }, generator: 'CMock', folder: 'drivers', header_include: 'foo.h' },
          outputs: anything
        )

        @executor.stage_generate_mocks( @state )
      end
    end

    # CMock and the runner both name a mock by the folder its #include names. CMock writes
    # below its own root at that folder, so the folder must also end the mock's directory.
    context "naming a mock by its #include's folder" do
      before(:each) do
        allow(@dependinator).to receive(:stale?).and_return( true )
        allow(@dependinator).to receive(:mark_fresh)
      end

      def include_as(path)
        @state.mocks_list.first.details.include_path = path
      end

      it "passes no folder for a bare #include and keeps the mirrored location" do
        include_as( 'MockFoo.h' )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/sub', folder: nil ) )

        @executor.stage_generate_mocks( @state )
      end

      it "passes the folder and keeps the mirrored location when the folder ends it" do
        include_as( 'sub/MockFoo.h' )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/sub', mock_root: 'build/test/mocks', folder: 'sub' ) )

        @executor.stage_generate_mocks( @state )
      end

      # The runner ignores a leading ./ too, so both name the mock alike
      it "drops a leading ./ from the folder" do
        include_as( './sub/MockFoo.h' )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/sub', folder: 'sub' ) )

        @executor.stage_generate_mocks( @state )
      end

      # The mirror cannot hold a folder longer than itself, so the mock moves to the
      # written path below the per-test root, and its tracked target moves with it.
      it "places the mock at its written path when the #include spells more than the mirror" do
        include_as( 'more/sub/MockFoo.h' )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/more/sub', folder: 'more/sub' ) )
        expect(@dependinator).to receive(:mark_fresh).with( 'build/test/mocks/more/sub/MockFoo.c' )

        @executor.stage_generate_mocks( @state )
      end

      # The path handling audit around GH #1370: a folder that climbs must not carry the
      # mock out of its test's mocks directory
      it "G14: keeps the mock below its test's mocks directory for a folder that climbs" do
        include_as( '../x/MockFoo.h' )

        expect(@generator).to receive(:generate_mock) do |args|
          expect(args[:output_path].split( '/' )).to_not include( '..' )
        end

        @executor.stage_generate_mocks( @state )
      end

      # The compiler finds the mock as written only through CMock's root, so it must exist
      it "roots CMock as deep as a climbing folder climbs, and makes that root" do
        include_as( '../x/MockFoo.h' )

        expect(@file_wrapper).to receive(:mkdir).with( 'build/test/mocks/_up_/x' )
        expect(@file_wrapper).to receive(:mkdir).with( 'build/test/mocks/_up_/_up_' )
        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/_up_/x', mock_root: 'build/test/mocks/_up_/_up_', folder: '../x' ) )

        @executor.stage_generate_mocks( @state )
      end

      # CMock names the mock by its folder, which an #include can change while the mock's place stays
      it "records the folder as meta, so a change of folder regenerates the mock" do
        include_as( 'sub/MockFoo.h' )
        allow(@generator).to receive(:generate_mock)

        expect(@dependinator).to receive(:register)
          .with( 'build/test/mocks/sub/MockFoo.c', files: anything, meta: { cmock: { mock_prefix: 'Mock' }, generator: 'CMock', folder: 'sub' }, outputs: anything )

        @executor.stage_generate_mocks( @state )
      end

      # A record holding no folder can't tell a mock named without one from one named by a folder it never held
      it "records a nil folder as meta for a mock named without one" do
        include_as( 'MockFoo.h' )
        allow(@generator).to receive(:generate_mock)

        expect(@dependinator).to receive(:register)
          .with( 'build/test/mocks/sub/MockFoo.c', files: anything, meta: { cmock: { mock_prefix: 'Mock' }, generator: 'CMock', folder: nil }, outputs: anything )

        @executor.stage_generate_mocks( @state )
      end

      it "passes no folder when :mock_name_include_folder is disabled" do
        allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( false )
        include_as( 'sub/MockFoo.h' )

        expect(@generator).to receive(:generate_mock)
          .with( hash_including( output_path: 'build/test/mocks/sub', folder: nil ) )

        @executor.stage_generate_mocks( @state )
      end
    end
  end

  # Under :treat_inlines :include, a copy of each mocked header sits beside its mock, on the
  # test's search path. One no current mock names would shadow its header.
  context "#stage_prune_header_copies" do
    before(:each) do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'Mock' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@configurator).to receive(:cmock_mock_name_include_folder).and_return( true )
      allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( '.h' ) )
      allow(@file_path_utils).to receive(:form_mock_output_path) do |root, subdir|
        subdir.nil? || subdir.empty? ? root : File.join( root, subdir )
      end
      allow(@file_wrapper).to receive(:rm_f)
      allow(@file_wrapper).to receive(:mv)
      allow(@file_wrapper).to receive(:directory_listing).with( 'build/test/mocks/a_test/_t_/**/*.held' ).and_return( [] )
      allow(@file_wrapper).to receive(:directory_listing).with( 'build/test/mocks/a_test/_t_/**/*.held_mock' ).and_return( [] )

      @root     = 'build/test/mocks/a_test/_t_'
      @testable = TestInvokerTypes::Testable.new( :name => 'a_test', :paths => { :mocks => @root } )
      bar = TestInvokerTypes::MockWork.new(
        :details  => TestInvokerTypes::MockDetails.new(
          :source => 'src/drivers/bar.h', :path => 'drivers', :input => 'src/drivers/bar.h', :name => 'Mockbar'
        ),
        :testable => @testable,
        :name     => :'drivers/Mockbar'
      )
      @state = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :mocks_list => [bar], :lock => Mutex.new, :context => :test, :options => [] )
    end

    def listing(*paths)
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.h" ).and_return( paths.map { |path| File.join( @root, path ) } )
    end

    def held(*paths)
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.held" ).and_return( paths.map { |path| File.join( @root, path ) } )
    end

    def held_mocks(*paths)
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.held_mock" ).and_return( paths.map { |path| File.join( @root, path ) } )
    end

    # No build removes a mock, so a copy is always beside its mock
    it "puts back every mock set aside before stage 4, current or not" do
      listing()
      held_mocks( 'drivers/Mockbar.h.held_mock', 'drivers/Mockfoo.h.held_mock' )

      expect(@file_wrapper).to receive(:mv).with( "#{@root}/drivers/Mockbar.h.held_mock", "#{@root}/drivers/Mockbar.h" )
      expect(@file_wrapper).to receive(:mv).with( "#{@root}/drivers/Mockfoo.h.held_mock", "#{@root}/drivers/Mockfoo.h" )

      @executor.stage_prune_header_copies( @state )
    end

    it "puts back a copy set aside before stage 4 that a current mock writes" do
      listing()
      held( 'drivers/bar.h.held' )

      expect(@file_wrapper).to receive(:mv).with( "#{@root}/drivers/bar.h.held", "#{@root}/drivers/bar.h" )

      @executor.stage_prune_header_copies( @state )
    end

    it "removes a copy set aside before stage 4 that no current mock writes" do
      listing()
      held( 'drivers/foo.h.held' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/foo.h.held" )

      @executor.stage_prune_header_copies( @state )
    end

    it "removes a copy of a header no current mock names" do
      listing( 'drivers/Mockbar.h', 'drivers/bar.h', 'drivers/Mockfoo.h', 'drivers/foo.h' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/foo.h" )

      @executor.stage_prune_header_copies( @state )
    end

    # A stand-in, a Partial mock, and a mock no longer generated have no mock of their own beside them
    it "keeps a current mock's copy and every header with no mock beside it" do
      listing( 'drivers/Mockbar.h', 'drivers/bar.h', 'drivers/Mockfoo.h', 'Mockpartial_baz.h', 'drivers/notes.h' )

      expect(@file_wrapper).to_not receive(:rm_f)

      @executor.stage_prune_header_copies( @state )
    end

    # The mock root stays on the test's search path when the test has no mocks left
    it "prunes the mock root of a test with no mocks" do
      @state.mocks_list = []
      listing( 'drivers/Mockbar.h', 'drivers/bar.h' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/bar.h" )

      @executor.stage_prune_header_copies( @state )
    end

    it "prunes the copy of a header whose name starts with the mock prefix" do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'm' )
      listing( 'drivers/mmotor.h', 'drivers/motor.h' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/motor.h" )

      @executor.stage_prune_header_copies( @state )
    end

    it "prunes a copy beside a mock named by a suffix alone" do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( '' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '_mock' )
      listing( 'drivers/foo.h', 'drivers/foo_mock.h' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/foo.h" )
      expect(@file_wrapper).to_not receive(:rm_f).with( "#{@root}/drivers/foo_mock.h" )

      @executor.stage_prune_header_copies( @state )
    end

    # CMock names a mock with its header's own extension
    it "prunes a copy beside a mock named with the header's extension" do
      allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( ['.h', '.hpp'] ) )
      listing()
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.hpp" ).and_return( ["#{@root}/drivers/Mockfoox.hpp", "#{@root}/drivers/foox.hpp"] )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/foox.hpp" )

      @executor.stage_prune_header_copies( @state )
    end

    # A Partial mock has no header copy, so only its own header keeps it
    it "keeps a mock's header with another extension, though a mock of its own name sits beside it" do
      allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( ['.h', '.hpp'] ) )
      partial = ->(name) { TestInvokerTypes::MockWork.new(
        :details => TestInvokerTypes::MockDetails.new( :source => "build/test/partials/a_test/#{name}.hpp", :path => 'drivers', :input => "build/test/partials/a_test/#{name}.hpp", :name => name, :partial => true, :include_path => "drivers/#{name}.hpp" ),
        :testable => @testable, :name => name.to_sym
      ) }
      @state.mocks_list.replace( [partial.( 'Mockbar' ), partial.( 'MockMockbar' )] )
      listing()
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.hpp" ).and_return( ["#{@root}/drivers/Mockbar.hpp", "#{@root}/drivers/MockMockbar.hpp"] )

      expect(@file_wrapper).to_not receive(:rm_f)

      @executor.stage_prune_header_copies( @state )
    end

    # A header can't be its own mock
    it "prunes nothing named without a prefix or a suffix" do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( '' )
      listing( 'drivers/foo.h' )

      expect(@file_wrapper).to_not receive(:rm_f)

      @executor.stage_prune_header_copies( @state )
    end

    # Every file below a test's mock root is its own, whatever tests the project holds
    it "prunes a copy in a folder named like a test nested below this one" do
      allow(@configurator).to receive(:collection_all_tests).and_return( ['test/a_test.c', 'test/a_test/test_x.c'] )
      listing( 'drivers/Mockfoo.h', 'drivers/foo.h', 'test_x/drivers/Mockfoo.h', 'test_x/drivers/foo.h' )

      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/drivers/foo.h" )
      expect(@file_wrapper).to receive(:rm_f).with( "#{@root}/test_x/drivers/foo.h" )

      @executor.stage_prune_header_copies( @state )
    end

    it "consults no other test's mock root" do
      listing( 'drivers/Mockfoo.h', 'drivers/foo.h' )

      expect(@configurator).to_not receive(:collection_all_tests)

      @executor.stage_prune_header_copies( @state )
    end
  end

  # Stage 4 preprocesses a test through its mock root, before any mock is planned
  context "#stage_hold_header_copies" do
    before(:each) do
      allow(@configurator).to receive(:cmock_mock_prefix).and_return( 'mock_' )
      allow(@configurator).to receive(:cmock_mock_suffix).and_return( '' )
      allow(@configurator).to receive(:extension_header).and_return( FilenameExtension.new( '.h' ) )
      allow(@file_wrapper).to receive(:mv)

      @root     = 'build/test/mocks/a_test/_t_'
      @testable = TestInvokerTypes::Testable.new( :name => 'a_test', :paths => { :mocks => @root } )
      @state    = TestInvokerTypes::PipelineState.new( :testables => { :a_test => @testable }, :mocks_list => [], :lock => Mutex.new, :context => :test, :options => [] )
    end

    def listing(*paths)
      allow(@file_wrapper).to receive(:directory_listing).with( "#{@root}/**/*.h" ).and_return( paths.map { |path| File.join( @root, path ) } )
    end

    # Stage 4 places a stand-in where the mock was, which includes the real header by a text
    # that reaches it
    it "sets aside each copy and the mock beside it under names no search finds" do
      listing( 'drivers/mock_bar.h', 'drivers/bar.h', 'drivers/notes.h' )

      expect(@file_wrapper).to receive(:mv).with( "#{@root}/drivers/bar.h", "#{@root}/drivers/bar.h.held" )
      expect(@file_wrapper).to receive(:mv).with( "#{@root}/drivers/mock_bar.h", "#{@root}/drivers/mock_bar.h.held_mock" )
      expect(@file_wrapper).to_not receive(:mv).with( "#{@root}/drivers/notes.h", anything )

      @executor.stage_hold_header_copies( @state )
    end

    # Every file below a test's mock root is its own, whatever tests the project holds
    it "sets aside a copy in a folder named like a test nested below this one" do
      allow(@configurator).to receive(:collection_all_tests).and_return( ['test/a_test.c', 'test/a_test/test_x.c'] )
      listing( 'test_x/drivers/mock_bar.h', 'test_x/drivers/bar.h' )

      expect(@file_wrapper).to receive(:mv).with( "#{@root}/test_x/drivers/bar.h", "#{@root}/test_x/drivers/bar.h.held" )
      expect(@file_wrapper).to receive(:mv).with( "#{@root}/test_x/drivers/mock_bar.h", "#{@root}/test_x/drivers/mock_bar.h.held_mock" )

      @executor.stage_hold_header_copies( @state )
    end

    it "consults no other test's mock root" do
      listing( 'drivers/mock_bar.h', 'drivers/bar.h' )

      expect(@configurator).to_not receive(:collection_all_tests)

      @executor.stage_hold_header_copies( @state )
    end
  end

  context "#tailor_search_paths" do
    PROJECT_BUILD_VENDOR_CMOCK_PATH      = 'build/vendor/cmock'      unless defined?(PROJECT_BUILD_VENDOR_CMOCK_PATH)
    PROJECT_BUILD_VENDOR_CEXCEPTION_PATH = 'build/vendor/cexception' unless defined?(PROJECT_BUILD_VENDOR_CEXCEPTION_PATH)

    before(:each) do
      allow(@configurator).to receive(:collection_paths_support).and_return( ['support'] )
    end

    it "returns the given search paths unchanged for an ordinary test source" do
      result = @executor.send( :tailor_search_paths, filepath: 'src/Foo.c', search_paths: ['src', 'test'] )

      expect(result).to eq( ['src', 'test'] )
    end

    it "swaps in the support paths plus Unity's own vendor path for Unity's own source" do
      filepath = File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq( ['support', PROJECT_BUILD_VENDOR_UNITY_PATH] )
    end

    it "swaps in the support, Unity, and CMock vendor paths for CMock's own source when mocks are in use" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      filepath = File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq( ['support', PROJECT_BUILD_VENDOR_UNITY_PATH, PROJECT_BUILD_VENDOR_CMOCK_PATH] )
    end

    it "also folds in the CException vendor path for CMock's own source when exceptions are also in use" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:project_use_exceptions).and_return( true )
      filepath = File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq(
        ['support', PROJECT_BUILD_VENDOR_UNITY_PATH, PROJECT_BUILD_VENDOR_CMOCK_PATH, PROJECT_BUILD_VENDOR_CEXCEPTION_PATH]
      )
    end

    it "leaves CMock's own source untouched when mocks are not in use, falling through to the given search paths" do
      filepath = File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq( ['src', 'test'] )
    end

    it "swaps in the support and CException vendor paths for CException's own source when exceptions are in use" do
      allow(@configurator).to receive(:project_use_exceptions).and_return( true )
      filepath = File.join( PROJECT_BUILD_VENDOR_CEXCEPTION_PATH, CEXCEPTION_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq( ['support', PROJECT_BUILD_VENDOR_CEXCEPTION_PATH] )
    end

    it "adds the support and every in-use framework's own vendor path for a support file" do
      allow(@configurator).to receive(:project_use_mocks).and_return( true )
      allow(@configurator).to receive(:project_use_exceptions).and_return( true )
      allow(@configurator).to receive(:collection_all_support).and_return( ['test/support/CustomAsserts.c'] )

      result = @executor.send( :tailor_search_paths, filepath: 'test/support/CustomAsserts.c', search_paths: ['src', 'test'] )

      expect(result).to eq(
        ['src', 'test', 'support', PROJECT_BUILD_VENDOR_UNITY_PATH, PROJECT_BUILD_VENDOR_CMOCK_PATH, PROJECT_BUILD_VENDOR_CEXCEPTION_PATH]
      )
    end

    it "deduplicates the tailored search paths it assembles" do
      allow(@configurator).to receive(:collection_paths_support).and_return( ['support', PROJECT_BUILD_VENDOR_UNITY_PATH] )
      filepath = File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )

      result = @executor.send( :tailor_search_paths, filepath: filepath, search_paths: ['src', 'test'] )

      expect(result).to eq( ['support', PROJECT_BUILD_VENDOR_UNITY_PATH] )
    end
  end


  context "#fixture_meta" do
    def meta(include: '', exclude: '')
      allow(@configurator).to receive(:include_test_case).and_return( include )
      allow(@configurator).to receive(:exclude_test_case).and_return( exclude )
      @executor.fixture_meta( fixture_tool: @tools_test_fixture, use_backtrace: :simple, backtrace_tools: [] )
    end

    it "differs when the test case filters differ" do
      expect( meta( include: 'test_one' ) ).not_to eq( meta( include: 'test_two' ) )
      expect( meta( exclude: 'test_one' ) ).not_to eq( meta )
    end

    it "is the same for an unset filter, whether nil or empty" do
      expect( meta( include: nil, exclude: nil ) ).to eq( meta( include: '', exclude: '' ) )
    end
  end
end
