# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-25 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/test_pipeline_helpers'
require 'ceedling/test_invoker/test_build_validations'
require 'ceedling/includes/includes'
require 'ceedling/filesystem/project_paths'
require 'ceedling/paths/matchinator'
require 'ceedling/paths/mock_naminator'

class TestBuildPlanner

  include TestInvokerTypes
  include TestPipelineHelpers
  include TestBuildValidations

  constructor(
    :configurator,
    :loginator,
    :reportinator,
    :batchinator,
    :test_context_extractor,
    :include_pathinator,
    :partializer,
    :file_finder,
    :file_path_utils,
    :file_wrapper,
    :plugin_manager,
    :test_source_file_directive_resolver,
    :mock_locator
  )

  def setup()
    @context_extractor = @test_context_extractor
  end

  # Stage 5: Determine runners, mocks, and partials for all tests.
  def stage_determine_files(state)
    @batchinator.exec(workload: :compile, things: state.testables) do |_, testable|
      test     = testable.name
      filepath = testable.filepath

      runner_filepath = @file_path_utils.form_runner_filepath_from_test( filepath, name: test )

      mocks   = {}
      _mocks  = @context_extractor.lookup_mock_header_includes_list( filepath )

      # Shared by every mock and the #include validation, since nothing here changes this
      # test's search paths
      collection = test_header_search( testable )

      _mocks.each do |include|
        name    = File.basename( include.filename ).ext()
        source  = nil
        input   = nil
        subdir  = ''
        partial = mock_partial?( include )

        if partial
          source = generate_header_input_for_mock_partial( include, test )
          input  = source
          subdir = partial_mock_subdir( include )
        else
          source, subdir     = @mock_locator.locate( include, collection: collection )
          preprocessed_input = @file_path_utils.form_preprocessed_file_filepath( source, test )
          input             = (@configurator.project_use_test_preprocessor_mocks ? preprocessed_input : source)
        end

        # `path` mirrors the subdirectory the mock's own content sits in -- for a real
        # header, its directory below whichever configured root contains it; for a Partial
        # mock, the directory its generated #include names. Either way it is the same
        # directory this test's own search paths already carry (MockLocator#directories), so
        # the mock stays findable by the compiler regardless
        # of how much path the #include itself happened to spell out.
        #
        # Keyed by the directory the mock is written to alongside the name. Two modules
        # sharing a basename are two modules, each needing its own mock, and a key of the
        # name alone lets the second displace the first. `name` stays bare: it is the
        # filename the mock is written under, at generation.
        mocks[mock_key( name, partial ? subdir : placed_subdir( testable, subdir, include ) )] = MockDetails.new(
          name:     name,
          filepath: source,
          path:     subdir,
          source:   source,
          input:    input,
          partial:  partial,
          include_path: include.filepath,
          header_include: @mock_locator.header_respelling( include, source, collection )
        )
      end

      validate_header_includes( test_filepath: filepath, testable: testable, search: collection )

      partials_configs = {}
      if @configurator.project_use_partials
        partials_configs = assemble_partials_config( filepath: filepath, testable: testable, search: collection )
      end

      # `pre_test` runs outside the lock -- it's a plugin hook, not a write into
      # shared state, and holding the shared mutex around arbitrary plugin code
      # would serialize every test's hook invocation behind one global lock.
      state.lock.synchronize do
        testable.runner = RunnerInfo.new(
          output_filepath: runner_filepath,
          input_filepath:  filepath
        )
        testable.mocks    = mocks
        testable.partials.configs = partials_configs
      end

      @plugin_manager.pre_test( filepath )
    end
  end

  # Transform T1: Flatten partials into parallel-processing-friendly lists.
  def stage_flatten_partials_lists(state)
    state.testables.each do |_, testable|
      testable.partials.configs.each do |_, config|
        state.partials_headers << PartialWork.new( config: config.header, testable: testable ) if config.header.filepath
        state.partials_sources << PartialWork.new( config: config.source, testable: testable ) if config.source.filepath
      end
    end
  end

  # Transform T2: Flatten mocks into a parallel-processing-friendly list.
  def stage_flatten_mocks_list(state)
    state.testables.each do |_, testable|
      testable.mocks.each_value do |elems|
        state.mocks_list << MockWork.new(
          # The mock's own name, not its collection key -- the key disambiguates
          # same-named mocks within a test, while this is the mock's own identity.
          name:                     elems.name.to_sym,
          details:                  elems,
          testable:                 testable,
          directives_only_filepath: nil
        )
      end
    end
  end

  # Stage 14: Determine the full set of objects to compile and link for each test.
  def stage_determine_artifacts(state)
    @batchinator.exec(workload: :compile, things: state.testables) do |_, testable|
      filepath  = testable.filepath
      mock_list = @context_extractor.lookup_mock_header_includes_list( filepath )

      test_sources = extract_sources( state.context, filepath, testable.partials, testable.name )
      test_core    = test_sources + mock_sources( testable )

      remove_mock_original_headers(
        test_core,
        mock_list.map { |mock| mock.filename }
      )

      test_frameworks   = collect_test_framework_sources( !testable.mocks.empty? )
      test_support      = @configurator.collection_all_support

      compilations  = []
      compilations << filepath
      compilations += test_core
      compilations << testable.runner.output_filepath
      compilations += test_frameworks
      compilations += test_support
      compilations.uniq!

      # A Partial's original never links. Only a build that asks for originals, such as a
      # coverage build, compiles it, since a coverage report reads it.
      originals = compilations.select { |source| partials_source_object?( source, testable.partials.configs ) }
      compilations -= originals unless state.options.include?( :partial_originals )

      # A mock and a generated Partial each sit below one of this test's own generated
      # roots rather than a configured source root, so nothing in the standard roots
      # mirrors them. Without these, two same-named mocks or modules collapse onto one
      # object filename. Known here rather than in the project's configuration.
      generated_roots = @file_path_utils.generated_roots( testable.name )

      test_objects     = @file_path_utils.form_test_build_objects_filelist(
        testable.paths[:build], compilations, extra_roots: generated_roots
      )
      test_executable  = @file_path_utils.form_test_executable_filepath( testable.paths[:build], filepath )
      test_pass        = @file_path_utils.form_pass_results_filepath( testable.paths[:results], filepath )

      test_no_link_objects =
        @file_path_utils.form_test_build_objects_filelist(
          testable.paths[:build],
          fetch_shallow_source_includes( filepath, state.context, testable.name ),
          extra_roots: generated_roots
        )

      test_objects = (test_objects.uniq - test_no_link_objects)

      # Formed from the originals' sources, as every object is, for stage 16 to leave out of
      # the link. A shortened source root keeps an object's path from mirroring its source's.
      original_objects = @file_path_utils.form_test_build_objects_filelist(
        testable.paths[:build], originals, extra_roots: generated_roots
      )

      state.lock.synchronize do
        testable.sources         = test_sources
        testable.frameworks      = test_frameworks
        testable.core            = test_core
        testable.objects         = test_objects
        testable.original_objects = original_objects
        testable.executable      = test_executable
        testable.results_pass    = test_pass
      end
    end
  end

  # Transform T3: Flatten testable objects into a parallel-processing-friendly list.
  def stage_flatten_objects_list(state)
    state.objects_list = state.testables.flat_map do |_, testable|
      testable.objects.map do |obj|
        ObjectWork.new( test: testable.name, obj: obj )
      end
    end
  end

  # -----------------------------------------------------------------------
  # Helper methods
  # -----------------------------------------------------------------------

  # Each Partial module resolves against the project's headers ordered by this one
  # test's own search paths, so a TEST_INCLUDE_PATH() in the test decides which module
  # it gets. A module can be named by path and sit at any depth below a search path,
  # which is why this is the prioritized whole collection rather than the immediate
  # contents a compiler's own -I search would list. `search` is that -I search, for a
  # header the collection misses or the compiler would pick differently.
  def assemble_partials_config(filepath:, testable:, search:)
    configs = @test_context_extractor.lookup_partials_config( filepath )

    return @partializer.populate_filepaths(
      configs,
      collection:    @include_pathinator.prioritized_header_files( testable.search_paths ),
      search:        search,
      test_filepath: filepath,
      defines:       testable.compile_defines | testable.preprocess_defines
    )
  end

  def collect_test_framework_sources(mocks)
    sources = []
    sources << File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )
    sources << File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE )       if @configurator.project_use_mocks and mocks
    sources << File.join( PROJECT_BUILD_VENDOR_CEXCEPTION_PATH, CEXCEPTION_C_FILE ) if @configurator.project_use_exceptions

    if @configurator.project_use_mocks
      # :unity_helper_path names a helper's header, or its path without an extension. The
      # source beside it is what compiles.
      @configurator.cmock_unity_helper_path.each do |helper|
        source = helper.ext( EXTENSION_SOURCE.primary )
        sources << source if @file_wrapper.exist?( source )
      end
    end

    return sources
  end

  def extract_sources(context, test_filepath, partials, test_name)
    sources = []

    additive_directive_sources, subtractive_directive_sources =
      @test_source_file_directive_resolver.resolve( test_filepath, context )
    sources.concat( additive_directive_sources )

    # TEST_SOURCE_FILE() is authoritative: a directive-resolved source's own basename
    # (extension-agnostic) takes precedence over whatever the implicit #include
    # convention would separately resolve for a same-named header, so the two
    # conventions never compile two different files for one logical module. Keyed
    # by stem rather than a bare list so the override, when it applies, can name
    # which directive-resolved file actually won.
    directive_by_stem = additive_directive_sources.each_with_object({}) do |path, hash|
      hash[File.basename(path).ext('')] = path
    end

    _support_headers = COLLECTION_ALL_SUPPORT.map { |filepath| File.basename( filepath ).ext( EXTENSION_HEADER.primary ) }

    includes = @test_context_extractor.lookup_all_header_includes_list( test_filepath )
    includes.each do |include|
      _basename = include.filename
      next if _basename == UNITY_H_FILE
      next if MockNaminator.mock_name?( _basename, prefix: @configurator.cmock_mock_prefix, suffix: @configurator.cmock_mock_suffix )
      next if _support_headers.include?( _basename )

      stem = File.basename(_basename).ext('')
      if directive_by_stem.key?( stem )
        msg = "'#{directive_by_stem[stem]}', which TEST_SOURCE_FILE() names in '#{test_filepath}', takes the place of " \
              "the source that otherwise goes with '#{include.filepath}'."
        @loginator.log( msg, Verbosity::COMPLAIN, LogLabels::NOTICE )
        next
      end

      # `test: test_name` pins this lookup to this testable's own generated-file
      # subdirectories (mocks, runners, Partials) rather than letting FileFinder
      # infer a test identity from `include.filepath` itself -- inference only works
      # when a query's own path already sits under the test build-output root, which
      # a bare module name or an unresolved include never does. Without it, a
      # Partial-prefixed basename here would fall back to an unscoped, build-wide
      # search and could collide with another, unrelated test's own same-named
      # Partial output (see the Partials loop below, where this same gap was real).
      sources << @file_finder.find_build_input_file( filepath: include.filepath, complain: :ignore, context: context, test: test_name )
    end

    # Add to the source list the original source of any testable Partial (no mock Partials)
    #
    # `_module` is a bare module name, not a path -- FileFinder has no directory
    # structure to infer a test identity from, so without `test: test_name` here
    # explicitly (the same identity TestBuildExecutor already passes when resolving
    # this test's own objects, see its own `test: obj.test` call), the generated
    # Partial search falls back to scanning every test's Partials directory at once.
    # Two different tests each Partializing a module that happens to produce the
    # same generated basename would then collide as "ambiguous," even though each
    # unambiguously belongs to its own test.
    partials.tests.each do |_module|
      resolved = partials.configs[_module]&.source&.filepath
      # A lookup by name alone can reach a same-named module's source, and report that choice
      sources << if resolved
                   partial_original( resolved, sources )
                 else
                   @file_finder.find_build_input_file( filepath: _module, complain: :ignore, context: context, test: test_name )
                 end
    end

    sources = sources.compact.uniq

    return @test_source_file_directive_resolver.remove_subtracted(
      sources, subtractive: subtractive_directive_sources, test_filepath: test_filepath
    )
  end

  # The original of a testable Partial, from the source its module resolved to. One object holds
  # every source of a path less its extension, as `copy.s` beside `copy.c`. The file already
  # listed for that object stands for the source, or else the one that compiles into it.
  def partial_original(resolved, sources)
    place = ProjectPaths.absolute( resolved.ext( '' ) )
    files = sources.compact + @file_finder.find_compiled_test_inputs( resolved )
    return files.find { |file| ProjectPaths.absolute( file.ext( '' ) ) == place } || resolved
  end

  # The sources a test #includes, which it must not link a second time. Each is the file its
  # #include names, since that file's object sits at its own path, not the #include's.
  def fetch_shallow_source_includes(test_filepath, context, test_name)
    return @test_context_extractor.lookup_source_includes_list( test_filepath ).map do |include|
      @file_finder.find_build_input_file( filepath: include.filepath, complain: :ignore, context: context, test: test_name ) || include.filepath
    end
  end

  # Every stage resolving a mock's real header must agree on the same winner, or a
  # stand-in, a mock search path, and the real mock would land in different directories
  def test_header_search(testable)
    @mock_locator.header_search( testable )
  end

  # The mock's directory below its test's mock root, where generation writes it. Two
  # same-named headers may mirror alike and differ only by the folders their #includes name.
  def placed_subdir(testable, subdir, include)
    root = testable.paths[:mocks]
    return subdir if root.nil?

    placement = @mock_locator.placement( mocks_root: root, subdir: subdir, include_path: include.filepath )
    return Matchinator.subpath_below( root, placement.directory ) || subdir
  end

  # One mock's identity within its test. A mock directly in the mock root keeps the bare
  # name it has always had, so nothing changes for a project without same-named mocks.
  def mock_key(name, subdir)
    return name.to_sym if subdir.nil? || subdir.empty?

    return File.join( subdir, name ).to_sym
  end

  # Each mock's own generated source, below this test's mock root where mock generation
  # writes it (MockLocator#placement)
  #
  # Named by its own path rather than its basename so two same-named mocks in one test
  # stay distinct, and so each one's object mirrors that subdirectory too.
  def mock_sources(testable)
    root = testable.paths[:mocks]

    return [] if root.nil?

    testable.mocks.each_value.map do |details|
      placement = @mock_locator.placement( mocks_root: root, subdir: details.path, include_path: details.include_path )
      File.join( placement.directory, details.name + EXTENSION_CORE_SOURCE )
    end
  end

  # A Partial mock's interface header is generated content with no real header to
  # resolve against, so its directory comes from the generated #include itself rather
  # than from a mirrored source location.
  def generate_header_input_for_mock_partial(mock, test)
    subdir   = partial_mock_subdir( mock )
    filename = MockNaminator.mocked_header_text( mock.filename, prefix: @configurator.cmock_mock_prefix, suffix: @configurator.cmock_mock_suffix )

    return @file_path_utils.form_partial_header_filepath(
      test,
      subdir.empty? ? filename : File.join( subdir, filename )
    )
  end

  # The directory a Partial mock's own generated #include names, empty when it names
  # none. This is what the real mock's placement has to match, since that #include is
  # what the compiler resolves.
  def partial_mock_subdir(mock)
    dir = File.dirname( mock.filepath )

    return dir == '.' ? '' : dir
  end

  # A source leaves the link when a mock of its .h header stands in for it. A mock of a header
  # with another extension, such as foox.hpp, leaves foox.c in place, since a .h header of the
  # same stem may be the one that source implements.
  def remove_mock_original_headers(filelist, mocklist)
    filelist.delete_if do |filepath|
      header = File.basename( filepath ).ext( EXTENSION_CORE_HEADER )
      mocklist.include?( MockNaminator.mock_name( header, prefix: @configurator.cmock_mock_prefix, suffix: @configurator.cmock_mock_suffix ) )
    end
  end

end
