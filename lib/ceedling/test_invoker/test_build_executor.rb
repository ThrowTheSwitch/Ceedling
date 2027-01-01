# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-25 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'set'
require 'ceedling/constants'
require 'ceedling/diagnostics/header_collision_guidance'
require 'ceedling/diagnostics/interrupted_tool'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/filesystem/project_paths'
require 'ceedling/partials/two_forms'
require 'ceedling/paths/listed_path'
require 'ceedling/paths/mock_naminator'
require 'ceedling/test_invoker/compilation_retryinator'
require 'ceedling/test_invoker/header_copy_selection'
require 'ceedling/test_invoker/lost_settings'
require 'ceedling/test_invoker/rejection_record'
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

  # The same compile once header copies have failed
  NO_COPIES_ATTEMPT = CompilationRetryinator::Attempt.new( name: :no_copies ).freeze

  # Which headers a test's compiles get copies of, most first (see header_copies_by_step). A file
  # can compile without a copy that stops it, or where the copy is found by fewer paths, so a failed
  # step is followed by the next.
  COPY_STEPS = [:every_copy, :near_copies, :near_copies_by_name].freeze

  # How a test's own compile stands: the attempt it reached, before its forms (see each_form), and
  # the headers whose copies that attempt used. After a step back, `rejected` holds the copies the
  # compiler rejected first, as `{ header => Bypass }`, and `failure` what it said. `rejections`
  # holds that failure and those of every further step. `read_apart` holds the
  # text of each .d file that an attempt with copies wrote of its own, and `reached_further` says
  # one named a file that the lasting .d file did not. `lost` holds each LostSettings::Loss of the
  # compile that worked, and `blamed` the copies that the failure left standing may come from.
  CopyTrial = Struct.new( :attempt, :used, :rejected, :failure, :rejections, :read_apart, :reached_further, :lost, :blamed, keyword_init: true ) do
    # The steps left to try. Without a step back that is every one, since each look at a .d file
    # may find more to copy.
    def steps
      return COPY_STEPS if failure.nil?

      return COPY_STEPS.drop_while { |step| step != attempt.name }
    end

    def without_copies?
      return attempt.name == :no_copies
    end

    # The step a next build starts from
    def step_name
      return attempt.name.to_s
    end
  end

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
  # header copies (made only while compiling a test's own file) may change that
  # testable's search paths; every other object in the same test needs to compile
  # against the changed paths, never the original ones, and a real barrier
  # between the two groups is the only way parallel compilation can guarantee that.
  #
  # BARRIER INVARIANT (see also stage_header_copies's own note): each pair below
  # runs through @batchinator.exec -- real worker threads via Parallel.map -- and
  # `compile_pass.call( test_file_pairs )` fully drains (Parallel.map blocks until
  # every thread in that call is done) before `compile_pass.call( other_pairs )`
  # even starts. That's what makes stage_header_copies's unguarded writes to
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

  # Any header copy staged for a testable during either compile batch
  # was scoped to this one build and is never a tracked dependency in its own right (see
  # stage_header_copies). Nothing past the compile stage still needs it, whether the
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
      testable.objects = testable.objects.reject { |object| originals.include?( object ) }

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
    inputs = {
      tool: tool, objects: objects, executable: executable, flags: flags, lib_args: lib_args, lib_paths: lib_paths, testable: testable,
      mocked_headers: generated_for_headers( testable )
    }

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
    @file_wrapper.rm_f( Dir.glob( FilePathUtils.glob( path, test + '.*' ) ) )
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
  # A test file's own C compile (only) gets one extra check. Its freshly-written .d file shows
  # each header that would bypass a mock, and the file is compiled again with copies of those
  # (compile_test_file). A failure still standing afterward goes to the build step doctor before
  # it is raised.
  #
  # Any other source compiles with the copies its test's own compile settled on, and again
  # without them where it must. One sharing a directory with a header mocked under inline
  # shadowing compiles from an isolated copy of its own (compile_isolated_source).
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
      stale ||= rejection_record( testable, dependencies, search_paths ).outdated?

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
          stage_header_copies( testable, settled_copies( testable, dependencies ) )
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
      write_header_copies( testable, search_paths )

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

      compile_failure, rejections, blamed =
        if source == testable.filepath
          compile_test_file( arg_hash: arg_hash, testable: testable )
        else
          compile_test_source( arg_hash: arg_hash, testable: testable )
        end

      if compile_failure
        diagnose_compile_failure( compile_failure, arg_hash: arg_hash, testable: testable, copied: blamed )
        raise compile_failure
      end

    elsif @configurator.test_build_use_assembly
      # A mock answers C calls alone, so assembly reads every header as it stands
      search_paths -= [testable.header_isolation&.dir]
      flags = testable.assembler_flags
      tool, flags, defines = resolve_compile_tool(
        context: context, operation: OPERATION_ASSEMBLE_SYM, tool: @configurator.tools_test_assembler,
        flags: flags, defines: defines, module_name: test, source: source, object: object,
        partial_original: partials_source_object?( source, testable.partials.configs )
      )
      stale = register_and_check_object_staleness( object: object, source: source, dependencies: dependencies, flags: flags, defines: defines, search_paths: search_paths, tool: tool )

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

      inputs = arg_hash.slice( :tool, :source, :object, :search_paths, :flags, :defines ).merge( testable: testable )
      @build_step_doctor.attend( step: :assemble, inputs: inputs ) { @generator.generate_object_file_asm( **arg_hash ) }

      # register_gcc_deps_file again to pick up the freshly-written `.d` file's current
      # header set (a no-op call here regardless, since the assembler tool has no
      # -MMD/-MF of its own) before recording this target's new baseline.
      @dependinator.register_gcc_deps_file( dependencies ) if @file_wrapper.exist_with_retry?( dependencies )
    else
      return false
    end

    record_built( object, rejections.to_a, rejection_record( testable, dependencies, search_paths ) )

    true
  end

  # Records an object as up to date, unless something other than the source had the compiler reject
  # its header copies. That may pass with no file on record changed, so the next build tries again.
  # The same words a second time stand, since a missing header may be missing for good.
  def record_built(object, rejections, record)
    outputs = rejections.map { |failure| failure.shell_result[:output] }.reject { |output| ToolchainOutput.blames_source?( output ) }
    record.remove if outputs.empty?
    return @dependinator.mark_fresh( object ) if outputs.empty? or record.repeated?( outputs )

    @dependinator.invalidate( object )
  end

  # The record of an object's last such rejection. A header its compiler missed could come to a
  # search path, or beside a file that the .d file lists. The copies' own directory is new each build.
  def rejection_record(testable, dependencies, search_paths)
    lasting = search_paths - [testable.header_isolation&.dir]
    return RejectionRecord.new( "#{dependencies}.rejection", @file_wrapper ) do
      listed = @file_wrapper.exist?( dependencies ) ? listed_dependencies( dependencies ).values : []
      lasting + listed.map { |path| File.dirname( path ) }
    end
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
    [object, dependencies, *spare_dependencies( dependencies ), step_record( dependencies )].each { |file| @file_wrapper.rm_f( file ) }
  end

  # The .d files a compile with isolated headers can write, one for each form (see each_form)
  def spare_dependencies(dependencies)
    first = isolated_dependencies( dependencies )
    return [first, Partials::TwoForms.second_dependencies( first )]
  end

  # The .d file of a compile with isolated headers
  def isolated_dependencies(dependencies)
    return "#{dependencies}.isolated_retry"
  end

  # Holds the step a test's compile settled on after a step back. With it, a build with nothing to
  # compile makes the same copies again, and finds each object of the test up to date.
  def step_record(dependencies)
    return "#{dependencies}.isolation"
  end

  # The copies the last compile of a test settled on
  def settled_copies(testable, dependencies)
    record = step_record( dependencies )
    step   = @file_wrapper.exist?( record ) ? @file_wrapper.read( record ).strip.to_sym : COPY_STEPS.first
    return COPY_STEPS.include?( step ) ? header_copies_by_step( testable, dependencies )[step] : nil
  end

  # Compiles a test's own file, and again with copies of the headers that its .d file shows to
  # bypass a mock. Returns the failure that stands, or nil, those that a step back got past, and the
  # copies the first may come from (see copies_blamed).
  #
  # The copies come next whether the first compile failed or not. They may repair a failure, and
  # an object that compiled holds the real inline functions. Where the copies fail, fewer are
  # tried, and then none.
  #
  # A copy, and the second form of the test's generated Partial headers (see each_form), can reach
  # further headers to copy, so a compile that reached any is followed by another look.
  def compile_test_file(arg_hash:, testable:)
    trial  = CopyTrial.new( attempt: ORIGINAL_ATTEMPT, rejections: [], read_apart: [] )
    result = compile_first( trial, arg_hash, testable )
    until ( steps = further_steps( trial, result, arg_hash, testable ) ).empty?
      result = compile_further( trial, result, steps, arg_hash, testable )
    end
    settle_copies( trial, arg_hash, testable ) unless result.failure
    return result.failure, trial.rejections, trial.blamed
  end

  # Compiles a test's own file as it stands, then with copies, then without them in the second
  # form of the Partial headers
  def compile_first(trial, arg_hash, testable)
    original, second = each_form( ORIGINAL_ATTEMPT, arg_hash, testable )

    return try_attempts( trial, arg_hash, testable ) do |list|
      list << original
      add_copies( list, trial, copies_to_try( trial, arg_hash, testable ), arg_hash, testable ) { |forms| forms }
      list << each_form( trial.attempt, arg_hash, testable ).last if second
    end
  end

  # Compiles a test's own file with the copies of `steps`, which its `last` compile called for.
  # Where they all fail, that last compile is repeated without copies, since its object is gone. A
  # first form that failed before isn't tried again.
  def compile_further(trial, last, steps, arg_hash, testable)
    second = Partials::TwoForms.second?( last.attempt )

    return try_attempts( trial, arg_hash, testable ) do |list|
      add_copies( list, trial, steps, arg_hash, testable ) { |forms| second ? forms.last( 1 ) : forms }
      forms = each_form( trial.attempt, arg_hash, testable )
      list << ( second ? forms.last : forms.first )
    end
  end

  # The steps left to try after a compile that worked, where it reached headers still to copy
  def further_steps(trial, result, arg_hash, testable)
    return [] if result.failure or trial.without_copies?
    return [] unless trial.attempt.name == :original or trial.reached_further or Partials::TwoForms.second?( result.attempt )

    return copies_to_try( trial, arg_hash, testable )
  end

  # Runs the attempts the block lists, up to the first that works. A failure with the copies near
  # a mocked header stands before any other, as the one left to fix.
  def try_attempts(trial, arg_hash, testable)
    tried    = []
    attempts = Enumerator.new do |list|
      yield Enumerator::Yielder.new { |attempt| list << attempt.tap { tried << [attempt, bypasses_staged( testable )] } }
    end

    result = run_attempts( attempts, arg_hash, testable, report: :near_copies_by_name )
    note_outcome( trial, tried, result, arg_hash, testable )
    settle_dependencies( result, trial.attempt, arg_hash, testable )
    keep_read_apart( trial, arg_hash, testable ) unless result.failure
    return result
  end

  # Keeps what the attempts say of the test's header copies, whether one worked or none did
  def note_outcome(trial, tried, result, arg_hash, testable)
    trial.used   = copies_used( testable, result, arg_hash )
    trial.lost   = settings_lost( testable, trial.used, result, arg_hash )
    trial.blamed = copies_blamed( tried, result )
    note_rejected_copies( trial, tried, result )
  end

  # Compiles by each of `attempts` up to the first that works, or to a compiler that was stopped
  # amid a test's header copies. That says nothing of the copies, and a compile without them could
  # work, so the build would settle on it.
  def run_attempts(attempts, arg_hash, testable, report: nil)
    stopped = ->( failure ) { !testable.header_isolation.nil? && InterruptedTool.by?( failure ) }
    return @compilation_retryinator.compile( arg_hash, attempts, report: report, final: stopped )
  end

  # Adds an attempt for each of `steps`, in each form the block picks. Once all have failed, the
  # copies are gone and `trial` stands at an attempt without them.
  def add_copies(list, trial, steps, arg_hash, testable)
    return if steps.empty?

    steps.each do |step, headers|
      remove_copies_attempt( trial, arg_hash, testable )
      trial.attempt = copies_attempt( step, headers, arg_hash, testable )
      yield( each_form( trial.attempt, arg_hash, testable ) ).each { |attempt| list << attempt }
    end

    remove_copies_attempt( trial, arg_hash, testable )
    discard_header_copies( testable )
    trial.attempt = NO_COPIES_ATTEMPT
  end

  # The headers to copy at each step left, as `[step, headers]`. Empty when the .d file calls for
  # no copy beyond those the test has. Two steps that copy the same are one.
  #
  # The .d file is looked for again after it is registered. One slow enough to miss its
  # registration still names the headers to copy.
  def copies_to_try(trial, arg_hash, testable)
    register_written_dependencies( testable, arg_hash[:dependencies] )
    return [] unless @file_wrapper.exist_with_retry?( arg_hash[:dependencies] )

    steps = steps_that_copy( trial.steps, header_copies_by_step( testable, arg_hash[:dependencies] ) )
    return [] if steps.empty? or ( steps.first.last.keys - staged_headers( testable ) ).empty?

    return steps
  end

  # Each of `steps` with its headers, where it has any. Of equal steps the last stays, so its
  # failure is reported under that name.
  def steps_that_copy(steps, copies)
    filled = steps.map { |step| [step, copies.fetch( step, {} )] }.reject { |_, headers| headers.empty? }
    return filled.reverse.uniq( &:last ).reverse
  end

  # The attempt that compiles a test file with copies of `headers`.
  #
  # It writes a .d file of its own. The original's, with real headers and real paths, is the
  # lasting record of this object's antecedents, and takes from this one what it lacks.
  def copies_attempt(step, headers, arg_hash, testable)
    stage_header_copies( testable, headers )
    search_paths = tailor_search_paths( search_paths: testable.search_paths, filepath: arg_hash[:source] )
    write_header_copies( testable, search_paths )

    return CompilationRetryinator::Attempt.new(
      name: step, changes: { search_paths: search_paths, dependencies: isolated_dependencies( arg_hash[:dependencies] ) }
    )
  end

  # Removes what an earlier attempt left. An object the real headers gave holds their inline
  # functions, and can't stay where the next attempt fails.
  def remove_copies_attempt(trial, arg_hash, testable)
    note_read_apart( trial, arg_hash, testable )
    [arg_hash[:object], *spare_dependencies( arg_hash[:dependencies] )].each { |file| @file_wrapper.rm_f( file ) }
  end

  # Notes what the attempts with the copies a test has now have read, by the originals' names
  def note_read_apart(trial, arg_hash, testable)
    return if testable.header_isolation.nil?

    written = spare_dependencies( arg_hash[:dependencies] ).select { |spare| @file_wrapper.exist?( spare ) }
    trial.read_apart.concat( written.map { |spare| testable.header_isolation.restore_paths( @file_wrapper.read( spare ) ) } )
  end

  # Adds to the lasting .d file what the attempts with copies read beyond it, if anything. A change
  # to one of those headers may let a rejected copy compile, or alter an object that holds one. What
  # the file says first stays first, in the paths the real headers were read by.
  def keep_read_apart(trial, arg_hash, testable)
    trial.reached_further = false
    note_read_apart( trial, arg_hash, testable )
    lasting = arg_hash[:dependencies]
    return if trial.read_apart.empty? or !@file_wrapper.exist?( lasting )

    known   = @file_wrapper.read( lasting )
    further = trial.read_apart.join
    return unless lists_more?( further, known )

    trial.reached_further = true
    @file_wrapper.write( lasting, known + further, 'wb' )
  end

  # Whether one .d file's text lists a file that another's does not
  def lists_more?(text, known)
    return ( places_listed( text ).keys - places_listed( known ).keys ).any?
  end

  # The headers whose copies led the compile that worked to a mock, from the .d file of its own
  def copies_used(testable, result, arg_hash)
    return [] if result.failure or testable.header_isolation.nil?

    written = result.attempt.changes.fetch( :dependencies, arg_hash[:dependencies] )
    named   = @quote_include_isolator.copies_named( testable.header_isolation, written )
    return named.empty? ? [] : copies_answered( testable, named, listed_dependencies( written ).keys )
  end

  # Those of `headers` whose #include reached the mock's copy of its header. Where a compile read
  # the real one first, by another way, its include guard left the mock's copy empty. `read` holds
  # the place of each file in the order the compile came to it.
  def copies_answered(testable, headers, read)
    copies = mock_copies( testable )
    return headers.select do |header|
      bypass     = bypasses_staged( testable ).fetch( header )
      next if bypass.text.nil?

      real       = ListedPath.place( bypass.mocked )
      copy, real = [ListedPath.place( copies.fetch( real ) ), real].map { |place| read.index( place ) }
      copy and ( real.nil? or copy < real )
    end
  end

  # The settings that the compile that worked made and that a mock's copy of a header did not take.
  # `used` holds the header copies that led it to mocks.
  def settings_lost(testable, used, result, arg_hash)
    copies = used.empty? ? {} : preprocessed_copies( testable )
    return [] if copies.empty?

    written = result.attempt.changes.fetch( :dependencies, arg_hash[:dependencies] )
    read    = paths_listed( testable.header_isolation.restore_paths( @file_wrapper.read( written ) ) )
    settled = ->( header, copy ) { @quote_include_isolator.settled_defaults( header: header, copy: copy ) }
    return LostSettings.new( @file_wrapper, copies, &settled ).among( read )
  end

  # The mocks' copies of headers that CMock read as preprocessed text, by header. No other can miss a
  # setting.
  def preprocessed_copies(testable)
    copies = mock_copies( testable )
    mocks  = mocks_of_headers( testable ).select { |details| mock_copy_traits( testable, details.source ).preprocessed }
    return mocks.to_h { |details| [details.source, copies.fetch( ListedPath.place( details.source ) )] }
  end

  # Those copies that a failure left standing may come from, as `{ header => searched }` (see
  # HeaderCopySelection::Bypass). None where a compile without copies first fails in the same words.
  # `tried` holds each attempt with its copies.
  def copies_blamed(tried, result)
    return {} if result.failure.nil?

    failed  = tried.zip( result.failures ).to_h { |(_, headers), failure| [failure, headers] }
    headers = failed.fetch( result.failure, {} )
    bare    = failed.select { |_, copied| copied.empty? }.keys
    return copied_paths( headers, result.failure, bare )
  end

  # The path by which the search paths find each of `headers`, unless one of the `bare` failures
  # opens with the error of `failure`
  def copied_paths(headers, failure, bare)
    error, *others = [failure, *bare].map { |failed| ToolchainOutput.first_error( failed.shell_result[:output] ) }
    return others.include?( error ) ? {} : headers.transform_values( &:searched )
  end

  # Keeps each failure with copies in the form that then worked without them, all or some, and the
  # copies of the first. A failure of the other form says nothing of the copies.
  def note_rejected_copies(trial, tried, result)
    return if result.failure

    found = rejections_among( tried.zip( result.failures ), Partials::TwoForms.second?( result.attempt ) )
    trial.rejected, trial.failure = found.first unless trial.failure
    trial.rejections.concat( found.map( &:last ) )
  end

  # The copies and the failure of each attempt that failed with copies, in the second form or not.
  # `tried` holds each attempt with its copies, and then its failure.
  def rejections_among(tried, second)
    failed = tried.select do |(attempt, headers), failure|
      !failure.nil? and !headers.empty? and Partials::TwoForms.second?( attempt ) == second
    end
    return failed.map { |(_, headers), failure| [headers, failure] }
  end

  # Records and explains a step back, and says which copies the test compiled with
  def settle_copies(trial, arg_hash, testable)
    source, dependencies = arg_hash.values_at( :source, :dependencies )
    # The last look at the .d file came before the compile without copies
    register_written_dependencies( testable, dependencies ) if trial.without_copies?
    note_copies_used( testable, source, trial.used, trial.lost )
    return if trial.failure.nil?

    @file_wrapper.write( step_record( dependencies ), trial.step_name )
    explain_rejected_copies( trial.failure, copies_given_up( trial, testable ), arg_hash, testable, copies_kept: staged_headers( testable ).any? )
  end

  # Those of the copies rejected first that the test no longer has, or can no longer find by a path
  # that it needs. The compile that worked read what it needs, so a copy among those is no loss.
  def copies_given_up(trial, testable)
    kept = bypasses_staged( testable )
    return trial.rejected.except( *trial.used ).reject { |header, bypass| kept[header] == bypass }
  end

  # Has the doctor explain a file that compiles only without header copies. The build goes on, but
  # its test may call the real inline functions the copies keep out. Where they keep none out,
  # nothing is lost. `rejected` holds the copies given up, as `{ header => Bypass }`.
  def explain_rejected_copies(failure, rejected, arg_hash, testable, copies_kept: false)
    return if rejected.each_value.none?( &:leaves_bodies_out )

    repaired = compile_case( failure, arg_hash, testable, copied: rejected.transform_values( &:searched ), copies_kept: copies_kept )
    @build_step_doctor.diagnose( outcome: :repaired, **repaired )
  end

  # Says once for each test and header that the test builds with a copy, and why, and which settings
  # that costs it
  def note_copies_used(testable, source, headers, lost)
    headers.each do |header|
      bypass = bypasses_staged( testable )[header]
      header, mocked = [header, bypass.mocked].map { |path| path.delete_prefix( './' ) }
      beside = File.dirname( bypass.text ) == '.' ? ' beside it' : ''
      msg    = "'#{testable.filepath}' builds with a copy of '#{header}', so that its #include \"#{bypass.text}\" reaches " \
               "this test's mock of '#{mocked}' and not the real header#{beside}."
      @loginator.log_once( msg, Verbosity::NORMAL, LogLabels::NOTICE, cause: [:header_copy, testable.filepath, header] )
    end
    warn_of_lost_settings( testable, source, lost )
  end

  # Warns once of each setting that a mock keeps from a test. An entry in :defines serves every test
  # that mocks the header, so the first to meet it speaks for all.
  def warn_of_lost_settings(testable, source, losses)
    losses.each do |loss|
      msg = HeaderCollisionGuidance.lost_setting( source: source.delete_prefix( './' ), test: testable.filepath, loss: loss )
      @loginator.log_once( msg, Verbosity::COMPLAIN, LogLabels::AUTO, cause: [:lost_setting, loss.header, loss.macro] )
    end
  end

  # Compiles any other source of a test. Returns what compile_source does. Its search paths are
  # already whatever the test file's own compile settled on (see stage_build_objects's
  # two-pass split).
  def compile_test_source(arg_hash:, testable:)
    shadowed_header = inline_mocked_sibling_header( testable, arg_hash[:source] )

    outcome =
      if shadowed_header
        compile_isolated_source( arg_hash: arg_hash, testable: testable, header: shadowed_header )
      else
        compile_source( ORIGINAL_ATTEMPT, arg_hash, testable )
      end

    register_written_dependencies( testable, arg_hash[:dependencies] )
    return outcome
  end

  # Compiles by `attempt` in each form, then without the test's header copies in each, up to the
  # first that works. Returns the failure that stands, or nil, those that a compile without the
  # copies got past, of which there is one at most, and the copies the first may come from.
  def compile_source(attempt, arg_hash, testable)
    with, forms = source_forms( attempt, arg_hash, testable )

    result = run_attempts( forms, arg_hash, testable )
    if result.failure or with.include?( result.attempt )
      note_source_copies( result, arg_hash, testable )
      settle_dependencies( result, attempt, arg_hash, testable )
    else
      rejection = settle_source_without_copies( result, forms, arg_hash, testable )
    end
    written_apart( forms ).each { |list| @file_wrapper.rm_f( list ) }
    return result.failure, [rejection].compact, source_copies_blamed( result, with, testable )
  end

  # As copies_blamed, for a source, whose attempts `with` the test's copies come first
  def source_copies_blamed(result, with, testable)
    return {} if result.failure.nil?

    return copied_paths( bypasses_staged( testable ), result.failure, result.failures.drop( with.size ) )
  end

  # `attempt` in each form, and those followed by the same without the test's header copies
  def source_forms(attempt, arg_hash, testable)
    with = each_form( attempt, arg_hash, testable )
    bare = without_copies( attempt, arg_hash, testable )
    return with, ( bare ? with + each_form( bare, arg_hash, testable ) : with )
  end

  # Keeps on record what every attempt read, and explains why a source compiled without copies.
  # `forms` holds each form with the copies, then each without them, in the same order. Returns
  # the failure with the copies.
  def settle_source_without_copies(result, forms, arg_hash, testable)
    failures = result.failures
    attempt, rejection = forms.zip( failures )[failures.length - forms.length / 2]
    explain_rejected_copies( rejection, copies_read_by( attempt, result, arg_hash, testable ), arg_hash, testable )
    written_apart( forms.first( failures.length + 1 ) ).each { |list| add_dependencies( list, arg_hash[:dependencies], testable ) }
    return rejection
  end

  # Those of a test's header copies that `attempt` read, as `{ header => Bypass }`, by the .d file
  # it wrote. Where that names none, as after a missing file, those whose originals the compile
  # that worked, `result`, read in their stead.
  def copies_read_by(attempt, result, arg_hash, testable)
    staged = bypasses_staged( testable )
    named  = @quote_include_isolator.copies_named( testable.header_isolation, attempt.changes.fetch( :dependencies, arg_hash[:dependencies] ) )
    return named.empty? ? those_listed( staged, result.attempt.changes.fetch( :dependencies, arg_hash[:dependencies] ) ) : staged.slice( *named )
  end

  # Those of `staged` whose originals a .d file lists, or all where there is none
  def those_listed(staged, dependencies)
    return staged unless @file_wrapper.exist_with_retry?( dependencies )

    listed = listed_dependencies( dependencies )
    return staged.select { |header, _| listed.key?( @quote_include_isolator.place_of( header ) ) }
  end

  # The .d files `attempts` write apart from the lasting one, in order
  def written_apart(attempts)
    return attempts.filter_map { |attempt| attempt.changes[:dependencies] }
  end

  # Says which copies a source compiled with. A runner calls no function of a mocked header.
  def note_source_copies(result, arg_hash, testable)
    return if arg_hash[:source] == testable.runner&.output_filepath

    used = copies_used( testable, result, arg_hash )
    note_copies_used( testable, arg_hash[:source], used, settings_lost( testable, used, result, arg_hash ) )
  end

  # `attempt` without the test's header copies on its search paths, or nil where there are none.
  # It writes a .d file of its own, so that the headers of the copies stay on record.
  def without_copies(attempt, arg_hash, testable)
    paths = arg_hash.merge( attempt.changes )[:search_paths]
    dir   = testable.header_isolation&.dir
    return nil unless paths.include?( dir )

    changes = { search_paths: paths - [dir], dependencies: isolated_dependencies( arg_hash[:dependencies] ) }
    return CompilationRetryinator::Attempt.new( name: :no_copies, changes: attempt.changes.merge( changes ) )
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

  # Asks the doctor about a failure that stands
  def diagnose_compile_failure(failure, arg_hash:, testable:, copied:)
    @build_step_doctor.diagnose( **compile_case( failure, arg_hash, testable, copied: copied ) )
  end

  # What the doctor needs of a failed compile. It sees the object's own .d file, whose paths are
  # the real headers, whichever attempt failed. `more` holds the inputs one outcome alone has.
  def compile_case(failure, arg_hash, testable, **more)
    inputs = arg_hash.slice( :tool, :source, :object, :search_paths, :flags, :defines, :dependencies )
    return { step: :compile, output: failure.shell_result[:output], inputs: inputs.merge( testable: testable, **more ) }
  end

  # Compiles a source from a copy staged alone. Returns what compile_source does.
  #
  # With no real header beside the copy, its quoted #include of `header` reaches CMock's
  # inline-stripped copy on the search path. A #line directive keeps every report naming
  # the original. The original's directory follows all other search paths so its other
  # includes still resolve. The dependency file is restored before the copy is released,
  # so tracking never names a file that no longer exists.
  def compile_isolated_source(arg_hash:, testable:, header:)
    source = arg_hash[:source]

    msg = "Compiling an isolated copy of '#{source}' for '#{testable.filepath}', because it shares a directory with the " \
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
        compile_source( attempt, arg_hash, testable )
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

  # Gives a test copies of `headers`, in place of any it has, and puts them first on its search
  # paths. Both a real compile and a skipped one come here, so the test's other objects read the
  # same search paths whichever happened. `headers` is one step of header_copies_by_step, or nil.
  #
  # BARRIER INVARIANT (see also stage_build_objects's own note): the writes to
  # testable.search_paths/header_isolation here and in discard_header_copies are completely
  # unguarded -- no mutex -- which is only safe because both are only ever called while compiling
  # a test's own file, and stage_build_objects's two-pass split guarantees every other
  # object belonging to that same test compiles in a later, separate batch that starts
  # only after this one has fully finished. That ordering, not anything visible at
  # these lines, is the entire safety argument -- do not call either from, or read
  # these fields during, a batch that could run concurrently with a test's own-file
  # compile.
  def stage_header_copies(testable, headers)
    discard_header_copies( testable )
    return if headers.to_h.empty?

    # Each copy names its original through #line, so diagnostics, __FILE__, debug info and
    # coverage data report the original
    kinds     = %i[near astray].to_h { |kind| [kind, headers.select { |_, bypass| bypass[kind] }.keys] }
    isolation = @quote_include_isolator.isolate_headers(
      parent: testable.paths[:build], headers: headers.keys, reach: header_reach( testable ),
      unsearched: headers.reject { |_, bypass| bypass.searched }.keys, **kinds
    )
    isolation.reasons = headers

    testable.search_paths     = [isolation.dir] + testable.search_paths
    testable.header_isolation = isolation
  end

  # Puts a test's header copies on the disk for a compile that searches them. Objects of one test
  # compile side by side, and the first writes for all.
  def write_header_copies(testable, search_paths)
    isolation = testable.header_isolation
    return if isolation.nil? or !search_paths.include?( isolation.dir )

    @quote_include_isolator.write_copies( isolation )
  end

  # Takes a test's header copies off its search paths and off the disk
  def discard_header_copies(testable)
    isolation = testable.header_isolation
    return if isolation.nil?

    @quote_include_isolator.release( isolation.dir )
    testable.search_paths     = testable.search_paths - [isolation.dir]
    testable.header_isolation = nil
  end

  # The originals of the copies a test has now
  def staged_headers(testable)
    return testable.header_isolation&.copies.to_h.keys
  end

  # What each of those copies is for, as `{ header => Bypass }`
  def bypasses_staged(testable)
    return testable.header_isolation&.reasons.to_h
  end

  # The headers to copy so that a test's mocks answer, by step, each as `{ header => Bypass }` (see
  # HeaderCopySelection).
  #
  # CMock writes a copy of each header it mocks under `:treat_inlines: :include`, and nothing else
  # does, so only those headers count (see TestSubstitutions#shadowed_headers), and only where the
  # .d file lists them.
  def header_copies_by_step(testable, dependencies_filepath)
    mocked = @test_substitutions.shadowed_headers( testable )
    return {} if mocked.empty?

    paths = paths_listed( @file_wrapper.read( dependencies_filepath ) )
    return {} if ( by_place( paths ).keys & mocked.keys ).empty?

    selection = HeaderCopySelection.new(
      isolator: @quote_include_isolator, reach: header_reach( testable ), paths: paths, mocked: mocked, test_file: testable.filepath
    ) { |real| mock_copy_traits( testable, real ) }
    return selection.by_step
  end

  # How the mock's copy of a mocked header compares with the header
  def mock_copy_traits(testable, real)
    place   = ListedPath.place( real )
    details = mocks_of_headers( testable ).find { |mock| ListedPath.place( mock.source ) == place }
    return @quote_include_isolator.mock_copy_traits( header: details.source, input: details.input, copy: mock_copies( testable ).fetch( place ) )
  end

  # The mocks of a test that CMock made from a project's header
  def mocks_of_headers(testable)
    return ( testable.mocks || {} ).each_value.reject { |details| details.partial or details.source.nil? }
  end

  # What the #includes of a test's build reach without its header copies
  def header_reach(testable)
    return @quote_include_isolator.header_reach(
      search_paths: testable.search_paths - [testable.header_isolation&.dir],
      mock_copies:  mock_copies( testable )
    ) { |place| mock_copy_traits( testable, place ).differs? }
  end

  # Where each mock of a test writes its copy of the header it mocks, by that header's place
  def mock_copies(testable)
    return mocks_of_headers( testable ).to_h do |details|
      [ListedPath.place( details.source ), File.join( mock_directory( MockWork.new( testable: testable, details: details ) ), File.basename( details.input ) )]
    end
  end

  # What CMock wrote for each mocked header that it also copies, as `{ header => [copy, mock's source] }`
  def generated_for_headers(testable)
    names  = mocks_of_headers( testable ).to_h { |details| [ListedPath.place( details.source ), details.name] }
    copies = mock_copies( testable )
    return @test_substitutions.shadowed_headers( testable ).slice( *names.keys ).to_h do |place, header|
      copy = copies.fetch( place )
      [header, [copy, File.join( File.dirname( copy ), names[place] + EXTENSION_CORE_SOURCE )]]
    end
  end

  # Every file a .d file lists, as `{ place => path }`
  def listed_dependencies(filepath)
    return places_listed( @file_wrapper.read( filepath ) )
  end

  # The same for a .d file's text
  def places_listed(text)
    return by_place( paths_listed( text ) )
  end

  # Each path a .d file's text lists, as spelled there
  def paths_listed(text)
    return @gcc_dependency_parser.parse( text ).values.flatten.uniq.map { |path| forward_slashes( path ) }
  end

  # One file can be listed in two spellings, and the first is kept
  def by_place(paths)
    return paths.map { |path| [@quote_include_isolator.place_of( path ), path] }.uniq( &:first ).to_h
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
