# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/exceptions'
require 'ceedling/constants'
require 'ceedling/filename_extension'
require 'ceedling/filesystem/file_path_utils'
require 'ceedling/paths/matchinator'
require 'gcov_types'
require 'gcov_reportinator'
require 'gcovr_thresholds'

class GcovrReportinator < GcovReportinator

  NAME = 'Gcovr'

  def name; NAME; end

  attr_reader :artifacts_path

  GCOVR_SETTING_PREFIX = :gcov_gcovr

  # Version floors for options whose behavior depends on the installed gcovr.
  # Checked upfront in initialize, once, rather than left to surface as gcovr's
  # own opaque CLI error or silently dropped -- either of which would leave a
  # configured feature quietly never actually active. :mcdc's value comes from
  # the top-level :gcov config (see initialize), not the :gcovr sub-namespace
  # the other two live under -- enforce_version_gates! doesn't care where its
  # opts hash came from, so both are checked together in one call.
  VERSION_GATES = {
    :mcdc => {
      min: [8, 0],
      message: ":gcov ↳ :mcdc ➡️ Modified condition/decision coverage reporting requires gcovr %{req} " \
                "or higher (found %{found})"
    },
    # A distinct, later addition than :decisions -- confirmed directly against real gcovr
    # 6.0, which rejects --fail-under-decision outright as an unrecognized argument.
    :fail_under_decision => {
      min: [7, 0],
      message: ":gcov ↳ :gcovr ↳ :fail_under_decision ➡️ requires gcovr %{req} or higher (found %{found})"
    },
    :decisions => {
      min: [5, 1],
      message: ":gcov ↳ :gcovr ↳ :decisions ➡️ requires gcovr %{req} or higher (found %{found})"
    },
    # Report formats gate on whether :gcov ↳ :reports names them
    :jacoco => {
      min: [7, 0],
      message: ":gcov ↳ :reports ➡️ JaCoCo reports require gcovr %{req} or higher (found %{found})"
    },
    # ReportGenerator also writes lcov, so this gate applies only when gcovr is lcov's sole utility
    :lcov => {
      min: [7, 0],
      message: ":gcov ↳ :reports ➡️ LCOV reports require gcovr %{req} or higher (found %{found})"
    },
  }.freeze

  # Declarative map of :gcov ↳ :gcovr options handled identically regardless of report
  # type (HTML/XML/JSON/text all share these) -- built once per generate_reports() call
  # and passed down rather than re-collected inside every args_builder_* method.
  # :branches/:sort_uncovered/:sort_percentage swap to their gcovr 7.0+ replacement flag
  # names (the pre-7.0 names still work but are deprecated) -- one row each documents both
  # the old and new mapping instead of a separate version-conditional code block.
  GCOVR_COMMON_ARGS = {
    :report_include        => { type: :value,   flag: '--filter' },
    :gcov_filter            => { type: :value,   flag: '--gcov-filter' },
    :gcov_exclude            => { type: :value,   flag: '--gcov-exclude' },
    :exclude_directories     => { type: :value,   flag: '--exclude-directories' },
    :branches                => { type: :boolean, flag: ->(v) { ToolVersionGating.min_version?(v, 7, 0) ? '--txt-metric branch' : '--branches' } },
    :sort_uncovered          => { type: :boolean, flag: ->(v) { ToolVersionGating.min_version?(v, 7, 0) ? '--sort uncovered-number' : '--sort-uncovered' } },
    :sort_percentage         => { type: :boolean, flag: ->(v) { ToolVersionGating.min_version?(v, 7, 0) ? '--sort uncovered-percent' : '--sort-percentage' } },
    :print_summary           => { type: :boolean, flag: '--print-summary' },
    :gcov_executable         => { type: :value,   flag: '--gcov-executable' },
    :exclude_unreachable_branches => { type: :boolean, flag: '--exclude-unreachable-branches' },
    :exclude_throw_branches  => { type: :boolean, flag: '--exclude-throw-branches' },
    :use_gcov_files          => { type: :boolean, flag: '--use-gcov-files' },
    :gcov_ignore_parse_errors => { type: :boolean, flag: '--gcov-ignore-parse-errors' },
    :keep                    => { type: :boolean, flag: '--keep' },
    :delete                  => { type: :boolean, flag: '--delete' },
    :threads                 => { type: :integer, flag: '-j' },
    # Merge mode is only available and relevant as of gcovr 6.0; silently omitted (not
    # raised) below that -- unlike VERSION_GATES above, an older gcovr simply never
    # merges function variants rather than the plugin blocking the whole build over it.
    :merge_mode_function     => { type: :value,   flag: '--merge-mode-functions', min_version: [6, 0] },
    # :decisions here is a derived value (see args_builder_common) -- gcovr treats
    # --fail-under-decision as a no-op without --decisions also present, so
    # :fail_under_decision being set implies this flag automatically.
    :decisions               => { type: :boolean, flag: '--decisions' },
    :fail_under_line         => { type: :integer_percent, flag: '--fail-under-line' },
    :fail_under_branch       => { type: :integer_percent, flag: '--fail-under-branch' },
    :fail_under_decision     => { type: :integer_percent, flag: '--fail-under-decision' },
    :fail_under_function     => { type: :integer_percent, flag: '--fail-under-function' },
    :source_encoding         => { type: :value, flag: '--source-encoding' },
    :object_directory        => { type: :value, flag: '--object-directory' },
  }.freeze

  def initialize(system_objects, config)
    super(config)

    @artifacts_path = GCOV_GCOVR_ARTIFACTS_PATH
    @summary        = ''
    @ceedling = system_objects

    # Validate the gcovr tool since it's used to generate reports
    @ceedling[:tool_validator].validate(
      tool: TOOLS_GCOV_GCOVR_REPORT,
      boom: true
    )

    # Convenient instance variable references
    @loginator = @ceedling[:loginator]
    @reportinator = @ceedling[:reportinator]
    @tool_executor = @ceedling[:tool_executor]
    @configurator = @ceedling[:configurator]

    check_config_options()

    @gcovr_version = get_gcovr_version()

    gcovr_opts = @config[GCOVR_SETTING_PREFIX] || {}

    enforce_version_gates!(
      {
        :mcdc                 => @configurator.gcov_mcdc,
        :fail_under_decision  => gcovr_opts[:fail_under_decision],
        :decisions            => gcovr_opts[:decisions],
        :jacoco               => report_enabled?( @config, ReportTypes::JACOCO ),
        :lcov                 => report_enabled?( @config, ReportTypes::LCOV ) && !report_generator_enabled?,
      },
      @gcovr_version,
      VERSION_GATES
    )

    @lcov_supported = lcov_supported?()
  end

  # Generate the gcovr report(s) specified in the options.
  # Sets @summary when :print_summary is enabled; Gcov#generate_coverage_reports logs it.
  def generate_reports(opts)
    gcovr_opts        = collect_gcovr_opts(opts)
    exception_on_fail = !!gcovr_opts[:exception_on_fail]
    args_common       = args_builder_common(gcovr_opts, @gcovr_version)

    @loginator.log(@reportinator.generate_heading("Running Gcovr Coverage Reports"))

    # gcovr 4.2+ can produce all report formats in one invocation;
    # earlier versions require a separate call for each format.
    if min_version?(@gcovr_version, 4, 2)
      generate_reports_modern(gcovr_opts, args_common, exception_on_fail)
    else
      generate_reports_legacy(gcovr_opts, args_common, exception_on_fail)
    end

    # Text report is always a standalone gcovr invocation regardless of version.
    generate_text_report(gcovr_opts, args_common, exception_on_fail) if report_enabled?(gcovr_opts, ReportTypes::TEXT)
  end

  ### Private ###

  private

  # Build the gcovr report generation common arguments.
  # --root and --exclude are passed as positional args ${1} and ${2} to the tool executor
  # and are not included in the string returned by this method.
  def args_builder_common(gcovr_opts, gcovr_version)
    args = ""
    args += "--config \"#{gcovr_opts[:config_file]}\" " if config_file_in_use?(gcovr_opts)

    # #1159 -- applied even with a :config_file: in use (unlike every other option below):
    # this is the escape hatch for whatever gcovr flag Ceedling has no named option for (e.g.
    # limiting gcovr's search root), so it needs to keep working right alongside a config file,
    # not be deferred to it. Mirrors ReportGeneratorReportinator#build_optional_args' identical
    # :custom_args: handling for the ReportGenerator side (both call the shared base-class
    # build_custom_args).
    args += build_custom_args(gcovr_opts[:custom_args])

    # When a config file is provided, defer all other options to it.
    # This prevents Ceedling from overriding config file values with its CLI arguments.
    # --root (${1}) is always passed; --exclude (${2}) is nil when a config file is present,
    # so the tool executor omits those flags and the config file governs exclusions.
    return args if config_file_in_use?(gcovr_opts)

    # --fail-under-decision is a no-op to gcovr without --decisions also present (that's
    # what actually turns decision-coverage analysis on) -- :fail_under_decision implies
    # it automatically so the threshold option can never be configured into silently
    # failing outright. initialize already guarantees the gcovr version needed for
    # whichever of the two triggered this.
    gcovr_opts[:decisions] = true if gcovr_opts[:decisions] || !gcovr_opts[:fail_under_decision].nil?

    args += build_args_from_table(
      gcovr_opts, GCOVR_COMMON_ARGS,
      version: gcovr_version, component_prefix: ":gcov ↳ :gcovr"
    )

    return args
  end


  # Build the gcovr Cobertura XML report generation arguments.
  def args_builder_cobertura(gcovr_opts, use_output_option=false)
    args = ""

    # Determine if the Cobertura XML report is enabled. Defaults to disabled.
    if report_enabled?(gcovr_opts, ReportTypes::COBERTURA)
      artifacts_file_cobertura = artifact_file(gcovr_opts, :cobertura_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_COBERTURA)

      args += "--xml-pretty " if gcovr_opts[:cobertura_pretty] && !config_file_in_use?(gcovr_opts)
      args += "--xml #{use_output_option ? "--output " : ""} \"#{artifacts_file_cobertura}\" "
    end

    return args
  end


  # Build the gcovr SonarQube report generation arguments.
  def args_builder_sonarqube(gcovr_opts, use_output_option=false)
    args = ""

    # Determine if the gcovr SonarQube XML report is enabled. Defaults to disabled.
    if report_enabled?(gcovr_opts, ReportTypes::SONARQUBE)
      artifacts_file_sonarqube = artifact_file(gcovr_opts, :sonarqube_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_SONARQUBE)

      args += "--sonarqube #{use_output_option ? "--output " : ""} \"#{artifacts_file_sonarqube}\" "
    end

    return args
  end


  # Build the gcovr JSON report generation arguments.
  def args_builder_json(gcovr_opts, use_output_option=false)
    args = ""

    # Determine if the gcovr JSON report is enabled. Defaults to disabled.
    if report_enabled?( gcovr_opts, ReportTypes::JSON )
      artifacts_file_json = artifact_file(gcovr_opts, :json_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_JSON)

      args += "--json-pretty " if gcovr_opts[:json_pretty] && !config_file_in_use?(gcovr_opts)
      # Note: In gcovr 4.2, the JSON report is output only when the --output option is specified.
      # Hopefully we can remove --output after a future gcovr release.
      args += "--json #{use_output_option ? "--output " : ""} \"#{artifacts_file_json}\" "
    end

    return args
  end


  # Build the gcovr JaCoCo XML report generation arguments.
  # gcovr's --jacoco-pretty implies --jacoco, but both are given so the artifact path is explicit.
  def args_builder_jacoco(gcovr_opts)
    return '' unless report_enabled?( gcovr_opts, ReportTypes::JACOCO )

    artifacts_file_jacoco = artifact_file( gcovr_opts, :jacoco_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_JACOCO )

    args = ''
    args += '--jacoco-pretty ' if gcovr_opts[:jacoco_pretty] && !config_file_in_use?( gcovr_opts )

    return args + "--jacoco \"#{artifacts_file_jacoco}\" "
  end


  # Build the gcovr LCOV report generation arguments.
  # The comment and test name are withheld with a config file, which then supplies them.
  def args_builder_lcov(gcovr_opts)
    return '' unless @lcov_supported && report_enabled?( gcovr_opts, ReportTypes::LCOV )

    artifacts_file_lcov = artifact_file( gcovr_opts, :lcov_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_LCOV )

    args = ''
    if !config_file_in_use?( gcovr_opts )
      args += "--lcov-comment \"#{gcovr_opts[:lcov_comment]}\" " unless gcovr_opts[:lcov_comment].nil?
      args += "--lcov-test-name \"#{gcovr_opts[:lcov_test_name]}\" " unless gcovr_opts[:lcov_test_name].nil?
    end

    return args + "--lcov \"#{artifacts_file_lcov}\" "
  end


  # gcovr writes LCOV from 7.0. With ReportGenerator also enabled, an older gcovr leaves lcov
  # to ReportGenerator rather than stopping the build, and says so. The gate above covers
  # gcovr as lcov's sole utility.
  def lcov_supported?
    return true if min_version?( @gcovr_version, 7, 0 )
    return false unless report_enabled?( @config, ReportTypes::LCOV )

    @loginator.log(
      ":gcov ↳ :reports ➡️ Gcovr LCOV reports require gcovr 7.0 or higher (found " \
      "#{@gcovr_version.major}.#{@gcovr_version.minor}). Only ReportGenerator generates lcov.",
      Verbosity::COMPLAIN
    )

    return false
  end


  def report_generator_enabled?
    return Array( @config[:gcov_utilities] ).any? { |utility| utility.casecmp?( GCOV_UTILITY_NAME_REPORT_GENERATOR ) }
  end


  # Build the gcovr HTML report generation arguments.
  def args_builder_html(gcovr_opts, use_output_option=false)
    args = ""

    # Determine if the gcovr HTML report is enabled.
    html_enabled = report_enabled?(gcovr_opts, ReportTypes::HTML_BASIC) ||
                   report_enabled?(gcovr_opts, ReportTypes::HTML_DETAILED)

    if html_enabled
      artifacts_file_html = artifact_file(gcovr_opts, :html_artifact_filename, GCOV_GCOVR_ARTIFACTS_FILE_HTML)

      is_html_report_type_detailed = (gcovr_opts[:gcov_html_report_type].is_a? String) && (gcovr_opts[:gcov_html_report_type].casecmp("detailed") == 0)

      args += "--html-details " if is_html_report_type_detailed || report_enabled?(gcovr_opts, ReportTypes::HTML_DETAILED)

      # These options duplicate settings a gcovr configuration file would provide, so they're
      # withheld when :config_file is set to avoid silently overriding the file's values.
      if !config_file_in_use?(gcovr_opts)
        args += "--html-title \"#{gcovr_opts[:html_title]}\" " unless gcovr_opts[:html_title].nil?
        args += "--html-absolute-paths " if gcovr_opts[:html_absolute_paths]
        args += "--html-encoding \"#{gcovr_opts[:html_encoding]}\" " unless gcovr_opts[:html_encoding].nil?

        [:html_medium_threshold, :html_high_threshold].each do |opt|
          args += "--#{opt.to_s.tr('_','-')} #{gcovr_opts[opt]} " unless gcovr_opts[opt].nil?
        end
      end

      # The following option must be appended last for gcovr version <= 4.2 to properly work.
      args += "--html #{use_output_option ? "--output " : ""} \"#{artifacts_file_html}\" "
    end

    return args
  end


  # Generate a gcovr text report.
  # @summary is set by run_gcovr when :print_summary is enabled.
  def generate_text_report(gcovr_opts, args_common, boom)
    args_text = ""
    message_text = "Generating a text coverage report"

    default_txt = File.join(GCOV_GCOVR_ARTIFACTS_PATH, GCOV_GCOVR_DEFAULT_TEXT_ARTIFACT_FILENAME)
    artifacts_file_txt = artifact_file(gcovr_opts, :text_artifact_filename, default_txt)
    args_text += "--output \"#{artifacts_file_txt}\" "
    message_text += " in '#{GCOV_GCOVR_ARTIFACTS_PATH}'"

    msg = @reportinator.generate_progress(message_text)
    @loginator.log(msg, Verbosity::NORMAL)

    run_gcovr( gcovr_opts, (args_common + args_text), boom )
  end


  # gcovr 4.2+ supports all output formats in a single invocation.
  # Accumulate per-format args and track which formats are active for progress logging.
  # As required by gcovr 4.2, --html arguments must be appended last.
  # @summary is set by run_gcovr when :print_summary is enabled.
  def generate_reports_modern(gcovr_opts, args_common, exception_on_fail)
    reports = []
    args    = args_common

    args += (_args = args_builder_cobertura(gcovr_opts, false))
    reports << "Cobertura XML" unless _args.empty?

    args += (_args = args_builder_sonarqube(gcovr_opts, false))
    reports << "SonarQube" unless _args.empty?

    args += (_args = args_builder_json(gcovr_opts, true))
    reports << "JSON" unless _args.empty?

    args += (_args = args_builder_jacoco(gcovr_opts))
    reports << "JaCoCo XML" unless _args.empty?

    args += (_args = args_builder_lcov(gcovr_opts))
    reports << "LCOV" unless _args.empty?

    # --html must be last (gcovr 4.2 requirement)
    args += (_args = args_builder_html(gcovr_opts, false))
    reports << "HTML" unless _args.empty?

    reports.each do |report|
      @loginator.log(
        @reportinator.generate_progress("Generating #{report} coverage report in '#{GCOV_GCOVR_ARTIFACTS_PATH}/'"),
        Verbosity::NORMAL, LogLabels::NOTICE
      )
    end

    # Skip the gcovr call entirely when no format added arguments.
    return if args == args_common

    run_gcovr(gcovr_opts, args, exception_on_fail)
  end


  # gcovr 4.1 and earlier support only HTML and Cobertura XML, and each must be
  # generated with a separate gcovr call. SonarQube and JSON are unavailable.
  # @summary is set by run_gcovr when :print_summary is enabled.
  def generate_reports_legacy(gcovr_opts, args_common, exception_on_fail)
    args_html      = args_builder_html(gcovr_opts, true)
    args_cobertura = args_builder_cobertura(gcovr_opts, true)

    if args_html.length > 0
      @loginator.log(
        @reportinator.generate_progress("Generating an HTML coverage report in '#{GCOV_GCOVR_ARTIFACTS_PATH}'")
      )
      run_gcovr(gcovr_opts, args_common + args_html, exception_on_fail)
    end

    if args_cobertura.length > 0
      @loginator.log(
        @reportinator.generate_progress("Generating a Cobertura XML coverage report in '#{GCOV_GCOVR_ARTIFACTS_PATH}'")
      )
      run_gcovr(gcovr_opts, args_common + args_cobertura, exception_on_fail)
    end
  end


  # gcovr options silently ignored whenever :config_file is set (dropped by args_builder_common's
  # early return, or gated in args_builder_cobertura/json/jacoco/lcov/html) -- in that case all such
  # configuration must come from the gcovr configuration file itself.
  IGNORED_WHEN_CONFIG_FILE_SET = [
    :report_include, :report_exclude, :gcov_filter, :gcov_exclude, :exclude_directories,
    :branches, :decisions, :sort_uncovered, :sort_percentage, :print_summary, :gcov_executable,
    :exclude_unreachable_branches, :exclude_throw_branches, :use_gcov_files, :gcov_ignore_parse_errors,
    :keep, :delete, :threads, :merge_mode_function,
    :fail_under_line, :fail_under_branch, :fail_under_decision, :fail_under_function,
    :source_encoding, :object_directory,
    :cobertura_pretty, :json_pretty, :jacoco_pretty, :lcov_comment, :lcov_test_name,
    :html_title, :html_absolute_paths, :html_encoding, :html_medium_threshold, :html_high_threshold
  ].freeze

  # A report writes to its default artifact file unless its :*_artifact_filename option names
  # another. Either way the file lands beneath the gcovr artifacts path.
  def artifact_file(gcovr_opts, key, default)
    filename = gcovr_opts[key]

    return filename.nil? ? default : File.join(GCOV_GCOVR_ARTIFACTS_PATH, filename)
  end


  # True when a gcovr configuration file is in use, meaning Ceedling must defer to it and
  # withhold any option that would silently override its settings.
  def config_file_in_use?(gcovr_opts)
    !gcovr_opts[:config_file].nil?
  end


  # Validate the gcovr plugin configuration for known-bad combinations.
  def check_config_options
    gcovr_opts = @config[GCOVR_SETTING_PREFIX] || {}
    return unless config_file_in_use?(gcovr_opts)

    ignored = IGNORED_WHEN_CONFIG_FILE_SET.select { |key| !gcovr_opts[key].nil? }
    return if ignored.empty?

    list = ignored.map { |key| ":#{key}" }.join(', ')
    msg = ":gcov ↳ :gcovr ↳ :config_file is set, so the following options are ignored: #{list}. " \
          "Provide equivalent settings directly in your gcovr configuration file instead."
    @loginator.log( msg, Verbosity::COMPLAIN )
  end


  # Get the gcovr options from the project options, plus the raw project options needed
  # for report-type/HTML-detail lookups that don't live under the :gcovr sub-namespace --
  # merged into one hash so every args_builder_* method needs only this single argument.
  def collect_gcovr_opts(opts)
    # dup prevents repeated calls from accumulating mutations on the shared opts hash.
    # This is computed once per generate_reports() call and threaded through, so this
    # guards against generate_reports() itself being called more than once, not (as
    # before) against each args_builder_* method re-deriving and re-mutating its own copy.
    _opts = opts[GCOVR_SETTING_PREFIX].dup

    if config_file_in_use?(_opts)
      # A gcovr config file is authoritative; CLI args override it, so injecting
      # auto-excludes would silently defeat the config file. Force an empty array
      # (not nil) so the tool executor omits the --exclude flag entirely.
      _opts[:report_exclude] = []
    else
      # Build array of --exclude patterns: user-provided value (if any) + internally-generated per-file patterns.
      # Splat via *Array() handles both a user-supplied string and a user-supplied array
      # without introducing a nested element into the exclusions list.
      excludes = build_report_exclusions()
      excludes.unshift( *Array(_opts[:report_exclude]) ) if _opts[:report_exclude]
      _opts[:report_exclude] = excludes unless excludes.empty?
    end

    # No :mcdc-specific gcovr flag to set here -- GCC's own condition/MC-DC data flows
    # into gcovr's reports unconditionally, in every format, regardless of --decisions
    # (confirmed directly: gcovr's Condition-labeled HTML/JSON content is byte-identical
    # with and without --decisions; that flag only adds its own separate, additive
    # Decision data alongside it). :mcdc's own gcovr-version floor is still enforced in
    # initialize -- there's just nothing more for gcovr's own CLI args to do here.
    _opts[:gcov_reports] = opts[:gcov_reports]
    _opts[:gcov_html_report_type] = opts[:gcov_html_report_type]

    # #1476 -- resolved even with a :config_file in use, since --root is always passed
    _opts[:report_root] = resolve_report_root( _opts[:report_root], opts[:collection_paths_source] )

    return _opts
  end


  # :report_root values that ask Ceedling to find the root itself. nil is read the same way,
  # so a project that blanks the setting gets the default rather than a bare `--root ""`.
  REPORT_ROOT_AUTO = [:auto, 'auto', nil].freeze

  # #1476 -- The directory handed to gcovr's --root.
  #
  # gcovr reports only files beneath its root. Before 8.9 it silently left out any other
  # source. From 8.9, a source outside the root stops gcovr altogether with a ValueError.
  # Every source directory must lie in the root, then.
  #
  # :auto finds the nearest directory holding the working directory and every source
  # directory. A project whose sources all lie within it keeps `.`, and with it every
  # report's file names. An explicit root is used as written, provided it holds every
  # source directory. Otherwise the build stops before gcovr runs, naming the directories
  # left out and a root that would hold them all.
  #
  # gcovr reads relative --filter and --exclude patterns against the working directory,
  # not --root, so a wider root leaves :report_include, :report_exclude and Ceedling's own
  # exclusions matching what they matched before.
  def resolve_report_root(configured, source_paths)
    source_paths = Array( source_paths )
    ancestor     = FilePathUtils.common_ancestor( ['.'] + source_paths )
    auto         = REPORT_ROOT_AUTO.include?( configured.is_a?( String ) ? configured.strip.downcase : configured )

    if auto
      raise CeedlingException.new( report_root_unreachable_message( source_paths ) ) if ancestor.nil?

      root = ProjectPaths.relative( ancestor )
      if root != '.'
        @loginator.log(
          ":gcov ↳ :gcovr ↳ :report_root ➡️ `:auto` chose '#{root}/', since source directories lie outside the " \
          "project. File names in coverage reports are relative to '#{root}/'.",
          Verbosity::COMPLAIN, LogLabels::NOTICE
        )
      end
      return root
    end

    root    = configured.to_s
    outside = source_paths.reject { |path| Matchinator.contains?( root, path ) }
    return root if outside.empty?

    raise CeedlingException.new( report_root_excludes_message( root, outside, ancestor ) )
  end


  # An explicit :report_root leaves source directories outside it
  def report_root_excludes_message(root, outside, ancestor)
    options = []
    options << "Set :gcov ↳ :gcovr ↳ :report_root to '#{ProjectPaths.relative( ancestor )}', which holds every source directory." unless ancestor.nil?
    options << 'Remove :gcov ↳ :gcovr ↳ :report_root so Ceedling chooses a root that holds every source directory.'

    return Reportinator.generate_guidance(
      lead:     ":gcov ↳ :gcovr ↳ :report_root ➡️ '#{root}' leaves source directories outside it, and gcovr reports only files beneath its root.",
      causes:   'gcovr 8.9 and later stop on a source outside the root. Earlier versions leave it out of coverage reports.',
      notes:    outside.map { |path| "'#{path}'" },
      options:  options,
      closing:  'See the Gcov plugin docs on :report_root.',
      headings: { notes: 'SOURCE DIRECTORIES OUTSIDE IT' }
    )
  end


  # No one directory holds the project and every source directory (another drive, a share)
  def report_root_unreachable_message(source_paths)
    return Reportinator.generate_guidance(
      lead:     ':gcov ↳ :gcovr ↳ :report_root ➡️ No single directory holds the project and every source directory, ' \
                'and gcovr reports only files beneath its root.',
      notes:    source_paths.map { |path| "'#{path}'" },
      options:  'Arrange the source directories beneath one directory, such as on one drive.',
      closing:  'See the Gcov plugin docs on :report_root.',
      headings: { notes: 'SOURCE DIRECTORIES' }
    )
  end


  # Build a combined Python regex for gcovr's `--exclude` flag covering all
  # non-production file categories: test files, support files, and generated/framework files.
  # Path/prefix values are config-driven, so they're Regexp-escaped -- the same treatment
  # already given the source-extension alternation -- rather than interpolated raw, which
  # would let a metacharacter (e.g. a literal '.') in a project's own path silently
  # over- or under-match.
  def build_report_exclusions
    data = build_exclusion_data
    patterns = []

    # A source extension can be configured as more than one string, so any one of them matches
    src_extension_alternation = FilenameExtension.new( data[:src_extension] ).pattern
    test_prefix = Regexp.escape(data[:test_prefix].to_s)
    build_root = Regexp.escape(strip_leading_dot_slash(data[:build_root].to_s))

    data[:test_paths].each do |path|
      # Test files (e.g. test_foo.c). '(?:^|/)path/' requires the configured path to
      # appear as a real path segment -- preceded by string-start or '/', never mid-word,
      # so a path merely containing the configured directory name as a substring (e.g.
      # 'latest' containing 'test') isn't treated as that directory. '(?:.*/)?' still
      # allows an arbitrary nested subdirectory before the basename, but the required
      # 'test_prefix[^/]+' can never itself cross a '/', so a same-named subdirectory
      # (e.g. test/test_helpers/) never stands in for the file's own basename.
      patterns << ".*(?:^|/)#{Regexp.escape(strip_leading_dot_slash(path))}/(?:.*/)?#{test_prefix}[^/]+(?:#{src_extension_alternation})$"
    end

    # Support files (e.g. helpers, stubs, fixtures) — never production source.
    # Same path-segment anchoring as above; the trailing '.+' is intentionally left
    # unrestricted (unlike the test-file pattern) since every file anywhere under a
    # configured support path is non-production, not just ones with a particular basename.
    data[:support_paths].each do |path|
      patterns << ".*(?:^|/)#{Regexp.escape(strip_leading_dot_slash(path))}/.+(?:#{src_extension_alternation})$"
    end

    # Any generated files for tests or vendored framework C source files below the root
    # of the build directory. Same path-segment anchoring as above, so a directory that
    # merely contains the build root's name as a substring (e.g. 'unbuild') is not
    # treated as the build root.
    patterns << ".*(?:^|/)#{build_root}/.+\\#{EXTENSION_CORE_SOURCE}$"

    return patterns
  end


  # Runs gcovr with the given arguments.
  # Responsibilities:
  #  - Builds and executes the gcovr command
  #  - Prints raw shell output (success and failure)
  #  - Saves --print-summary output to @summary; Gcov#generate_coverage_reports logs it
  #  - Delegates exit-code interpretation to gcovr_exec_exception?
  #  - Returns shell_result on success or non-fatal exception; raises on fatal exception
  # gcovr_opts[:report_root] → ${1} (--root); gcovr_opts[:report_exclude] → ${2} (--exclude, array).
  def run_gcovr(gcovr_opts, args, boom)
    command = @tool_executor.build_command_line(
      TOOLS_GCOV_GCOVR_REPORT, [],
      gcovr_opts[:report_root],    # ${1} --root
      gcovr_opts[:report_exclude], # ${2} --exclude (array; expanded to one flag per entry)
      args                         # ${3} remaining optional arguments
    )

    shell_result = nil
    exception    = nil

    begin
      shell_result = @tool_executor.exec( command )
    rescue ShellException => ex
      exception    = ex
      shell_result = ex.shell_result
    end

    print_shell_exec_time( shell_result )
    @summary = extract_gcovr_summary( shell_result[:stdout] ) if gcovr_opts[:print_summary]

    raise( exception ) if exception && gcovr_exec_exception?( gcovr_opts, shell_result[:exit_code], boom, shell_result )
    return shell_result
  end


  # Extract the last contiguous block of lines containing '%' from gcovr stdout.
  # gcovr --print-summary emits lines like "lines: 69.6% (80 out of 115)" — this
  # locates that block generically without depending on exact line labels.
  def extract_gcovr_summary(output)
    return '' if output.nil? || output.empty?

    lines = output.lines
    last_pct_idx = lines.rindex { |l| l.include?('%') }
    return '' if last_pct_idx.nil?

    first_pct_idx = last_pct_idx
    first_pct_idx -= 1 while first_pct_idx > 0 && lines[first_pct_idx - 1].include?('%')

    lines[first_pct_idx..last_pct_idx].join('')
  end


  # Get the gcovr version number as a ToolVersion struct.
  def get_gcovr_version()
    @loginator.lazy( Verbosity::OBNOXIOUS ) do
      @reportinator.generate_progress("Collecting gcovr version for conditional feature handling")
    end

    detect_tool_version( TOOLS_GCOV_GCOVR_VERSION, /gcovr (\d+)\.(\d+)/, tool_label: 'gcovr' )
  end


  # Reports every :fail_under_* threshold a gcovr run violated, raising when boom is set and
  # logging otherwise. Returns whether the exit code holds a problem no threshold explains.
  def gcovr_exec_exception?(opts, exitcode, boom, shell_result=nil)
    violations, exitcode = GcovrThresholds.decode( opts: opts, exitcode: exitcode, stderr: shell_result&.dig( :stderr ) )

    if boom
      raise GcovrThresholdError.new( violations ) unless violations.empty?
    else
      violations.each { |msg| @loginator.log( msg, Verbosity::COMPLAIN ) }
    end

    return (exitcode != 0)
  end


  # Returns true if the given report type is enabled, otherwise returns false.
  def report_enabled?(gcovr_opts, report_type)
    return Array( gcovr_opts[:gcov_reports] ).map( &:upcase ).include?( report_type.upcase )
  end

end
