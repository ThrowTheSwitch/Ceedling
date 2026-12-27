# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-25 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/filesystem/project_paths'
require 'ceedling/partials/two_forms'
require 'ceedling/paths/listed_path'
require 'ceedling/paths/mock_naminator'
require 'ceedling/test_invoker/compilation_retryinator'
require 'ceedling/test_invoker/test_invoker_types'
require 'ceedling/test_invoker/test_pipeline_helpers'

class TestBuildExecutor

  include TestInvokerTypes
  include TestPipelineHelpers

  constructor(
    :configurator,
    :loginator,
    :reportinator,
    :batchinator,
    :preprocessinator,
    :generator,
    :plugin_manager,
    :file_path_utils,
    :file_finder,
    :file_wrapper,
    :dependinator,
    :gcc_dependency_parser,
    :quote_include_isolator,
    :compilation_retryinator,
    :test_substitutions,
    :build_step_doctor,
    :library_resolver,
    :mock_locator,
    :test_search_paths
  )

  # The endings a header copy and its mock take while set aside, which no header search finds
  HELD_COPY_SUFFIX = '.held'
  HELD_MOCK_SUFFIX = '.held_mock'

  # The compile of a source as it stands, which most sources need alone
  ORIGINAL_ATTEMPT = CompilationRetryinator::Attempt.new( name: :original ).freeze

  # Before stage 4: sets aside each copy of a header in a test's mock root, and the mock beside
  # it, under names no search finds. Under :treat_inlines :include, CMock and an FFF fake write a
  # copy of a mock's header beside it. Stage 4 preprocesses the test through its mock root before
  # any mock is planned, so a copy would stand in for its header there. CMock's mock includes the
  # header by a text that may reach only the copy, so stage 4 places a stand-in in the mock's
  # place, as on a first build. A copy is a header with its mock beside it, since no build
  # removes a mock. No test's mock root lies below another's, so a root holds its own test's files.
  def stage_hold_header_copies(state)
    run_mock_roots( state ).each do |root|
      each_copy( root ) do |copy|
        mock = mock_beside( copy )
        @file_wrapper.mv( copy, copy + HELD_COPY_SUFFIX )
        @file_wrapper.mv( mock, mock + HELD_MOCK_SUFFIX )
      end
    end
  end

  # Before stage 9: puts back every mock set aside before stage 4, over the stand-in stage 4
  # placed, and the copies a current mock writes, and removes every other copy. The mock root
  # stays on the test's search path, with or without mocks, so a copy that outlives its mock
  # shadows the header.
  def stage_prune_header_copies(state)
    keep = mock_files( state.mocks_list ) + header_copies( state.mocks_list )

    run_mock_roots( state ).each do |root|
      restore_held_copies( root, keep )
      each_copy( root ) { |copy| @file_wrapper.rm_f( copy ) unless keep.include?( copy ) }
    end
  end

  # Stage 9: Preprocess header files to be mocked.
  #
  # A Partial mock is left out. CMock reads its generated interface header itself.
  #
  # Each header is read through its test's Partial directories and header paths, as the compiler
  # finds real headers. The mock root holds CMock's copies of headers, which stage 10 brings up
  # to date only after this stage. The headers a mocked header's full expansion entered are its
  # dependencies.
  def stage_preprocess_mocks(state)
    directives_only  = @configurator.test_build_preprocess_directives_only_available
    extras           = (@configurator.cmock_treat_inlines == :include)
    mocks            = state.mocks_list.reject { |mock| mock.details.partial }
    preprocess_paths = test_mock_preprocess_paths( mocks )
    skipped          = 0

    # Each remaining mock's target is registered and its staleness settled first. That
    # staleness gates both parallel batches below, and settling it runs no subprocess.
    mocks.each do |mock|
      details  = mock.details
      testable = mock.testable

      target = @file_path_utils.form_preprocessed_file_filepath( details.source, testable.name )

      @dependinator.register(
        target,
        files: [details.source],
        meta:  {
          flags:                     testable.preprocess_flags,
          defines:                   testable.preprocess_defines,
          search_paths:              preprocess_paths[testable.name],
          extras:                    extras,
          tools:                     [
            @configurator.tools_test_bare_includes_preprocessor,
            @configurator.tools_test_file_directives_only_preprocessor,
            @configurator.tools_test_file_full_preprocessor
          ],
          preprocess_force_fallback: @configurator.test_build_preprocess_force_fallback
        }
      )

      register_previous_expansion( target, mock )

      mock.preprocessed_target = target
      mock.stale               = @dependinator.stale?( target )

      next if mock.stale

      msg = @reportinator.generate_module_progress(
        operation:   'Skipping mock preprocessing for',
        module_name: testable.name,
        filename:    File.basename( details.source )
      )
      @loginator.log( msg, Verbosity::OBNOXIOUS )
      skipped += 1
    end

    log_skip_summary( task: "mock preprocessing", count: skipped, noun: "mocks" )

    # Generate directive-only preprocessor output if available
    @batchinator.exec(workload: :compile, things: mocks) do |mock|
      next unless mock.stale

      details  = mock.details
      testable = mock.testable
      name     = testable.name
      filepath = details.source

      arg_hash = {
        filepath:      filepath,
        test:          name,
        flags:         testable.preprocess_flags,
        include_paths: preprocess_paths[name],
        vendor_paths:  vendor_search_paths(),
        defines:       testable.preprocess_defines
      }

      # Nil when the preprocessor fails. Preprocessinator logs the warning.
      mock.directives_only_filepath = @preprocessinator.generate_directives_only_output( **arg_hash )
    end if directives_only

    # Preprocess and assemble header files to be mocked
    @batchinator.exec(workload: :compile, things: mocks) do |mock|
      next unless mock.stale

      details                  = mock.details
      testable                 = mock.testable
      directives_only_filepath = mock.directives_only_filepath

      arg_hash = {
        test:                     testable.name,
        filepath:                 details.source,
        directives_only_filepath: directives_only_filepath,
        fallback:                 directives_only_fallback?( directives_only, directives_only_filepath ),
        flags:                    testable.preprocess_flags,
        include_paths:            preprocess_paths[testable.name],
        vendor_paths:             vendor_search_paths(),
        defines:                  testable.preprocess_defines,
        extras:                   extras,
        include_search:           @mock_locator.header_search( testable )
      }

      @preprocessinator.preprocess_mockable_header_file( **arg_hash )

      register_preprocessed_dependencies( mock.preprocessed_target, full_expansion( mock ), testable )
      @dependinator.mark_fresh( mock.preprocessed_target )
    end
  end

  # Stage 10: Generate mocks for all tests.
  def stage_generate_mocks(state)
    # get_cmock_config, not project_config_hash[:cmock]: project_config_hash is
    # flattened -- CMock's own settings live there as individual top-level keys
    # like :cmock_mock_prefix, not as a :cmock section -- so this is the only
    # place that still holds CMock's configuration as a single value to compare. Verbosity
    # changes only what CMock prints, and Generator sets it anew for each mock. The class
    # that writes the mock is recorded too, since a plugin such as FFF can take CMock's place.
    cmock_meta = @configurator.get_cmock_config.except( :verbosity )
    generator  = @generator.mock_generator_name
    produced   = mock_files( state.mocks_list )
    skipped = 0

    @batchinator.exec(workload: :compile, things: state.mocks_list) do |mock|
      details  = mock.details
      testable = mock.testable

      placement   = @mock_locator.placement( mocks_root: testable.paths[:mocks], subdir: details.path, include_path: details.include_path )
      output_path = placement.directory
      # The compiler reaches a climbing folder's mock only through CMock's root
      @mock_locator.search_directories( placement ).each { |dir| @file_wrapper.mkdir( dir ) }

      # `details.input` -- not the stage 9 preprocessed target -- is the
      # correct antecedent here: it's exactly what CMock reads, whether or not
      # mock preprocessing is enabled for this project (see stage_determine_files).
      #
      # `details.name` (a String), not `mock.name` (the Symbol key T2 carried
      # the same value in for hash lookups) -- needed here as a real filename.
      target      = File.join( output_path, details.name + EXTENSION_CORE_SOURCE )
      mock_header = File.join( output_path, details.name + mock_header_extension( details ) )

      # CMock writes `mock_header` in the same call as `target`, so the mock vouches for
      # it as an output. Stage 4 places a stand-in at this exact path when no file is
      # there or an earlier stand-in is out of date (StandinHeaderinator), independent of
      # this mock's antecedents. The recorded hash catches a stand-in in the mock's place
      # and regenerates the mock.
      #
      # CMock names the mock by its folder, which an #include can change while the mock's
      # place stays. A mock with no folder records nil, since a record holding no folder
      # can't tell it from one named by a folder the record never held. A respelling of the
      # real header's #include (MockLocator#header_respelling) follows the test's search
      # paths, which CMock's configuration doesn't hold. Both are recorded too.
      meta = { cmock: cmock_meta, generator: generator, folder: placement.folder }
      meta[:header_include] = details.header_include if details.header_include
      @dependinator.register( target, files: [details.input], meta: meta, outputs: [mock_header] )

      unless @dependinator.stale?( target ) or missing_header_copy?( details, output_path, produced )
        msg = @reportinator.generate_module_progress(
          operation:   'Skipping mock generation for',
          module_name: testable.name,
          filename:    details.name
        )
        @loginator.log( msg, Verbosity::OBNOXIOUS )
        state.lock.synchronize { skipped += 1 }
        next
      end

      # A Partial mock's own generated header is already free of inline function
      # bodies -- CMock's own inline handling has nothing to do on it and is
      # skipped for this one mock, independent of whatever the project configures
      # for CMock's own mocks of real headers elsewhere in the same test suite. The helpers a
      # mock-only Partial keeps sit in its extras header, whose #include CMock skips.
      overrides = details.partial ? { treat_inlines: :exclude } : header_include_overrides( details.header_include )

      arg_hash = {
        context:        state.context,
        mock:           mock.name,
        test:           testable.name,
        input_filepath: details.input,
        output_path:    output_path,
        mock_root:      placement.root,
        folder:         placement.folder,
        overrides:      overrides
      }

      discard_header_copy( details, output_path, produced ) unless details.partial
      @generator.generate_mock( **arg_hash )

      @dependinator.mark_fresh( target )
    end

    log_skip_summary( task: "mock generation", count: skipped, noun: "mocks" )
  end

  # Stage 15: Compile all test build objects in parallel.
  #
  # An unchanged object skips its compile-execute plugin hooks entirely (see
  # compile_test_component), so plugins that accumulate per-run state from
  # pre_compile_execute/post_compile_execute -- compile_commands_json_db,
  # report_build_warnings_log, bullseye, command_hooks -- only see objects
  # actually recompiled this run, not the full set. Same for stage 16's link
  # hooks. Contrast with stage 17, where Generator#generate_test_results
  # reports a skipped executable's cached result through both fixture-execute
  # hooks regardless, so consumers of *that* pair always see every test.
  #
  # Compiles in two sequential batches -- every test's own file first, in a batch
  # fully completed before any other object starts. compile_test_component's own
  # sibling-header isolation (run only against a test's own file) may correct that
  # testable's search paths; every other object in the same test needs to compile
  # against the corrected paths, never the original ones, and a real barrier
  # between the two groups is the only way parallel compilation can guarantee that.
  #
  # BARRIER INVARIANT (see also apply_sibling_isolation's own note): each pair below
  # runs through @batchinator.exec -- real worker threads via Parallel.map -- and
  # `compile_pass.call( test_file_pairs )` fully drains (Parallel.map blocks until
  # every thread in that call is done) before `compile_pass.call( other_pairs )`
  # even starts. That's what makes apply_sibling_isolation's unguarded writes to
  # testable.search_paths/header_isolation safe: the only thread that ever
  # writes them is the one compiling that test's own file, in the first batch, and
  # every thread reading them afterward starts only once that write has already
  # happened. Merging or reordering these two calls -- e.g. to parallelize them
  # together for speed -- would reintroduce a real, unguarded data race on those
  # fields, confirmed experimentally (see concurrency-file-presence-factfinding
  # memory, Finding 4): a merged single-pass variant of this exact shape saw
  # violations on 97%+ of reads once the barrier was removed.
  def stage_build_objects(state)
    skipped = 0

    resolved = state.objects_list.map do |obj|
      src = @file_finder.find_build_input_file( filepath: obj.obj, context: state.context, test: obj.test )
      [obj, src]
    end

    test_file_pairs, other_pairs = resolved.partition do |obj, src|
      testable = state.testables[obj.test.to_sym]
      !testable.nil? && src == testable.filepath
    end

    compile_pass = lambda do |pairs|
      @batchinator.exec(workload: :compile, things: pairs) do |obj, src|
        compiled = compile_test_component(
          context: state.context,
          test:    obj.test,
          source:  src,
          object:  obj.obj,
          state:   state
        )
        state.lock.synchronize { skipped += 1 } unless compiled
      end
    end

    begin
      compile_pass.call( test_file_pairs )
      compile_pass.call( other_pairs )
    ensure
      release_header_isolations( state )
    end

    log_skip_summary( task: "compilation", count: skipped, noun: "objects" )
  end

  # Any isolated sibling-header copy staged for a testable during either compile batch
  # was scoped to this one build and is never a tracked dependency in its own right (see
  # isolate_sibling_headers). Nothing past the compile stage still needs it, whether the
  # stage finished or failed.
  def release_header_isolations(state)
    state.testables.each_value do |testable|
      next if testable.header_isolation.nil?
      @quote_include_isolator.release( testable.header_isolation.dir )
    end
  end

  # Stage 16: Link test executables.
  def stage_build_executables(state)
    lib_args  = convert_libraries_to_arguments()
    lib_paths = @library_resolver.search_path_arguments()
    libraries = @library_resolver.link_files( test_library_entries() )
    skipped = 0

    @batchinator.exec(workload: :compile, things: state.testables) do |_, testable|
      # Stage 14 formed the originals' objects from their sources. An object's own path can't
      # tell, since a shortened source root keeps it from mirroring its source's.
      originals = Array( testable.original_objects )
      testable.objects.delete_if { |object| originals.include?( object ) }

      link_flags = testable.link_flags
      tool, link_flags = resolve_link_tool( context: state.context, tool: @configurator.tools_test_linker, flags: link_flags, executable: testable.executable )

      # Staleness checks only the files registered here, so an object or library dropped from
      # the link (a source deleted, excluded, or moved out of the configured paths) changes
      # nothing they see. The object and library lists as meta do change.
      objects = testable.objects.to_a
      @dependinator.register(
        testable.executable,
        files: objects + libraries,
        meta:  { flags: link_flags, lib_args: lib_args, lib_paths: lib_paths, tools: [tool], objects: objects, libraries: libraries }
      )
      stale = @dependinator.stale?( testable.executable )

      if stale
        arg_hash = {
          context:    state.context,
          build_path: testable.paths[:build],
          executable: testable.executable,
          objects:    testable.objects,
          flags:      link_flags,
          lib_args:   lib_args,
          lib_paths:  lib_paths,
          tool:       tool,
          testable:   testable
        }

        generate_executable( **arg_hash )

        @dependinator.mark_fresh( testable.executable )
      else
        msg = @reportinator.generate_module_progress(
          operation:   'Skipping linking for',
          module_name: testable.name,
          filename:    File.basename( testable.executable )
        )
        @loginator.log( msg, Verbosity::OBNOXIOUS )
        state.lock.synchronize { skipped += 1 }
      end

      @generator.generate_test_executable_manifest( executable: testable.executable, test_filepath: testable.filepath )

      # Stage 17 relies on this rather than a second `stale?` call -- by the
      # time it runs, `mark_fresh` above (when `stale` was true) has already
      # updated the cache entry to match the executable's current state, so a
      # fresh `stale?` query would always answer false.
      state.lock.synchronize { testable.executable_rebuilt = stale }
    end

    log_skip_summary( task: "linking", count: skipped, noun: "executables" )
  end

  # Stage 17: Execute test fixtures and collect results.
  #
  # An executable that didn't need relinking (see stage 16) still has valid
  # cached results on disk from whenever it was last built -- Generator#generate_test_results
  # reports those instead of actually (re)running it, per `skipped:` below.
  #
  # `:force_test_rerun` and `:unity ↳ :shuffle_tests` both override that skip:
  # shuffled test-case order is decided at runtime inside the executable itself
  # (Unity's generated `main()` reshuffles on every invocation), not at compile
  # or link time, so an executable that's otherwise unchanged still needs to
  # actually run again for shuffling to have any effect at all.
  #
  # The dependency tracker gives a third reason to rerun, alongside those two:
  # `testable.executable` unchanged says nothing about whether the *tool* that
  # actually runs it -- :tools ↳ :test_fixture -- changed since the last run.
  # This target is registered separately from stage 16's own executable target
  # (not reusing it) so a tool-only change reruns the fixture without also
  # marking the executable itself stale and forcing an unnecessary relink.
  #
  # The command line test case filters (--test-case, --exclude_test_case) are a fourth.
  # When :test_runner ↳ :cmdline_args is on, as any :use_backtrace other than :none makes
  # it, a filtered and an unfiltered executable are identical, and only the filter tells
  # one run's results from another's. See fixture_meta.
  #
  # The target itself is a dedicated marker file, not either outcome-dependent
  # results file (.pass/.fail) -- which of those two actually gets written
  # depends on whether the test passes, so neither is guaranteed to exist after
  # every run, and a target `mark_fresh` can't hash is a crash on a failing
  # test, while a target `stale?` can't find is permanent, unwanted staleness
  # for a test that keeps failing the same way. The marker's own content is
  # irrelevant and never changes -- only its existence (written after every
  # real run, pass or fail alike) and the registered files/meta drive staleness.
  def stage_execute(state)
    skipped = 0
    force_rerun = @configurator.force_test_rerun || @configurator.unity_shuffle_tests

    overridden = state.testables.values.count { |t| !t.executable_rebuilt }

    if @configurator.unity_shuffle_tests && overridden > 0
      noun = overridden == 1 ? 'test executable' : 'test executables'
      @loginator.log(
        "Test shuffling is enabled -- rerunning #{overridden} already up-to-date #{noun} to randomize test case order.",
        Verbosity::NORMAL,
        LogLabels::NOTICE
      )
    end

    @batchinator.exec(workload: :test, things: state.testables) do |_, testable|
      begin
        # `paths[:results]` is the directory of the test's name, which every test beside
        # it shares, so the marker's own filename must be test-specific too, matching
        # clean_test_results' own `test + '.*'` naming below.
        fixture_target = File.join( testable.paths[:results], "#{File.basename( testable.name )}.fixture_run" )

        fixture_tool = resolve_fixture_tool( context: state.context, tool: @configurator.tools_test_fixture, test_name: testable.name, target: fixture_target )

        # :use_backtrace doesn't swap the fixture tool itself (unlike Valgrind/Gcov's own
        # pre_test_fixture_register hooks) -- it only selects what happens *after*
        # run_fixture detects a crash (generator.rb's own case on :project_use_backtrace:
        # :gdb runs tools_test_backtrace_gdb, :simple runs tools_test_fixture_simple_backtrace,
        # :none does neither). Without capturing that selector (and the tool config(s) it
        # actually drives) as meta here, toggling :use_backtrace -- or editing a backtrace
        # tool's own executable/args -- would never invalidate this fixture_target, so a
        # delta build would keep reusing a stale crash-diagnosis result on the next crash.
        #
        # tools_test_backtrace_gdb only exists at all when :use_backtrace is :gdb --
        # Configurator only merges its defaults (DEFAULT_TOOLS_TEST_GDB_BACKTRACE) in that
        # case (configurator.rb) -- so it's only read here when actually relevant.
        # tools_test_fixture_simple_backtrace has no such gate (DEFAULT_TOOLS_TEST always
        # includes it) and is always safe to read.
        use_backtrace = @configurator.project_config_hash[:project_use_backtrace]
        backtrace_tools = [@configurator.tools_test_fixture_simple_backtrace]
        backtrace_tools << @configurator.tools_test_backtrace_gdb if use_backtrace == :gdb

        @dependinator.register(
          fixture_target, files: [testable.executable],
          meta: fixture_meta( fixture_tool: fixture_tool, use_backtrace: use_backtrace, backtrace_tools: backtrace_tools )
        )

        run_now = testable.executable_rebuilt || force_rerun || @dependinator.stale?( fixture_target )

        # Clear out any stale prior result (e.g. a lingering `.fail` from a test
        # that now passes) immediately before an actual (re)run -- not upfront
        # for every test regardless of whether it's about to run, which would
        # destroy the still-valid cached result of a test left unchanged.
        clean_test_results( testable.paths[:results], File.basename( testable.name ) ) if run_now

        unless run_now
          msg = @reportinator.generate_module_progress(
            operation:   'Skipping test execution for',
            module_name: testable.name,
            filename:    File.basename( testable.executable )
          )
          @loginator.log( msg, Verbosity::OBNOXIOUS )
          state.lock.synchronize { skipped += 1 }
        end

        arg_hash = {
          context:       state.context,
          test_name:     testable.name,
          test_filepath: testable.filepath,
          executable:    testable.executable,
          result:        testable.results_pass,
          skipped:       !run_now,
          tool:          fixture_tool
        }

        run_fixture( **arg_hash )

        if run_now
          @file_wrapper.touch( fixture_target )

          # A later skipped run reuses the result this run wrote, so the fixture target
          # vouches for it. Only whichever of the two exists is recorded.
          @dependinator.register(
            fixture_target,
            outputs: [testable.results_pass, testable.results_pass.ext( @configurator.extension_testfail.primary )]
          )
          @dependinator.mark_fresh( fixture_target )
        end

      ensure
        @plugin_manager.post_test( testable.filepath )
      end
    end

    # `@batchinator.exec` above fully drains before returning -- every test executable
    # in this run has finished executing, so this is the one correct point to flush the
    # whole-suite gdb health summary, once, before final results reporting.
    @generator.report_gdb_attach_health()

    log_skip_summary( task: "test execution", count: skipped, noun: "tests", reason: "reusing cached results" )
  end

  # -----------------------------------------------------------------------
  # Helper methods
  # -----------------------------------------------------------------------

  # What a test fixture's run depends on besides its executable. An unset filter, nil or
  # empty, is one value, so an unfiltered run keeps a stable key.
  def fixture_meta(fixture_tool:, use_backtrace:, backtrace_tools:)
    return {
      tools:             [fixture_tool],
      use_backtrace:     use_backtrace,
      backtrace_tools:   backtrace_tools,
      include_test_case: @configurator.include_test_case.to_s,
      exclude_test_case: @configurator.exclude_test_case.to_s
    }
  end

  # A failed link goes to the build step doctor before it is raised
  def generate_executable(context:, build_path:, executable:, objects:, flags:, lib_args:, lib_paths:, tool:, testable:)
    inputs = { tool: tool, objects: objects, executable: executable, flags: flags, lib_args: lib_args, lib_paths: lib_paths, testable: testable }

    @build_step_doctor.attend( step: :link, inputs: inputs ) do
      @generator.generate_executable_file(
        tool,
        context,
        objects.map { |v| "\"#{v}\"" },
        flags,
        executable,
        @file_path_utils.form_test_build_map_filepath( build_path, executable ),
        lib_args,
        lib_paths
      )
    end
  end

  def clean_test_results(path, test)
    @file_wrapper.rm_f( Dir.glob( File.join( path, test + '.*' ) ) )
  end

  def run_fixture(context:, test_name:, test_filepath:, executable:, result:, tool:, skipped: false)
    @generator.generate_test_results(
      tool:          tool,
      context:       context,
      test_name:     test_name,
      test_filepath: test_filepath,
      executable:    executable,
      result:        result,
      skipped:       skipped
    )
  end

  def convert_libraries_to_arguments()
    args = test_library_entries()
    if (defined? LIBRARIES_FLAG)
      args.map! { |v| LIBRARIES_FLAG.gsub( /\$\{1\}/, v ) }
    end
    return args
  end

  private

  # The :libraries entries a test links, whatever form each takes
  def test_library_entries()
    return ((@configurator.project_config_hash[:libraries_test] || []) + ((defined? LIBRARIES_SYSTEM) ? LIBRARIES_SYSTEM : [])).flatten
  end

  # Each test's mock preprocess paths by its name, composed once for all its mocks
  def test_mock_preprocess_paths(mocks)
    paths = {}
    mocks.each { |mock| paths[mock.testable.name] ||= @test_search_paths.mock_preprocess_paths( mock.testable ) }
    return paths
  end

  # Where stage 9 writes a mocked header's full expansion. Its line markers name each file it entered.
  def full_expansion(mock)
    return @file_path_utils.form_preprocessed_file_full_expansion_filepath( mock.details.source, mock.testable.name )
  end

  # Registers the headers the previous run's expansion entered, so an edit to one makes the target stale
  def register_previous_expansion(target, mock)
    expansion = full_expansion( mock )
    register_preprocessed_dependencies( target, expansion, mock.testable ) if @file_wrapper.exist?( expansion )
  end

  # Where CMock under :treat_inlines :include, or an FFF fake, writes a copy of the header it
  # reads: beside the mock, named as that header. Nil where a mock's own file is at that path
  # (`produced`), as when a real header is named like another mock, or the input itself is.
  def header_copy(details, output_path, produced)
    copy = File.join( output_path, File.basename( details.input ) )
    return (produced.include?( copy ) or copy == details.input) ? nil : copy
  end

  # Whether a mock under :treat_inlines :include is missing its copy. The mock would then include
  # the header itself, inline function bodies and all.
  def missing_header_copy?(details, output_path, produced)
    return false if details.partial or @configurator.cmock_treat_inlines != :include

    copy = header_copy( details, output_path, produced )
    return (!copy.nil? and !@file_wrapper.exist?( copy ))
  end

  # A generation without :include writes no copy, and an earlier one would stay for the mock's
  # #include to reach. One under :include writes a current copy in the same call that needs it.
  def discard_header_copy(details, output_path, produced)
    copy = header_copy( details, output_path, produced )
    @file_wrapper.rm_f( copy ) if copy and @file_wrapper.exist?( copy )
  end

  # Every mock's source and header, where stage 10 writes them
  def mock_files(mocks)
    return mocks.each_with_object( Set.new ) do |mock, files|
      directory = mock_directory( mock )
      [EXTENSION_CORE_SOURCE, mock_header_extension( mock.details )].each { |ext| files << File.join( directory, mock.details.name + ext ) }
    end
  end

  # The extension of a mock's header, the one its #include names, as CMock names the mock by
  # its header's own extension
  def mock_header_extension(details)
    ext = File.extname( details.include_path.to_s )
    return ext.empty? ? EXTENSION_CORE_HEADER : ext
  end

  # Where each non-Partial mock's copy of its header goes under :treat_inlines :include
  def header_copies(mocks)
    return mocks.each_with_object( Set.new ) do |mock, copies|
      copies << File.join( mock_directory( mock ), File.basename( mock.details.input ) ) unless mock.details.partial
    end
  end

  def mock_directory(mock)
    details = mock.details
    return @mock_locator.placement( mocks_root: mock.testable.paths[:mocks], subdir: details.path, include_path: details.include_path ).directory
  end

  # Yields each copy below `root`, a header with its mock beside it
  def each_copy(root)
    headers = root_headers( root )
    listed  = headers.to_set
    headers.each do |path|
      yield( path ) if listed.include?( mock_beside( path ) )
    end
  end

  # Puts each mock set aside below `root` back, and each copy where `keep` names it, removing
  # the other copies
  def restore_held_copies(root, keep)
    each_held( root, HELD_MOCK_SUFFIX ) { |held, mock| @file_wrapper.mv( held, mock ) }
    each_held( root, HELD_COPY_SUFFIX ) do |held, copy|
      keep.include?( copy ) ? @file_wrapper.mv( held, copy ) : @file_wrapper.rm_f( held )
    end
  end

  # Yields each file set aside below `root` with `suffix`, and its own path
  def each_held(root, suffix)
    @file_wrapper.directory_listing( FilePathUtils.glob( root, '**', "*#{suffix}" ) ).each do |path|
      yield( path, path.delete_suffix( suffix ) )
    end
  end

  # The header of the mock CMock writes beside a copy of the header at `path`, with the header's
  # own extension. A header named as its own mock, with no prefix or suffix, has none.
  def mock_beside(path)
    mock = MockNaminator.mock_name( path, prefix: @configurator.cmock_mock_prefix, suffix: @configurator.cmock_mock_suffix )
    return mock == path ? nil : mock
  end

  # The mock root of each test this run builds
  def run_mock_roots(state)
    return state.testables.each_value.filter_map { |testable| testable.paths[:mocks] }.uniq
  end

  # Every header below a mock root
  def root_headers(root)
    return @configurator.extension_header.flat_map do |ext|
      @file_wrapper.directory_listing( FilePathUtils.glob( root, '**', "*#{ext}" ) )
    end
  end

  # The settings that have a mock include its real header by `header_include` in place of
  # CMock's own text. `:orig_header_include` is Ceedling's, which CMock ignores and an FFF
  # fake reads. CMock keeps its own text under an :orig_header_include_fmt that takes no
  # respelling. It keeps it under :treat_inlines :include too, where its text reaches the copy
  # of the header it writes beside the mock. A fake writes no format.
  def header_include_overrides(header_include)
    return {} if header_include.nil?

    overrides = { orig_header_include: header_include }
    return overrides if @configurator.cmock_treat_inlines == :include or !@mock_locator.respellable_format?

    return overrides.merge( orig_header_include_fmt: @mock_locator.header_include_line( header_include ) )
  end

  # Compile a single C or assembly source file into an object file. Returns
  # whether a real compile actually happened, so the caller can report how
  # many objects across the whole build needed nothing done.
  #
  # A test file's own C compile (only) gets one extra check: isolate_sibling_headers
  # inspects its freshly-written .d file for a real header sharing a directory with
  # one this test mocks under inline handling, and compiles again with corrected search
  # paths if it finds one (compile_test_file). A failure still standing afterward, with
  # nothing to isolate or a retry that failed too, goes to the build step doctor before
  # it is raised.
  #
  # Any other source sharing a directory with a header mocked under inline shadowing
  # compiles from an isolated copy instead (compile_isolated_source).
  def compile_test_component(context:, test:, source:, object:, state:)
    testable     = state.testables[test.to_sym]
    defines      = testable.compile_defines
    search_paths = tailor_search_paths( search_paths: testable.search_paths, filepath: source )
    dependencies = @file_path_utils.form_test_dependencies_filepath( object, name: test, context: context )

    if !@configurator.extension_assembly.match?( source )
      flags = testable.compile_flags
      tool, flags, defines = resolve_compile_tool(
        context: context, operation: OPERATION_COMPILE_SYM, tool: @configurator.tools_test_compiler,
        flags: flags, defines: defines, module_name: test, source: source, object: object,
        partial_original: partials_source_object?( source, testable.partials.configs )
      )
      stale = register_and_check_object_staleness( object: object, source: source, dependencies: dependencies, flags: flags, defines: defines, search_paths: search_paths, tool: tool, isolation: testable.header_isolation )

      unless stale
        # A skipped compile still needs this test's search paths corrected the same
        # way a real compile would have left them -- otherwise every other object in
        # this test's build (compiled or skipped) would compute its own staleness
        # against paths that silently drift from whatever the last real compile
        # actually cached, forcing a recompile on every subsequent build regardless
        # of whether anything actually changed. The existing .d file already on disk
        # (from whichever run last actually compiled this file) is what a skip has
        # to go on -- there's no fresh one to write this run.
        if source == testable.filepath && @file_wrapper.exist_with_retry?( dependencies )
          apply_sibling_isolation( testable: testable, dependencies_filepath: dependencies )
        end

        return log_compile_skip( test: test, source: source )
      end

      # A module-under-test or support source mirrored into its own subdirectory needs that
      # subdirectory (and its dependencies-file counterpart) to actually exist before the
      # compiler can write there -- the test's own per-test directories are pre-created
      # upfront, but a mirrored subdirectory beneath one is not.
      @file_wrapper.mkdir( File.dirname( object ) )
      @file_wrapper.mkdir( File.dirname( dependencies ) )
      remove_last_compile( object, dependencies )

      arg_hash = {
        tool:         tool,
        module_name:  test,
        context:      context,
        source:       source,
        object:       object,
        search_paths: search_paths,
        flags:        flags,
        defines:      defines,
        list:         @file_path_utils.form_test_build_list_filepath( object ),
        dependencies: dependencies
      }

      compile_failure =
        if source == testable.filepath
          compile_test_file( arg_hash: arg_hash, testable: testable )
        else
          compile_test_source( arg_hash: arg_hash, testable: testable )
        end

      if compile_failure
        diagnose_compile_failure( compile_failure, arg_hash: arg_hash, testable: testable )
        raise compile_failure
      end

    elsif @configurator.test_build_use_assembly
      flags = testable.assembler_flags
      tool, flags, defines = resolve_compile_tool(
        context: context, operation: OPERATION_ASSEMBLE_SYM, tool: @configurator.tools_test_assembler,
        flags: flags, defines: defines, module_name: test, source: source, object: object,
        partial_original: partials_source_object?( source, testable.partials.configs )
      )
      stale = register_and_check_object_staleness( object: object, source: source, dependencies: dependencies, flags: flags, defines: defines, search_paths: search_paths, tool: tool, isolation: testable.header_isolation )

      return log_compile_skip( test: test, source: source ) unless stale

      @file_wrapper.mkdir( File.dirname( object ) )
      @file_wrapper.mkdir( File.dirname( dependencies ) )

      arg_hash = {
        tool:         tool,
        module_name:  test,
        context:      context,
        source:       source,
        object:       object,
        search_paths: search_paths,
        flags:        flags,
        defines:      defines,
        list:         @file_path_utils.form_test_build_list_filepath( object ),
        dependencies: dependencies
      }

      @generator.generate_object_file_asm( **arg_hash )

      # register_gcc_deps_file again to pick up the freshly-written `.d` file's current
      # header set (a no-op call here regardless, since the assembler tool has no
      # -MMD/-MF of its own) before recording this target's new baseline.
      @dependinator.register_gcc_deps_file( dependencies ) if @file_wrapper.exist_with_retry?( dependencies )
    else
      return false
    end

    @dependinator.mark_fresh( object )

    true
  end

  # The mocked header `source` would reach directly in place of its mock, or nil.
  #
  # With :treat_inlines set to :include, CMock writes an inline-stripped copy of a mocked
  # header into the mocks directory, first on the search path. A source sharing a directory
  # with the real header and quote-including it finds the real one first. Its inline bodies
  # then run in place of the mock. A Partial mock writes no such copy, and a test file
  # reaches its mocks by their own names.
  def inline_mocked_sibling_header(testable, source)
    return nil unless @configurator.project_use_mocks
    return nil unless @configurator.cmock_treat_inlines == :include
    return nil if source == testable.filepath

    directory = File.expand_path( File.dirname( source ) )

    (testable.mocks || {}).each_value do |details|
      next if details.partial || details.source.nil?
      next unless File.expand_path( File.dirname( details.source ) ) == directory

      header = File.basename( details.source )
      return details.source if @quote_include_isolator.includes_by_name?( source, header )
    end

    return nil
  end

  # Removes what an object's last compile left. A compile that fails lists only the headers it
  # got to, so an old object kept beside that list could look fresh to the next build, whatever
  # had changed in a header the list lacks.
  def remove_last_compile(object, dependencies)
    [object, dependencies, isolated_dependencies( dependencies )].each { |file| @file_wrapper.rm_f( file ) }
  end

  # The .d file of a compile with isolated headers
  def isolated_dependencies(dependencies)
    return "#{dependencies}.isolated_retry"
  end

  # Compiles a test's own file, and again with isolated headers when its .d file calls for
  # them. Returns the failure that stands, or nil.
  #
  # A first compile that failed may be repaired, so the isolated one is its next attempt. One
  # that passed left an object holding the real inline functions, so the isolated one is a
  # compile of its own that must pass too.
  #
  # The second form of the test's generated Partial headers (see each_form) can reach further
  # headers to isolate, so each compile that used it is followed by another look.
  def compile_test_file(arg_hash:, testable:)
    tried    = ORIGINAL_ATTEMPT
    attempts = test_file_attempts( arg_hash, testable ) { |isolated| tried = isolated }

    # A failure with the isolated headers is the one left to fix
    result = @compilation_retryinator.compile( arg_hash, attempts, report: :isolated_headers )
    settle_dependencies( result, tried, arg_hash, testable )
    return result.failure || compile_with_isolated_headers( result, arg_hash: arg_hash, testable: testable )
  end

  # Compiles a test file again where the compile that gave `last` as its result reached headers
  # still to isolate, and so on until one reaches no more. Returns the failure that stands, or nil.
  # The first form failed already where the second compiled, so only the second is tried, and the
  # first form's failure is the one that stands.
  def compile_with_isolated_headers(last, arg_hash:, testable:)
    # The first form gets one look, before its headers are isolated
    return nil if last.attempt.name == :isolated_headers

    isolated = isolated_headers_attempt( arg_hash: arg_hash, testable: testable )
    return nil if isolated.nil?

    forms  = each_form( isolated, arg_hash, testable )
    forms  = [forms.last] if Partials::TwoForms.second?( last.attempt )
    result = @compilation_retryinator.compile( arg_hash, forms )
    settle_dependencies( result, isolated, arg_hash, testable )
    failure = result.failure || compile_with_isolated_headers( result, arg_hash: arg_hash, testable: testable )
    return failure && ( last.failures.last || failure )
  end

  # Each way to compile a test's own file, worked out as the list is read. Yields the attempt
  # with isolated headers, once a failed first compile has shown there are some.
  def test_file_attempts(arg_hash, testable)
    return Enumerator.new do |list|
      original, second = each_form( ORIGINAL_ATTEMPT, arg_hash, testable )
      list << original
      isolated = isolated_headers_attempt( arg_hash: arg_hash, testable: testable )
      yield isolated if isolated
      (isolated ? each_form( isolated, arg_hash, testable ) : [second].compact).each { |attempt| list << attempt }
    end
  end

  # Compiles any other source of a test. Returns its failure, or nil. Its search paths are
  # already whatever the test file's own compile settled on (see stage_build_objects's
  # two-pass split).
  def compile_test_source(arg_hash:, testable:)
    shadowed_header = inline_mocked_sibling_header( testable, arg_hash[:source] )

    failure =
      if shadowed_header
        compile_isolated_source( arg_hash: arg_hash, testable: testable, header: shadowed_header )
      else
        compile_each_form( ORIGINAL_ATTEMPT, arg_hash, testable )
      end

    register_written_dependencies( testable, arg_hash[:dependencies] )
    return failure
  end

  # Compiles by `attempt` in each form, up to the first that works. Returns the failure that
  # stands, or nil.
  def compile_each_form(attempt, arg_hash, testable)
    result = @compilation_retryinator.compile( arg_hash, each_form( attempt, arg_hash, testable ) )
    settle_dependencies( result, attempt, arg_hash, testable )
    return result.failure
  end

  # `attempt`, and in a test with Partials, the same with the second form of their headers (see
  # Partials::TwoForms). Any C file of such a test may read them, through whatever it includes.
  def each_form(attempt, arg_hash, testable)
    return [attempt] if testable.partials.configs.empty?

    return Partials::TwoForms.attempts( attempt, arg_hash )
  end

  # Leaves the object one .d file, once `attempt` has been tried in each form it has. That file
  # names what every form read. A change to a header that failed the first form may let it
  # compile, and an object's form must follow from the files alone.
  def settle_dependencies(result, attempt, arg_hash, testable)
    _, second = each_form( attempt, arg_hash, testable )
    return if second.nil?

    written = second.changes[:dependencies]
    if result.failure.nil? and Partials::TwoForms.second?( result.attempt )
      lists = [first_form_dependencies( result, attempt ), written].compact
      lists.each { |list| add_dependencies( list, arg_hash[:dependencies], testable ) }
    end
    @file_wrapper.rm_f( written )
  end

  # The .d file `attempt` wrote apart from the lasting one, where its first form ran and failed.
  # Without a failure, the second form was the only one tried.
  def first_form_dependencies(result, attempt)
    return result.failures.empty? ? nil : attempt.changes[:dependencies]
  end

  # Puts one .d file's content ahead of the lasting one's, so the headers the object holds come
  # first. The lasting file names isolated headers by their originals.
  def add_dependencies(written, lasting, testable)
    return unless @file_wrapper.exist_with_retry?( written )

    restore_isolated_dependencies( testable, written )
    earlier = @file_wrapper.exist?( lasting ) ? @file_wrapper.read_binary( lasting ) : ''
    @file_wrapper.write( lasting, @file_wrapper.read_binary( written ) + earlier, 'wb' )
  end

  # Registers the .d file a compile just wrote, if it wrote one.
  #
  # gcc's dependency output is a side effect of preprocessing -- already written to
  # disk by the time a later parse/type-check phase can still fail -- so an original
  # attempt's own .d file is worth registering whether or not it went on to fail.
  # exist_with_retry? rides out the file briefly not yet being visible right after
  # the shell-out exits (a raw miss here silently drops this compile's discovered
  # header dependencies -- self-correcting into one extra recompile next run, but
  # worth riding out directly).
  def register_written_dependencies(testable, dependencies)
    return unless @file_wrapper.exist_with_retry?( dependencies )

    restore_isolated_dependencies( testable, dependencies )
    @dependinator.register_gcc_deps_file( dependencies )
  end

  # The attempt that compiles a test file with its isolated headers, or nil when the test file's
  # .d file shows none to isolate beyond those isolated already.
  #
  # This attempt's own .d file is never registered. The original's, with real headers and
  # real paths, stays the lasting record of this object's antecedents. The isolated copy is
  # always freshly derived from those same tracked files, so it never goes stale on its own.
  #
  # An object the real headers gave holds their inline functions, so it goes first. It can't stay
  # where this attempt fails.
  #
  # The .d file is looked for again after it is registered. One slow enough to miss its
  # registration still names the headers to isolate.
  def isolated_headers_attempt(arg_hash:, testable:)
    register_written_dependencies( testable, arg_hash[:dependencies] )
    return nil unless @file_wrapper.exist_with_retry?( arg_hash[:dependencies] )

    isolation = apply_sibling_isolation( testable: testable, dependencies_filepath: arg_hash[:dependencies] )
    return nil if isolation.nil?

    @file_wrapper.rm_f( arg_hash[:object] )
    search_paths = tailor_search_paths( search_paths: isolation[:search_paths], filepath: arg_hash[:source] )
    return CompilationRetryinator::Attempt.new(
      name:    :isolated_headers,
      changes: { search_paths: search_paths, dependencies: isolated_dependencies( arg_hash[:dependencies] ) }
    )
  end

  # The doctor sees the object's own .d file, whose paths are the real headers, whichever
  # attempt produced the failure
  def diagnose_compile_failure(failure, arg_hash:, testable:)
    inputs = arg_hash.slice( :tool, :source, :object, :search_paths, :flags, :defines, :dependencies )

    @build_step_doctor.diagnose( step: :compile, output: failure.shell_result[:output], inputs: inputs.merge( testable: testable ) )
  end

  # Compiles a source from a copy staged alone, returning any compile failure.
  #
  # With no real header beside the copy, its quoted #include of `header` reaches CMock's
  # inline-stripped copy on the search path. A #line directive keeps every report naming
  # the original. The original's directory follows all other search paths so its other
  # includes still resolve. The dependency file is restored before the copy is released,
  # so tracking never names a file that no longer exists.
  def compile_isolated_source(arg_hash:, testable:, header:)
    source = arg_hash[:source]

    msg = "Compiling an isolated copy of '#{source}' for this test because it shares a directory with " \
          "mocked header '#{header}', whose inline functions it would otherwise call instead of the mock."
    @loginator.log( msg, Verbosity::NORMAL, LogLabels::NOTICE )

    @quote_include_isolator.within( parent: testable.paths[:build], files: [source], preserve_location: true ) do |isolation|
      begin
        attempt = CompilationRetryinator::Attempt.new(
          name:    :isolated_copy,
          changes: {
            compile_source: isolation.copy_of( source ),
            search_paths:   arg_hash[:search_paths] + [File.dirname( source )]
          }
        )
        compile_each_form( attempt, arg_hash, testable )
      ensure
        @quote_include_isolator.restore_dependencies( isolation, arg_hash[:dependencies] )
      end
    end
  end

  def log_compile_skip(test:, source:)
    msg = @reportinator.generate_module_progress(
      operation:   'Skipping compilation for',
      module_name: test,
      filename:    File.basename( source )
    )
    @loginator.log( msg, Verbosity::OBNOXIOUS )
    false
  end

  # Lets a plugin swap in its own compiler tool (and adjust flags/defines) for a
  # particular build context -- e.g. Gcov/Bullseye's instrumented compilers -- via
  # pre_test_compile_register, *before* dependency-tracker meta is computed below, so a
  # plugin's own tool config is what actually drives that target's staleness rather
  # than the plain test compiler it's about to be swapped out for. The resolved
  # values are also what the real compile itself uses (see the two call sites
  # above), so the two can never disagree about which tool actually ran.
  #
  # `partial_original` marks the compile of a Partial's original source, whose object never
  # links, so a plugin can quiet it.
  def resolve_compile_tool(context:, operation:, tool:, flags:, defines:, module_name:, source:, object:, partial_original:)
    arg_hash = {
      context: context, operation: operation, tool: tool, flags: flags, defines: defines,
      module_name: module_name, source: source, object: object, partial_original: partial_original
    }
    @plugin_manager.pre_test_compile_register( arg_hash )
    return arg_hash[:tool], arg_hash[:flags], arg_hash[:defines]
  end

  # As resolve_compile_tool above, for the link step's own tool swap (pre_test_link_register),
  # e.g. Gcov/Bullseye's instrumented linkers.
  def resolve_link_tool(context:, tool:, flags:, executable:)
    arg_hash = { context: context, tool: tool, flags: flags, executable: executable }
    @plugin_manager.pre_test_link_register( arg_hash )
    return arg_hash[:tool], arg_hash[:flags]
  end

  # As resolve_compile_tool/resolve_link_tool above, for the test-fixture step's own
  # tool swap (pre_test_fixture_register), e.g. Valgrind wrapping the executable.
  # `target` (the fixture-run marker target -- see stage_execute) is included so a
  # plugin can register additional meta of its own against the same target, merging
  # with what this stage registers immediately after -- Dependinator#register is
  # additive across multiple calls for one target regardless of call order.
  def resolve_fixture_tool(context:, tool:, test_name:, target:)
    arg_hash = { context: context, tool: tool, test_name: test_name, target: target }
    @plugin_manager.pre_test_fixture_register( arg_hash )
    return arg_hash[:tool]
  end

  # Checks `dependencies_filepath` (this test's own most recent `.d` file, whether
  # freshly written by a real compile just now or left over from whichever run
  # last actually compiled it) for a sibling-header risk, and mutates `testable`
  # in place to apply whatever it finds -- the one path both a real compile and a
  # skipped one share, so search_paths reads the same way regardless of which one
  # happened this run. An isolation made earlier in the same compile is replaced.
  # Returns whatever isolate_sibling_headers itself returned.
  # BARRIER INVARIANT (see also stage_build_objects's own note): the writes below to
  # testable.search_paths/header_isolation are completely unguarded -- no mutex --
  # which is only safe because this method is only ever called while compiling a
  # test's own file, and stage_build_objects's two-pass split guarantees every other
  # object belonging to that same test compiles in a later, separate batch that starts
  # only after this one has fully finished. That ordering, not anything visible at
  # these two lines, is the entire safety argument -- do not call this from, or read
  # these fields during, a batch that could run concurrently with a test's own-file
  # compile.
  def apply_sibling_isolation(testable:, dependencies_filepath:)
    isolation = isolate_sibling_headers( testable: testable, dependencies_filepath: dependencies_filepath )
    return nil if isolation.nil?

    @quote_include_isolator.release( testable.header_isolation.dir ) if testable.header_isolation
    testable.search_paths     = isolation[:search_paths]
    testable.header_isolation = isolation[:isolation]

    isolation
  end

  # A mock or Partial substitutes a header only by way of search-path order -- a
  # module reaching the same real header a second way, unmocked, can slip past the
  # substitution entirely, silently, because C's own quote-include rule checks a
  # file's own directory before ever consulting a search path. A test file's own
  # freshly-compiled `.d` file already reveals every real header reachable from
  # it, mocked/Partialized or not, which is enough to know where that risk exists
  # even though it says nothing about whether any given occurrence actually won.
  #
  # Isolation can only redirect a quoted #include to a file of the same name earlier on the
  # search path. CMock writes one for each header it mocks under `:treat_inlines: :include`,
  # and nothing else does, so only those headers are considered (see
  # TestSubstitutions#shadowed_headers).
  #
  # For each such header, any other file sharing its real directory in that dependency
  # list, that itself actually #includes the real header by name, is staged, alone, into
  # an isolated directory -- with nothing else there for its own #include of the real
  # header to find, that #include is forced through the search paths that list CMock's
  # copy first. Actually #including the real header is the deciding signal, not mere
  # co-residency: most real projects keep every header in one shared directory as a
  # matter of ordinary convention, so "shares a directory" alone would flag nearly every
  # file in the project. Only one level deep: a directory elsewhere in the same
  # dependency list that shares no header with any of those mocks is shaped the same way,
  # but nothing designates which of its occupants should win, so nothing there is acted
  # on. Should the compilation fail with a collision there, the build step doctor's
  # shared-directory diagnosis explains it.
  #
  # Returns nil when nothing needs isolating that isn't isolated already; otherwise a hash of the search paths to
  # compile with (isolation directory listed first) and the isolation itself, for the
  # caller to track and eventually clean up.
  def isolate_sibling_headers(testable:, dependencies_filepath:)
    mocked_headers = @test_substitutions.shadowed_headers( testable )
    return nil if mocked_headers.empty?

    dependencies = listed_dependencies( dependencies_filepath )
    by_directory = dependencies.keys.group_by { |place| File.dirname( place ) }

    staged   = testable.header_isolation&.copies.to_h.keys
    isolated = []

    mocked_headers.each do |place, real_path|
      next unless dependencies.key?( place )

      basename = File.basename( real_path )
      siblings = dependencies.values_at( *(by_directory[File.dirname( place )] - [place]) )
      # A same-directory file is only a genuine risk if it actually #includes the
      # real header by name -- most real projects keep every header in one shared
      # directory, so "shares a directory" alone would flag nearly everything.
      siblings = siblings.select { |sibling| @quote_include_isolator.includes_by_name?( sibling, basename ) }
      next if siblings.empty?

      siblings.each do |sibling|
        isolated << sibling
        next if staged.include?( sibling )

        msg = "Isolated '#{sibling}' into its own directory for this test's build because it shares a " \
              "directory with '#{real_path}' and C conventions could bypass mock substitution leading to " \
              "false negative test failures or even test fixture crashes."
        @loginator.log( msg, Verbosity::NORMAL, LogLabels::NOTICE )
      end
    end

    return nil if (isolated - staged).empty?

    # Each copy names its original through #line, so diagnostics, __FILE__, debug info and
    # coverage data report the original
    isolation = @quote_include_isolator.isolate( parent: testable.paths[:build], files: isolated.uniq, preserve_location: true )

    { search_paths: [isolation.dir] + (testable.search_paths - [testable.header_isolation&.dir]), isolation: isolation }
  end

  # Every file a .d file lists, as `{ place => path }`. One file can be listed in two spellings,
  # and the first is kept.
  def listed_dependencies(filepath)
    listed = @gcc_dependency_parser.parse( @file_wrapper.read( filepath ) ).values.flatten
    placed = listed.uniq.map { |path| forward_slashes( path ) }.map { |path| [ListedPath.place( path ), path] }
    return placed.uniq( &:first ).to_h
  end

  # Clang writes `\` between directories on Windows. Elsewhere a `\` can be part of a filename.
  def forward_slashes(path)
    return ProjectPaths::WINDOWS ? path.tr( '\\', '/' ) : path
  end

  # Registers `object`'s antecedents (its source file, plus whatever headers
  # gcc's `-MMD -MF` discovered on the *previous* successful compile, if any)
  # and reports whether it needs (re)building. The previous run's `.d` file is
  # the only header list available before this run's compile has happened --
  # if headers changed, that's exactly what makes this stale. Nothing has just
  # written that file, so one look suffices: a clean build has none, and a missed
  # one leaves the object stale, forcing a recompile.
  #
  # A header isolation's directory takes a new name every build, so an object compiled
  # with it weighs the isolated originals in its place (see isolation_meta).
  def register_and_check_object_staleness(object:, source:, dependencies:, flags:, defines:, search_paths:, tool:, isolation: nil)
    meta = dependency_meta( flags: flags, defines: defines, tools: [tool], **isolation_meta( search_paths, isolation ) )

    @dependinator.register( object, files: [source], meta: meta )
    @dependinator.register_gcc_deps_file( dependencies ) if @file_wrapper.exist?( dependencies )
    @dependinator.stale?( object )
  end

  # The search paths and isolated originals an object's staleness weighs.
  #
  # The isolated originals stand in for the isolation directory, so a change to which
  # files are isolated still rebuilds the object while the directory's own name never
  # counts. The originals' contents are tracked through the object's restored .d file.
  def isolation_meta(search_paths, isolation)
    return { search_paths: search_paths } unless isolation && search_paths.include?( isolation.dir )

    return { search_paths: search_paths - [isolation.dir], isolated: isolation.copies.keys.sort }
  end

  # Rewrites a compile's .d file to name each isolated original in place of its copy.
  # The copies are removed once the compile stage ends, so a .d file naming one would
  # read as a vanished dependency on the next build.
  def restore_isolated_dependencies(testable, dependencies)
    return if testable.header_isolation.nil?

    @quote_include_isolator.restore_dependencies( testable.header_isolation, dependencies )
  end

  # Each framework/support source needs its own vendor path (and, for CMock and a
  # support file, other frameworks' vendor paths too, when those frameworks are also in
  # play) spliced in ahead of a test's ordinary search paths -- the vendor sources
  # themselves live outside any configured :test/:source/:support/:include root, so
  # without this they'd never resolve. An ordinary test source matches none of the
  # cases below and falls through to `search_paths` unchanged.
  def tailor_search_paths(filepath:, search_paths:)
    _search_paths =
      if filepath == File.join( PROJECT_BUILD_VENDOR_UNITY_PATH, UNITY_C_FILE )
        unity_search_paths()
      elsif @configurator.project_use_mocks and
            (filepath == File.join( PROJECT_BUILD_VENDOR_CMOCK_PATH, CMOCK_C_FILE ))
        cmock_search_paths()
      elsif @configurator.project_use_exceptions and
            (filepath == File.join( PROJECT_BUILD_VENDOR_CEXCEPTION_PATH, CEXCEPTION_C_FILE ))
        cexception_search_paths()
      elsif @configurator.collection_all_support.include?( filepath )
        support_file_search_paths( search_paths )
      else
        []
      end

    return search_paths if _search_paths.empty?

    return _search_paths.uniq
  end

  def unity_search_paths()
    @configurator.collection_paths_support + [PROJECT_BUILD_VENDOR_UNITY_PATH]
  end

  def cmock_search_paths()
    paths = @configurator.collection_paths_support + [PROJECT_BUILD_VENDOR_UNITY_PATH, PROJECT_BUILD_VENDOR_CMOCK_PATH]
    paths << PROJECT_BUILD_VENDOR_CEXCEPTION_PATH if @configurator.project_use_exceptions
    paths
  end

  def cexception_search_paths()
    @configurator.collection_paths_support + [PROJECT_BUILD_VENDOR_CEXCEPTION_PATH]
  end

  def support_file_search_paths(search_paths)
    paths = search_paths + @configurator.collection_paths_support + [PROJECT_BUILD_VENDOR_UNITY_PATH]
    paths << PROJECT_BUILD_VENDOR_CMOCK_PATH      if @configurator.project_use_mocks
    paths << PROJECT_BUILD_VENDOR_CEXCEPTION_PATH if @configurator.project_use_exceptions
    paths
  end

end
