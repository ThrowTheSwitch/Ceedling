# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/includes/includes'
require 'ceedling/exceptions'
require 'ceedling/filesystem/path_matcher'
require 'ceedling/paths/matchinator'
require 'ceedling/paths/mock_naminator'
require 'ceedling/reportinator'

class Preprocessinator

  constructor(
    :preprocessinator_includes_handler,
    :preprocessinator_comment_stripper,
    :preprocessinator_file_assembler,
    :preprocessinator_reconstructor,
    :file_path_utils,
    :file_wrapper,
    :tool_executor,
    :plugin_manager,
    :configurator,
    :loginator,
    :reportinator
  )

  def setup
    # Aliases
    @includes_handler = @preprocessinator_includes_handler
    @file_assembler = @preprocessinator_file_assembler
    @comment_stripper = @preprocessinator_comment_stripper
    @reconstructor = @preprocessinator_reconstructor

    # Thread-safe per-file locking for YAML cache operations
    # Key: includes list filepath (String), Value: Mutex
    @file_locks = {}
    @file_locks_mutex = Mutex.new
  end

  # Extract bare includes (does not differentiate user/system) from a file, or nil when
  # the preprocessor failed. Called externally.
  def preprocess_bare_includes(filepath:, test:, search_paths:, flags:, defines:)
    # Pass-through
    return @includes_handler.extract_bare_includes(
      filepath:      filepath,
      test:          test,
      flags:         flags,
      search_paths:  search_paths,
      defines:       defines
      )
  end

  # A file run with -fdirectives-only, which evaluates #if and follows #includes while
  # keeping macros and line markers. Gives the raw output's path, or nil when the
  # preprocessor fails so the caller falls back for this file alone. `tool_args` are the
  # run's flags:, include_paths:, vendor_paths:, and defines:.
  def generate_directives_only_output(filepath:, test:, **tool_args)
    raw    = ensure_output_dir( @file_path_utils.form_preprocessed_file_raw_directives_only_filepath( filepath, test ) )
    result = run_preprocessor( @configurator.tools_test_file_directives_only_preprocessor, filepath, raw, **tool_args )

    if @tool_executor.failed?( result )
      return log_failure( "The preprocessor failed on '#{filepath}' with -fdirectives-only. Ceedling uses fallback preprocessing for it.", Verbosity::COMPLAIN )
    end

    strip_and_compact( filepath, test, raw )
    return raw
  end

  # Fallback's best-effort stand-in for directives-only output, from a preprocessor without
  # -fdirectives-only: a plain expansion whose line markers still name every file it
  # entered. Only those markers are read, so the expansion is neither stripped nor
  # compacted. Gives its path, or nil when the preprocessor fails.
  def generate_fallback_expansion_output(filepath:, test:, **tool_args)
    output = ensure_output_dir( @file_path_utils.form_preprocessed_file_fallback_expansion_filepath( filepath, test ) )
    result = run_preprocessor( @configurator.tools_test_file_full_preprocessor, filepath, output, **tool_args )

    if @tool_executor.failed?( result )
      msg = "'#{filepath}' may build with the wrong headers. The preprocessor could not expand it, so Ceedling takes its #includes from its text."
      return log_failure( msg, Verbosity::COMPLAIN )
    end

    return output
  end

  # The line markers of one preprocessor run's output, for a caller asking several things of
  # it. Each method below that takes `markers:` reads the output itself without them.
  def line_markers(preprocessed_filepath:)
    return @includes_handler.read_line_markers( preprocessed_filepath: preprocessed_filepath )
  end

  # Extract user includes from a file using directives-only output (or text-only fallback).
  # Called externally and internally by `preprocess_file_includes_common`.
  def preprocess_user_includes(name:, filepath:, directives_only_filepath:, fallback: false, defines: [], markers: nil)
    _preprocess_includes( :user, name: name, filepath: filepath,
                          directives_only_filepath: directives_only_filepath,
                          fallback: fallback, defines: defines, markers: markers )
  end

  # Extract system includes from a file using directives-only output (or text-only fallback).
  # Called externally and internally by `preprocess_file_includes_common`.
  def preprocess_system_includes(name:, filepath:, directives_only_filepath:, fallback: false, defines: [], markers: nil)
    _preprocess_includes( :system, name: name, filepath: filepath,
                          directives_only_filepath: directives_only_filepath,
                          fallback: fallback, defines: defines, markers: markers )
  end

  # Persists `includes` under a cache file keyed by `test` and `filepath`, so
  # `load_includes_list` can recall it later. Two callers share the pair, each already
  # knowing its target is stale:
  #  - Stage 4's first pass (TestBareIncludesExtractinator), for a test file's own bare
  #    #includes.
  #  - `preprocess_file_includes_common` below, for a mockable header's or a Partial
  #    file's #includes, from stage 9 and stages 6 and 7.
  # This method performs no freshness check of its own.
  def store_includes_list(test:, filepath:, includes:)
    _filepath = ensure_output_dir(
      @file_path_utils.form_preprocessed_includes_list_filepath( filepath, test )
    )

    cache_file_lock( _filepath ).synchronize do
      @includes_handler.write_includes_list( _filepath, includes )
    end
  end

  # Recalls an includes list previously written by `store_includes_list`.
  # Caller-gated the same way (see `store_includes_list` above): meaningful
  # only once the caller has already established the target is not stale,
  # since no freshness check is performed here.
  def load_includes_list(test:, filepath:)
    _filepath = @file_path_utils.form_preprocessed_includes_list_filepath( filepath, test )

    cache_file_lock( _filepath ).synchronize do
      msg = @reportinator.generate_module_progress(
        operation: "Loading #include statement listing file for",
        module_name: test,
        filename: File.basename(filepath)
        )
      @loginator.log( msg, Verbosity::OBNOXIOUS )

      includes = @includes_handler.load_includes_list( _filepath )

      header = "Loaded existing #include list from #{_filepath}:"
      @loginator.log_list( includes, header, Verbosity::DEBUG )

      includes
    end
  end

  # CMock copies a mockable header beside the mock under :treat_inlines :include, so each of its
  # #includes is written by a spelling the test's search paths reach its header by or, where no
  # spelling reaches it, by its absolute path (see HeaderSearch on spellings). Fallback's text
  # scan holds each as written, which names a header beside `filepath` first. Without a search
  # they stay as reconciled.
  def spelled(includes, search, filepath, fallback)
    return includes unless search

    return includes.map { |include| include.spelled_by( search, from: File.dirname( filepath ), resolved: !fallback ) }
  end

  def preprocess_mockable_header_file(
      test:,
      filepath:,
      directives_only_filepath:,
      fallback:,
      flags:,
      include_paths:,
      vendor_paths:,
      defines:,
      extras: false,
      include_search: nil
  )
    msg = @reportinator.generate_module_progress(
      operation: 'Preprocessing header file for follow-on mock handling',
      module_name: test,
      filename: File.basename( filepath )
    )
    @loginator.log( msg )

    preprocessed_filepath = @file_path_utils.form_preprocessed_file_filepath( filepath, test )

    plugin_arg_hash = {
      header_file:              filepath,
      preprocessed_header_file: preprocessed_filepath,
      test:                     test,
      flags:                    flags,
      include_paths:            include_paths,
      defines:                  defines      
    }

    # Trigger pre_mock_preprocessing plugin hook
    @plugin_manager.pre_mock_preprocess( plugin_arg_hash )

    arg_hash = {
      test:                      test,
      filepath:                  filepath,
      directives_only_filepath:  directives_only_filepath,
      fallback:                  fallback,
      flags:                     flags,
      vendor_paths:              vendor_paths,
      defines:                   defines
    }

    # Extract includes & log progress and details. stage_preprocess_mocks
    # (test_build_executor.rb) only ever calls this method once it has
    # already determined, via its own DependencyTracker target (antecedent +
    # the headers its full expansion entered + flags/defines/search_paths/extras
    # meta), that this header's preprocessing is stale, so the extraction below
    # always runs for real.
    includes = preprocess_file_includes_common( **arg_hash, include_search: include_search )
    includes = spelled( includes, include_search, filepath, fallback )

    header = "Discovered #includes for mockable header from #{filepath}:"
    @loginator.log_list( includes, header, Verbosity::OBNOXIOUS )

    arg_hash = {
      test:                      test,
      filepath:                  filepath,
      directives_only_filepath:  directives_only_filepath,
      fallback:                  fallback,
      flags:                     flags,
      include_paths:             include_paths,
      defines:                   defines,
      extras:                    extras
    }

    # `contents` & `extras` are arrays of text strings to be assembled in generating a new header file.
    # `extras` are macro definitions, pragmas, etc. needed for the special case of mocking `inline` function declarations.
    # `extras` are empty for any cases other than mocking `inline` function declarations
    # (We don't want to increase our chances of a badly generated file--extracting extras could fail in complex files.)
    contents, extras, include_guard = @file_assembler.collect_mockable_header_file_contents( **arg_hash )

    arg_hash = {
      filepath:              @file_path_utils.preprocessed_file_subpath( filepath ),
      preprocessed_filepath: preprocessed_filepath,
      contents:              contents,
      extras:                extras,
      includes:              includes,
      include_guard:         include_guard
    }

    # Create a reconstituted header file from preprocessing expansion and preserving any extras
    @file_assembler.assemble_preprocessed_header_file( **arg_hash )

    # Trigger post_mock_preprocessing plugin hook
    @plugin_manager.post_mock_preprocess( plugin_arg_hash )

    return preprocessed_filepath
  end

  # A Partial's header or source with its macros kept, reassembled with its reconciled
  # #includes for extraction to parse. `kind` is :header or :source. Gives the assembled
  # copy's path and the #includes. `directives_only_filepath` is the file's raw
  # -fdirectives-only output, which fallback has none of.
  def preprocess_partial_file(kind:, test:, filepath:, directives_only_filepath:, fallback:, **tool_args)
    noun = kind.to_s
    msg  = @reportinator.generate_module_progress(
      operation: "Preprocessing #{noun} file for follow-on Partials handling", module_name: test, filename: File.basename( filepath )
    )
    @loginator.log( msg )

    includes = preprocess_file_includes_common(
      test: test, filepath: filepath, directives_only_filepath: directives_only_filepath, fallback: fallback,
      **tool_args.except( :include_paths )
    )
    @loginator.log_list( includes, "Discovered #includes for Partial #{noun} from #{filepath}:", Verbosity::OBNOXIOUS )

    contents, extras = partial_file_contents( filepath, directives_only_filepath, fallback, tool_args[:defines] )
    assembled        = @file_path_utils.form_preprocessed_file_filepath( filepath, test )

    write_partial_file( kind, filepath, preprocessed_filepath: assembled, contents: contents, extras: extras, includes: includes )

    return assembled, includes
  end

  def preprocess_test_file(
      test:,
      filepath:,
      directives_only_filepath:,
      fallback:,
      includes:,
      flags:,
      include_paths:,
      defines:
    )
    msg = @reportinator.generate_module_progress(
      operation: 'Preprocessing test file',
      module_name: test,
      filename: File.basename( filepath )
    )
    @loginator.log( msg )

    preprocessed_filepath = @file_path_utils.form_preprocessed_file_filepath( filepath, test )

    plugin_arg_hash = {
      test_file:              filepath,
      preprocessed_test_file: preprocessed_filepath,
      test:                   test,
      flags:                  flags,
      include_paths:          include_paths,
      defines:                defines      
    }

    # Trigger pre_test_preprocess plugin hook
    @plugin_manager.pre_test_preprocess( plugin_arg_hash )

    # NOTE: No call to `preprocess_file_includes_common()` because we already have includes

    arg_hash = {
      test:                      test,
      filepath:                  filepath,
      directives_only_filepath:  directives_only_filepath,
      fallback:                  fallback,
      flags:                     flags,
      include_paths:             include_paths,
      defines:                   defines      
    }

    # `contents` & `extras` are arrays of text strings to be assembled in generating a new test file.
    # `extras` are test build directives TEST_SOURCE_FILE() and TEST_INCLUDE_PATH().
    contents, extras = @file_assembler.collect_test_file_contents( **arg_hash )

    arg_hash = {
      preprocessed_filepath: preprocessed_filepath,
      contents:              contents,
      extras:                extras,
      includes:              includes
    }

    # Create a reconstituted test file from preprocessing expansion and preserving any extras
    @file_assembler.assemble_preprocessed_code_file( **arg_hash )

    # Trigger post_test_preprocess plugin hook
    @plugin_manager.post_test_preprocess( plugin_arg_hash )

    return preprocessed_filepath
  end

  # A Partial's header or source in full expansion, where a macro hiding a decorator or a
  # call is visible. The expansion stays whole, since its line markers name every file it
  # entered. The file's own lines are written beside it as plain code, which
  # reconciliation parses. Gives that code's path.
  #
  # Nil when the preprocessor fails, so its caller reconciles nothing. A failure leaves
  # neither file behind, so an earlier run's expansion never passes for this one's.
  def generate_partial_expansion(filepath:, test:, **tool_args)
    progress = { operation: 'Full-preprocessing for Partial reconciliation', module_name: test, filename: File.basename( filepath ) }
    @loginator.log( @reportinator.generate_module_progress( **progress ) )

    raw    = ensure_output_dir( @file_path_utils.form_preprocessed_file_full_expansion_filepath( filepath, test ) )
    code   = @file_path_utils.form_preprocessed_file_expanded_code_filepath( filepath, test )
    result = run_preprocessor( @configurator.tools_test_file_full_preprocessor, filepath, raw, **tool_args )

    if @tool_executor.failed?( result )
      [raw, code].each { |path| @file_wrapper.rm_f( path ) }
      msg = "The Partial of '#{filepath}' may be wrong. The preprocessor could not expand that file, so Ceedling misses any " \
            '`static` or `inline` that a macro supplies.'
      return log_failure( msg, Verbosity::COMPLAIN )
    end

    contents = @file_assembler.collect_own_lines( source_filepath: filepath, preprocessed_filepath: raw )
    @file_assembler.assemble_preprocessed_code_file( preprocessed_filepath: code, contents: contents, extras: [], includes: [] )

    return code
  end

  ### Private ###
  private

  # Runs a preprocessor `tool` over `filepath` into `output`. A file's own search paths
  # come ahead of vendor paths, so a project header wins a name clash. `boom: false` keeps
  # a failing run from raising: ToolExecutor#exec would otherwise stop the build before the
  # caller could fall back in its own way. A failure here goes to no BuildStepDoctor
  # diagnosis. Several of these runs are expected to fail and fall back, so their output
  # yields little guidance (see diagnostics/DOCTOR.md).
  def run_preprocessor(tool, filepath, output, flags:, include_paths:, vendor_paths:, defines:)
    command = @tool_executor.build_command_line( tool, flags, filepath, output, defines, (include_paths + vendor_paths) )
    command[:options][:boom] = false

    return @tool_executor.exec( command )
  end

  # A Partial file's content lines and the extras written ahead of them. Fallback reads the
  # original file's text. Its reader skips every `#` line, so the file's macros and
  # pragmas are recovered separately as extras for extraction to see.
  def partial_file_contents(filepath, directives_only_filepath, fallback, defines)
    unless fallback
      return @file_assembler.collect_own_lines( source_filepath: filepath, preprocessed_filepath: directives_only_filepath, rejoin: false ), []
    end

    return @file_assembler.collect_file_contents_fallback( source_filepath: filepath, defines: defines ),
           @file_assembler.collect_macros_and_pragmas_fallback( source_filepath: filepath, defines: defines )
  end

  # A Partial's header is written with an include guard named for its path below its root,
  # so two same-named headers differ. A source has no guard.
  def write_partial_file(kind, filepath, **written)
    if kind == :header
      @file_assembler.assemble_preprocessed_header_file( filepath: @file_path_utils.preprocessed_file_subpath( filepath ), **written )
    else
      @file_assembler.assemble_preprocessed_code_file( **written )
    end
  end

  # Logs why a preprocessor run failed and gives the nil its caller returns
  def log_failure(msg, *log_args)
    @loginator.log( msg, *log_args )
    return nil
  end

  # Directives-only output keeps comments, so they are stripped before the code between
  # line markers is collected into a compacted file
  def strip_and_compact(filepath, test, raw)
    compacted = ensure_output_dir( @file_path_utils.form_preprocessed_file_compacted_directives_only_filepath( filepath, test ) )

    @comment_stripper.strip_file( raw )
    @reconstructor.compact_file_from_expansion( input_filepath: raw, source_filepath: filepath, output_filepath: compacted, rejoin: false )
  end

  # Creates a preprocessed artifact's own directory and hands the path back, so a caller
  # wraps it around the path it is already assigning. The directory may not exist yet: an
  # artifact mirrors its source's own namespace, while a test's flat preprocess
  # directories are created with the rest of its build paths, before any source is known.
  # The preprocessor tools write their output directly and would otherwise fail.
  def ensure_output_dir(filepath)
    @file_wrapper.mkdir( File.dirname( filepath ) )
    return filepath
  end

  # One Mutex per includes-cache file, so concurrent testables serialize on the exact
  # file they touch and nothing more. The map itself is guarded by @file_locks_mutex.
  def cache_file_lock(cache_filepath)
    @file_locks_mutex.synchronize { @file_locks[cache_filepath] ||= Mutex.new }
  end

  # User and system include extraction differ only in which handler pair they call and
  # one word in the debug log. `kind` is :user or :system; the accurate line-marker
  # extraction runs unless `fallback`, in which case the original file's text is scanned.
  def _preprocess_includes(kind, name:, filepath:, directives_only_filepath:, fallback:, defines:, markers:)
    includes =
      if fallback
        @includes_handler.public_send(
          "extract_#{kind}_includes_from_text",
          name: name, filepath: filepath, defines: defines
        )
      else
        @includes_handler.public_send(
          "extract_#{kind}_includes_preprocess",
          name: name, filepath: filepath, preprocessed_filepath: directives_only_filepath, markers: markers
        )
      end

    @loginator.log_list( includes, "Extracted #{kind} #includes from #{filepath}:", Verbosity::DEBUG )
    includes
  end

  # Extracts, reconciles, and persists a header or source file's user/system #includes.
  # Stage 9 calls it for mockable headers, and stages 6 and 7 for Partial files. Each
  # calls only once its own DependencyTracker target is stale, so the extraction always
  # runs for real.
  #
  # The file's own search paths take little part. The bare pass searches vendor paths alone,
  # and the user and system lists come from output a preprocessor already wrote. Only the
  # header behind an #include that output can't settle is searched for, through
  # `include_search`, a HeaderSearch.
  def preprocess_file_includes_common(
      test:,
      filepath:,
      directives_only_filepath:,
      fallback:,
      flags:,
      vendor_paths:,
      defines:,
      include_search: nil
  )
    msg = @reportinator.generate_module_progress(
      operation: "Extracting includes",
      module_name: test,
      filename: File.basename(filepath)
    )
    @loginator.log( msg, Verbosity::OBNOXIOUS )

    # Extract bare includes. The text scan below stands in for a failed run.
    live_includes = @includes_handler.extract_bare_includes(
      filepath:      filepath,
      test:          test,
      flags:         flags,
      search_paths:  vendor_paths,
      defines:       defines
    ) || []

    # Fallback has no directives-only output to resolve computed #includes from
    bare_includes = supplement_with_text_includes( filepath: filepath, bare: live_includes )
    markers       = nil
    unless fallback
      markers       = line_markers( preprocessed_filepath: directives_only_filepath )
      bare_includes = supplement_with_computed_includes(
        filepath: filepath, bare: bare_includes, directives_only_filepath: directives_only_filepath, markers: markers
      )
    end

    # Extract user includes
    user_includes = preprocess_user_includes(
      name:                     test,
      filepath:                 filepath,
      directives_only_filepath: directives_only_filepath,
      fallback:                 fallback,
      defines:                  defines,
      markers:                  markers
    )

    # Extract system includes
    system_includes = preprocess_system_includes(
      name:                     test,
      filepath:                 filepath,
      directives_only_filepath: directives_only_filepath,
      fallback:                 fallback,
      defines:                  defines,
      markers:                  markers
    )

    # Fallback has no line markers to say which header an #include entered
    entered = {}
    unless fallback
      entered = entered_includes(
        filepath: filepath, directives_only_filepath: directives_only_filepath, markers: markers,
        user: user_includes, live: live_includes, search: include_search
      )
    end

    includes = reconcile_includes(
      bare: bare_includes, user: user_includes, system: system_includes, test_filepath: filepath, entered: entered, search: include_search
    )

    store_includes_list( filepath: filepath, test: test, includes: includes )

    return includes
  end

  # A bare list with the file's own literal #include lines added. The gcc bare pass runs
  # on an isolated copy that can never open another header, so an #include guarded by a
  # macro another header defines evaluates false there and drops out. The text scan
  # evaluates nothing and still lists it. Each added entry is only a candidate:
  # reconciliation keeps it only if the accurate directives-only pass also reports it.
  #
  # A supplement, not a replacement: gcc resolves an #include whose target is a macro
  # given on the command line, where a text scan finds no filename at all.
  def supplement_with_text_includes(filepath:, bare:)
    return union_includes( bare, @includes_handler.extract_bare_includes_from_text( filepath: filepath ) )
  end

  # A bare list with the #includes a macro names, as the preprocessor's line-marker output
  # resolved them. Neither bare pass sees one whose macro comes from another header: the
  # gcc pass can't open that header, and the text scan has no filename to find. The same
  # reconciliation safety applies. Without line-marker output there is nothing to add.
  def supplement_with_computed_includes(filepath:, bare:, directives_only_filepath:, markers: nil)
    computed = @includes_handler.extract_computed_includes( filepath: filepath, directives_only_filepath: directives_only_filepath, markers: markers )
    return union_includes( bare, computed )
  end

  # The header each literal #include of a file entered, as { text => path }, where two headers
  # share its filename (see PreprocessinatorIncludesHandler#extract_entered_includes)
  def entered_includes(filepath:, directives_only_filepath:, markers:, user:, live:, search: nil)
    return @includes_handler.extract_entered_includes(
      filepath: filepath, preprocessed_filepath: directives_only_filepath, markers: markers, user: user, live: live, search: search
    )
  end

  # The user files a preprocessor's output entered, which that output depends on
  def preprocessed_dependencies(preprocessed_filepath:)
    return @includes_handler.extract_preprocessed_dependencies( preprocessed_filepath: preprocessed_filepath )
  end

  # The merge step every includes-reconciliation site shares: intersect a bare list
  # against the accurate user/system lists, log a NOTICE on any genuinely ambiguous
  # `#include` (its text matches several headers, and `entered` names none of them), and --
  # for the mockable-header/Partial path -- drop a header whose mock is also present.
  # `preprocess_file_includes_common` above and stage 4's third pass
  # (TestIncludesReconcilinator) build their own three lists and own their own caching;
  # only this middle is common. `search` is the HeaderSearch of the file's compile, or nil.
  def reconcile_includes(bare:, user:, system:, test_filepath:, entered: {}, search: nil, drop_mocked: true)
    includes = Includes.reconcile(
      bare: bare, user: user, system: system, test_filepath: test_filepath, entered: entered
    ) do |text, chosen, passed_over|
      read = user.map( &:filepath ) & [chosen, *passed_over]
      msg  = ambiguous_include_guidance( test_filepath, text, chosen, read, search )
      @loginator.log_once( msg, Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:ambiguous_include, test_filepath, text, chosen, read] )
    end

    if drop_mocked
      Includes.sanitize!( includes ) do |include, all|
        all.include?( MockNaminator.mock_name( include.filename, prefix: @configurator.cmock_mock_prefix, suffix: @configurator.cmock_mock_suffix ) )
      end
    end

    includes
  end

  # Guidance for an #include whose text matches several headers. `read` lists them in the order
  # the preprocessor read them. The first is chosen, unless the text is another's whole path.
  def ambiguous_include_guidance(filepath, text, chosen, read, search)
    written = @includes_handler.written_include( filepath, text )
    reason  = (chosen == read.first) ? 'the first one read' : 'the one whose whole path it writes'
    advice  = [longer_include_advice( written, text, chosen, read, search )]

    # A header can be in a directory that doesn't lead Ceedling to its source. The directive works
    # in a test file alone.
    advice << "If the test then doesn't link that header's source file, name it with TEST_SOURCE_FILE()." if @configurator.collection_all_tests.include?( filepath )

    return Reportinator.generate_guidance(
      lead:     "'#{filepath}' may build with the wrong header. Its #include #{written} matches more than one header " \
                "the preprocessor read, and Ceedling chose '#{chosen}', #{reason}.",
      notes:    read.map { |header| "'#{header}'" },
      options:  advice.join( ' ' ),
      headings: { notes: 'HEADERS READ' }
    )
  end

  # The example names one of the other headers alone. It is a path the compiler finds the
  # header by, or else one it will find once the directory that path starts in is listed. With
  # no `search`, the message can't tell which, so it doesn't mention the directory.
  def longer_include_advice(written, text, chosen, read, search)
    advice  = "If that's the wrong header, write more of its path in the #include"
    paths   = (read - [chosen]).map { |header| [header, Includes.disambiguating_user_include_path( read, header )] }
    reached = paths.map { |header, path| [header, reaching( search, header, path, read )] }

    header, path = longer_include( reached, text ) || longer_include( paths, text )
    return "#{advice}." if header.nil?

    example = "#{advice}, as in #include #{written[0]}#{path}#{written[-1]}"
    return "#{example}." if search.nil? || reached.include?( [header, path] )

    return "#{example}, and add '#{start_directory( header, path )}' to :paths ↳ :include so the compiler finds it."
  end

  # A path that `search` finds `header` by, and that no other header read ends with, or nil.
  # `path` is the one to prefer.
  def reaching(search, header, path, read)
    found = search&.spelling( header, preferring: path )
    return found if !found.nil? && read.one? { |other| Matchinator.trailing?( other, found, key: Matchinator::EXACT ) }
  end

  # The first header whose path here is longer than `text`, with that path, or nil
  def longer_include(paths, text)
    return paths.find { |_header, path| !path.nil? && Matchinator.segments( path ).length > Matchinator.segments( text ).length }
  end

  # The directory that `path`, the end of a header's own path, starts in
  def start_directory(header, path)
    dir = PathMatcher.strip_tail( header, path )
    return dir == '.' || dir.end_with?( '/' ) ? dir : "#{dir}/"
  end

  # Deduplicated by filepath, not filename: two entries sharing only a basename, such as
  # "hw/config.h" and "app/config.h", are different files, and reconciliation tells them
  # apart by their resolved paths (Includes.reconcile)
  def union_includes(bare, more)
    return (bare + more).uniq( &:filepath )
  end

  # These sit beside the orchestration that first used them, but each is self-contained.
  # Stage 4's passes call the supplements, reconciliation, and dependency extraction, and
  # the integration tier drives `preprocess_file_includes_common` against real GCC output.
  public :preprocess_file_includes_common, :reconcile_includes, :supplement_with_text_includes, :supplement_with_computed_includes, :entered_includes, :preprocessed_dependencies

end
