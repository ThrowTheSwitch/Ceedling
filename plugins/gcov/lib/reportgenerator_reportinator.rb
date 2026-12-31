# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'benchmark'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/filesystem/file_path_utils'
require 'gcov_reportinator'

class ReportGeneratorReportinator < GcovReportinator

  NAME = 'ReportGenerator'

  def name; NAME; end

  attr_reader :artifacts_path

  def initialize(system_objects, config)
    super(config)

    @artifacts_path = GCOV_REPORT_GENERATOR_ARTIFACTS_PATH
    @summary        = ''
    @ceedling = system_objects

    # Validate the `reportgenerator` tool since it's used to generate reports
    @ceedling[:tool_validator].validate(
      tool: TOOLS_GCOV_REPORTGENERATOR_REPORT,
      boom: true
    )

    # Validate the `gcov` report tool since it's used to generate .gcov files processed by `reportgenerator`
    # Note: This gcov tool is a different configuration than the gcov tool used for coverage summaries
    @ceedling[:tool_validator].validate(
      tool: TOOLS_GCOV_REPORT,
      boom: true
    )

    # Convenient instance variable references
    @loginator     = @ceedling[:loginator]
    @reportinator  = @ceedling[:reportinator]
    @tool_executor = @ceedling[:tool_executor]
    @configurator  = @ceedling[:configurator]
    @batchinator   = @ceedling[:batchinator]
    @file_wrapper  = @ceedling[:file_wrapper]

    # Mutex that serializes each gcov subprocess + rename pair (see run_gcov).
    @gcov_cwd_mutex = Mutex.new
  end


  # Generate the ReportGenerator report(s) specified in the options.
  # Iterate coverage results using a listing of all .gcno files beneath GCOV_BUILD_OUTPUT_PATH.
  def generate_reports(opts)
    shell_result = nil
    total_time = Benchmark.realtime do
      rg_opts = collect_reportgenerator_opts(opts)

      log_report_intentions(opts)

      gcno_exclude_regex = build_gcno_exclude_regex(rg_opts)
      generate_gcov_files(gcno_exclude_regex)
      shell_result = run_reportgenerator(opts, rg_opts)
    end

    if shell_result
      shell_result[:time] = total_time
      print_shell_exec_time(shell_result)
    end
  end


  private

  # A dictionary of report types defined in this plugin to ReportGenerator report types.
  REPORT_TYPE_TO_REPORT_GENERATOR_REPORT_NAME = {
    ReportTypes::HTML_BASIC.upcase => "HtmlSummary",
    ReportTypes::HTML_DETAILED.upcase => "Html",
    ReportTypes::HTML_CHART.upcase => "HtmlChart",
    ReportTypes::HTML_INLINE.upcase => "HtmlInline",
    ReportTypes::HTML_INLINE_AZURE.upcase => "HtmlInline_AzurePipelines",
    ReportTypes::HTML_INLINE_AZURE_DARK.upcase => "HtmlInline_AzurePipelines_Dark",
    ReportTypes::MHTML.upcase => "MHtml",
    ReportTypes::TEXT.upcase => "TextSummary",
    ReportTypes::COBERTURA.upcase => "Cobertura",
    ReportTypes::SONARQUBE.upcase => "SonarQube",
    ReportTypes::BADGES.upcase => "Badges",
    ReportTypes::CSV_SUMMARY.upcase => "CsvSummary",
    ReportTypes::LATEX.upcase => "Latex",
    ReportTypes::LATEX_SUMMARY.upcase => "LatexSummary",
    ReportTypes::PNG_CHART.upcase => "PngChart",
    ReportTypes::TEAM_CITY_SUMMARY.upcase => "TeamCitySummary",
    ReportTypes::LCOV.upcase => "lcov",
    ReportTypes::XML.upcase => "Xml",
    ReportTypes::XML_SUMMARY.upcase => "XmlSummary",
  }

  REPORT_GENERATOR_SETTING_PREFIX = :gcov_report_generator

  # Declarative map of the ReportGenerator options with a plain 1:1 flag mapping.
  # :inline_value quotes flag and value together as a single CLI token (ReportGenerator's
  # `-key:value` syntax), unlike gcovr's `--flag "value"` two-token style. A few options
  # don't fit this 1:1 shape at all (createSubdirectoryForAllReportTypes is driven by
  # report count, not a config option; the two numberOfReports*InParallel settings both
  # derive from one :num_parallel_threads option) -- those stay explicit in
  # build_optional_args below rather than being forced into this table.
  REPORT_GENERATOR_COMMON_ARGS = {
    :history_directory => { type: :inline_value, flag: '-historydir:' },
    :plugins            => { type: :inline_value, flag: '-plugins:' },
    :assembly_filters    => { type: :inline_value, flag: '-assemblyfilters:' },
    :class_filters        => { type: :inline_value, flag: '-classfilters:' },
    :verbosity            => { type: :inline_value, flag: '-verbosity:' },
    :tag                  => { type: :inline_value, flag: '-tag:' },
  }.freeze

  # ReportGenerator's own analogue of gcovr's :fail_under_* family
  # (minimumCoverageThresholds:*, added ReportGenerator v5.1.23) -- same naming
  # convention and 1-100 validation as the gcovr side. Unlike gcovr's composite
  # bit-flagged exit code, a threshold violation here is just an ordinary non-zero
  # ReportGenerator exit -- run_reportgenerator already leaves :boom at its default
  # (true), so any violation already raises and is already caught by
  # Gcov#generate_coverage_reports's per-reportinator exception isolation.
  #
  # NOTE: like `settings:` above, `minimumCoverageThresholds:` takes NO leading `-`
  # -- confirmed directly against a real `reportgenerator` run (`-minimumCoverage...`
  # logs "Unknown command line parameter 'minimumCoverageThresholds'"; the dash-less
  # form is accepted). Caught by that same Docker verification before this shipped,
  # not after.
  REPORT_GENERATOR_THRESHOLD_ARGS = {
    :fail_under_line        => { type: :inline_integer_percent, flag: 'minimumCoverageThresholds:lineCoverage=' },
    :fail_under_branch      => { type: :inline_integer_percent, flag: 'minimumCoverageThresholds:branchCoverage=' },
    :fail_under_method      => { type: :inline_integer_percent, flag: 'minimumCoverageThresholds:methodCoverage=' },
    :fail_under_full_method => { type: :inline_integer_percent, flag: 'minimumCoverageThresholds:fullMethodCoverage=' },
  }.freeze

  # Map configured report types to ReportGenerator names, silently skipping unknowns.
  # Returns an array used to build both the -reporttypes: value and the report count.
  def build_report_types(opts)
    opts[:gcov_reports].filter_map { |r| REPORT_TYPE_TO_REPORT_GENERATOR_REPORT_NAME[r.upcase] }
  end


  # Build the optional ${6} argument string for ReportGenerator.
  # report_type_count drives the createSubdirectoryForAllReportTypes setting.
  #
  # NOTE: unlike every other option in this method, ReportGenerator's `settings:` keys
  # take NO leading `-` -- confirmed directly against a real `reportgenerator` run
  # (`-settings:...` logs "Unknown command line parameter 'settings'" and the setting
  # never applies; bare `settings:...` is accepted and the resolved Settings JSON
  # reflects it). This was mistakenly "fixed" once during this pass by matching the
  # dash convention every sibling option uses, then caught and reverted by that same
  # Docker verification -- left exactly as originally written, on purpose.
  def build_optional_args(rg_opts, report_type_count)
    args = build_args_from_table(rg_opts, REPORT_GENERATOR_COMMON_ARGS)
    args += build_args_from_table(rg_opts, REPORT_GENERATOR_THRESHOLD_ARGS, component_prefix: ':gcov ↳ :report_generator')

    args += "\"settings:createSubdirectoryForAllReportTypes=true\" " if report_type_count > 1
    unless rg_opts[:num_parallel_threads].nil?
      args += "\"settings:numberOfReportsParsedInParallel=#{rg_opts[:num_parallel_threads]}\" "
      args += "\"settings:numberOfReportsMergedInParallel=#{rg_opts[:num_parallel_threads]}\" "
    end

    args += build_custom_args(rg_opts[:custom_args])
    args.strip
  end


  # Get the ReportGenerator options from the project options.
  def collect_reportgenerator_opts(opts)
    # dup prevents repeated calls from accumulating mutations on the shared opts hash,
    # mirroring GcovrReportinator#collect_gcovr_opts' identical guard and rationale.
    _opts = opts[REPORT_GENERATOR_SETTING_PREFIX].dup

    # Auto-generate -filefilters: exclusion patterns for test paths and the build root.
    # These exclude test files and all generated/framework files from coverage reports.
    # User-provided :file_filters are placed first and take precedence.
    auto_excludes = build_filefilter_exclusions
    _opts[:file_filters] = ([_opts[:file_filters]] + auto_excludes)
      .compact.join(';').then { |s| s.empty? ? nil : s }

    # Insert an exclusion for Ceedling Partials that will merge with any other exclusions
    if @configurator.project_use_partials
      partials_exclude = '-' + PARTIAL_FILENAME_PREFIX + '*'
      _opts[:file_filters] = [_opts[:file_filters], partials_exclude].compact.join(';').then { |s| s.empty? ? nil : s }
    end

    return _opts
  end


  # Log the report generation heading and one NOTICE line per configured report type.
  def log_report_intentions(opts)
    @loginator.log( @reportinator.generate_heading("Running ReportGenerator Coverage Reports") )

    opts[:gcov_reports].each do |report|
      msg = @reportinator.generate_progress(
        "Generating #{report} coverage report in '#{GCOV_REPORT_GENERATOR_ARTIFACTS_PATH}/'"
      )
      @loginator.log( msg, Verbosity::NORMAL, LogLabels::NOTICE )
    end
  end


  # Build a Regexp that matches .gcno filepaths to be excluded from gcov processing,
  # combining user-specified patterns with internally-generated ones.
  # Returns nil when empty.
  def build_gcno_exclude_regex(rg_opts)
    data = build_exclusion_data
    gcno_exclusions = []

    # Collect user-specified coverage results exclusions.
    rg_opts[:gcov_exclude].each do |gcno_exclude_expression|
      next if gcno_exclude_expression.nil? || gcno_exclude_expression.empty?
      # Users may specify exclusion patterns ending in .gcov (matching gcov output files)
      # or .gcno (matching the coverage notes files we iterate). Strip either suffix —
      # both escaped regex form (\\.gcov) and plain (.gcov) — so the bare pattern remains.
      gcno_exclude_expression = gcno_exclude_expression.chomp("\\#{EXTENSION_GCOV}").chomp(EXTENSION_GCOV)
      # Strip any .gcno suffix as well; the regex built below appends \.gcno already,
      # so including it in the pattern would double it and prevent any match.
      gcno_exclude_expression = gcno_exclude_expression.chomp("\\#{EXTENSION_GCNO}").chomp(EXTENSION_GCNO)
      gcno_exclusions << gcno_exclude_expression
    end

    # Auto-generated exclusions: test files, matched anywhere a real basename could
    # appear. Mocks/runners/framework files are handled separately below, scoped to
    # :build_root -- see build_gcno_exclusions.
    auto = build_gcno_exclusions()
    gcno_exclusions += auto[:basename]

    patterns = []

    # User excludes + test_prefix. (\/|\\\\) matches the path separator preceding the
    # filename on both Unix and Windows, which prevents a fragment from accidentally
    # matching mid-path. \.gcno anchors to the file extension. User patterns are
    # intentionally not build-root-scoped -- a user may legitimately want to exclude
    # arbitrary paths anywhere in the tree.
    unless gcno_exclusions.empty?
      patterns << "(\/|\\\\)(#{gcno_exclusions.join('|')})\\#{EXTENSION_GCNO}"
    end

    # Mock/runner/framework fragments additionally require a :build_root path-segment
    # ancestor, since that's the only place these files are ever actually generated.
    # (^|[\/\\]) requires build_root to be a real path segment (not e.g. 'rebuild');
    # '.*' allows any subdirectory depth below build_root before the final
    # separator+basename.
    unless auto[:build_root_scoped].empty?
      build_root = Regexp.escape(strip_leading_dot_slash(data[:build_root].to_s))
      patterns << "(^|[\/\\\\])#{build_root}[\/\\\\].*[\/\\\\](#{auto[:build_root_scoped].join('|')})\\#{EXTENSION_GCNO}"
    end

    # nil when both buckets are empty so callers can skip the regex check entirely.
    patterns.empty? ? nil : Regexp.new(patterns.map { |p| "(?:#{p})" }.join('|'))
  end


  # Run gcov on every .gcno file found beneath GCOV_BUILD_OUTPUT_PATH, skipping those
  # that match gcno_exclude_regex. Within each directory, non-partial source files are
  # processed before their partial counterparts.
  def generate_gcov_files(gcno_exclude_regex)
    source_prefix = Dir.pwd + File::SEPARATOR

    # Collect unique directories under GCOV_BUILD_OUTPUT_PATH that contain .gcno files.
    # This covers both test-specific subdirs (tested sources) and the root dir itself
    # (untested sources placed there by process_untested_sources).
    # gcov handles a missing .gcda gracefully; it produces a .gcov with 0% coverage —
    # so no .gcda guard needed.
    gcno_dirs = @file_wrapper.directory_listing(File.join(GCOV_BUILD_OUTPUT_PATH, "**", "*#{EXTENSION_GCNO}"))
      .map { |f| File.dirname(f) }
      .uniq
      .sort

    # Pre-compute the sorted, filtered file list for each dir before dispatching.
    # filter_map drops empty dirs so Batchinator never queues no-op work items.
    work_items = gcno_dirs.filter_map do |gcno_dir|
      files = @file_wrapper.directory_listing(File.join(gcno_dir, "*#{EXTENSION_GCNO}"))
        # Patterns are written against build paths as they would read with no root shortened
        .reject { |f| gcno_exclude_regex && @ceedling[:file_path_utils].expanded_build_path( f ) =~ gcno_exclude_regex }
        # Sort to process non-partial source files before their partial counterparts.
        # Processing the coverage compiled version of the original source creates .gcov
        # files for more than the partial does (primarily header files),
        # but the .gcov file for the partial contains the correct coverage information.
        # So, we must process the original source first and then overwrite some of it
        # what it generates with partial .gcov generation.
        .sort_by { |f| File.basename(f).start_with?(PARTIAL_FILENAME_PREFIX) ? 1 : 0 }
      files.empty? ? nil : { gcno_dir: gcno_dir, gcno_files: files }
    end

    # Process each dir's gcov work in parallel across the thread pool. Within each dir
    # the sorted file list is walked sequentially, preserving partial/non-partial ordering.
    @batchinator.exec(workload: :compile, things: work_items) do |item|
      item[:gcno_files].each { |gcno_filepath| run_gcov(gcno_filepath, source_prefix) }
    end
  end


  # Run ReportGenerator if .gcov files are present. Returns the shell result, or nil
  # with a complaint log if no .gcov files were produced by the gcov step.
  def run_reportgenerator(opts, rg_opts)
    unless @file_wrapper.directory_listing(File.join(GCOV_BUILD_OUTPUT_PATH, "**", "*#{EXTENSION_GCOV}")).length > 0
      @loginator.log( "No ReportGenerator reports were written. Found no #{EXTENSION_GCOV} files in '#{GCOV_BUILD_OUTPUT_PATH}/'.", Verbosity::COMPLAIN )
      return nil
    end

    report_type_names = build_report_types(opts)
    collapsed = FilePathUtils.collapse_to_common_parents(opts[:collection_paths_source])

    command = @tool_executor.build_command_line(
      TOOLS_GCOV_REPORTGENERATOR_REPORT, [],
      "#{GCOV_BUILD_OUTPUT_PATH}/**/*#{EXTENSION_GCOV}",      # ${1} -reports:
      GCOV_REPORT_GENERATOR_ARTIFACTS_PATH,                   # ${2} -targetdir:
      report_type_names.join(';'),                            # ${3} -reporttypes:
      ".;#{collapsed.join(';')}",                             # ${4} -sourcedirs:
      # Always non-nil: collect_reportgenerator_opts unconditionally populates
      # it with at least the build-root exclusion from build_filefilter_exclusions.
      rg_opts[:file_filters],                                 # ${5} -filefilters:
      build_optional_args(rg_opts, report_type_names.length)  # ${6} optional args
    )

    return @tool_executor.exec( command )
  end


  # Build glob-wildcard exclusion strings for ReportGenerator's -filefilters: argument.
  # Excludes test source paths and the build root (which contains all generated and
  # framework files: mocks, test runners, Unity, CMock, etc.).
  def build_filefilter_exclusions
    data = build_exclusion_data
    patterns = []
    data[:test_paths].each do |path|
      patterns << "-./#{path}/**/*"
    end
    patterns << "-./#{data[:build_root]}/**/*"
    patterns
  end


  # Build filename-fragment patterns for the .gcno scan exclusion regex, split into two
  # buckets by how they must be anchored:
  #  - :basename           — test_prefix identifies a file by its own basename anywhere
  #    it may appear; already basename-anchored by the caller's enclosing
  #    "(\/|\\\\)...[^\/\\]*\.gcno" structure, no further scoping needed.
  #  - :build_root_scoped  — mock/runner/framework fragments identify files Ceedling
  #    itself generates exclusively under :build_root (mocks: configurator.rb
  #    populate_cmock_defaults; runners: configurator_builder.rb
  #    project_test_runners_path), so the caller additionally requires a :build_root
  #    path-segment ancestor for these -- their own fragments have no word boundary or
  #    other anchor within the basename itself.
  # .gcno basenames are simple (e.g. 'test_foo.gcno', not 'test_foo.c.gcno') -- confirmed
  # via form_test_object_filepath and Ruby's String#ext, which replaces rather than
  # appends the extension. [^\/\\]* exists to tolerate whatever characters follow the
  # prefix within the basename, not to skip an embedded source extension.
  # test_prefix/mock_prefix/mock_suffix are config-driven, so they're Regexp-escaped --
  # unescaped, a metacharacter in any (e.g. a literal '.') would silently over- or under-match.
  def build_gcno_exclusions
    data = build_exclusion_data
    # Use [^\/\\]* (no path separators) rather than .* to match filenames only.
    # Ceedling names build output dirs after test files (e.g. build/gcov/out/test_foo/),
    # so .* would greedily match test_foo/bar.c and exclude ALL production sources.
    {
      basename: [
        "#{Regexp.escape(data[:test_prefix].to_s)}[^\\/\\\\]*"   # test_foo.gcno
      ],
      build_root_scoped: [
        "#{Regexp.escape(data[:mock_prefix].to_s)}[^\\/\\\\]*#{Regexp.escape(data[:mock_suffix].to_s)}", # MockBar.gcno
        "[^\\/\\\\]*_runner[^\\/\\\\]*",                          # test_foo_runner.gcno
        Regexp.escape(File.basename(UNITY_C_FILE, '.*')),        # unity.gcno
        Regexp.escape(File.basename(CMOCK_C_FILE, '.*'))         # cmock.gcno
      ]
    }
  end


  # Run gcov on gcno_filepath (full path) from the unaltered working directory.
  # source_prefix is the absolute project root — passed as -s to strip absolute #line
  # directive paths to relative so gcov's -r filter accepts project sources while
  # system headers (which don't match the prefix) remain excluded.
  # gcov writes .gcov files into the CWD; this method moves each one to the same
  # directory as the .gcno file so coverage data stays co-located with its build output.
  # Non-fatal: gcov exits non-zero for a missing .gcda (untested source); continue execution.
  def run_gcov(gcno_filepath, source_prefix)
    # gcov must run in the same working directory used during compilation so it can
    # locate the .gcda data files produced at test-fixture execution time. However,
    # parallel test builds share source files (e.g. src/utils.c may be compiled into
    # every test executable that includes it), so each test's build directory holds its
    # own utils.c.gcno. When two threads call gcov concurrently on those files, both
    # write the same hash-named .gcov to the shared CWD (gcov uses --hash-filenames / -x
    # to derive output names from the source path, so identical source paths always
    # produce the same output filename). The second write clobbers the first before the
    # rename to each test's build sub-directory can complete, silently losing coverage
    # data. Serializing the exec+rename pair with a mutex eliminates the race at the cost
    # of sequentializing only this step; the per-dir glob/filter/sort work in
    # generate_gcov_files still runs in parallel across the Batchinator thread pool.
    @gcov_cwd_mutex.synchronize do
      command = @tool_executor.build_command_line(TOOLS_GCOV_REPORT, [], "\"#{gcno_filepath}\"", source_prefix)
      command[:options][:boom] = false

      shell_result = @tool_executor.exec( command )

      if @tool_executor.failed?( shell_result )
        @loginator.log(
          "Coverage reports may be incomplete. `gcov` could not process '#{gcno_filepath}' (exit #{shell_result[:status]&.exitstatus}).",
          Verbosity::COMPLAIN
        )
      end

      # gcov logs each file it creates, e.g.: Creating 'a1b2c3d4.gcov'
      # Scan for a space followed by any non-whitespace characters ending in EXTENSION_GCOV,
      # then capture any non-whitespace character immediately after the extension.
      # A space anchors the match to the start of the filename token in gcov's output.
      # If a closing character follows the extension, it is assumed to be paired with an
      # opening character directly before the filename; both are stripped, leaving only
      # the bare filename (e.g. 'file.gcov' → file.gcov).
      gcno_dir = File.dirname(gcno_filepath)

      # Find filename in `gcov` output
      shell_result[:output].scan(/ ([^\s]*#{Regexp.escape(EXTENSION_GCOV)})(\S?)/) do |gcov_token, closing_delim|
        gcov_file = closing_delim.empty? ? gcov_token : gcov_token[1..]
        dest = File.join(gcno_dir, File.basename(gcov_file))

        # Move the generated file after extracting its filename from `gcov` output
        @file_wrapper.mv(gcov_file, dest) if @file_wrapper.exist?(gcov_file) && gcov_file != dest
      end

      return shell_result
    end
  end

end
