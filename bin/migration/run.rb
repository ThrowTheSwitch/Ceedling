# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/interview/interview'
require 'migration/errors'
require 'migration/options'
require 'migration/output_planner'
require 'migration/file_run'
require 'migration/follow_run'
require 'migration/verify/config_checker'
require 'migration/report/file_report'
require 'migration/report/report_log'
require 'migration/report/console_reporter'
require 'migration/report/summary'
require 'migration/report/report_file'

module Migration

  # One `ceedling migrate` from command line to exit code. Whatever happens, the log and
  # summary are printed: an error or abort ends the work, never the report.
  #
  # Exit codes: 0 completed (even with items left to the user), 1 an error and nothing
  # written, 2 stopped by the user and nothing written.
  class Run
    EXIT_OK = 0
    EXIT_ERROR = 1
    EXIT_ABORTED = 2

    # Every file is read and written through `file_wrapper`. `session` and `checker` replace
    # the console interview and the child-process check, for tests.
    def initialize(app:, loginator:, yaml_wrapper:, file_wrapper:, session: nil, checker: nil, input: $stdin, output: $stdout)
      @app = app
      @log = ReportLog.new( loginator: loginator )
      @yaml_wrapper = yaml_wrapper
      @file_wrapper = file_wrapper
      @session = session
      @checker = checker || ConfigChecker.new( launcher: ConfigChecker.launcher( app.ceedling_root ) )
      @io = [input, output]
    end

    def call(thor_options, filepath)
      @verbosity = thor_options[:verbosity] || Verbosity::NORMAL
      reporter = ConsoleReporter.new( log: @log, verbosity: @verbosity )
      report = FileReport.new( input: filepath, target_version: @app.target_version )
      @children = []
      planner = attempt( report ) { migrate( thor_options, report, reporter ) }
      finish( report, reporter, planner )
      return exit_code( report )
    end

    private

    def migrate(thor_options, report, reporter)
      options = Options.build( thor_options, report.input, @file_wrapper )
      report.dry_run = options.dry_run
      planner = planner( options )
      plan_output( planner, report, reporter )
      file_run = file_run( options, reporter )
      file_run.prepare( report )
      follow( options, report, file_run, reporter ) if options.follow
      file_run.finish( report, planner )
      return planner
    end

    def plan_output(planner, report, reporter)
      report.output = planner.output_path
      reporter.heading( report )
      planner.permit!
    end

    def planner(options)
      return OutputPlanner.new( options: options, release_version: @app.release_version, session: session( options ), file_wrapper: @file_wrapper )
    end

    def file_run(options, reporter)
      loader = FileRun.loader( @yaml_wrapper )
      return FileRun.new( app: @app, options: options, session: session( options ), loader: loader, checker: @checker, reporter: reporter,
                         file_wrapper: @file_wrapper )
    end

    # Migrate and write the mixins `report` enables, each printed as it finishes
    def follow(options, report, file_run, reporter)
      build = lambda do |child_options|
        [file_run( child_options, reporter ), planner( child_options )]
      end
      printer = lambda do |child|
        print_report( child, reporter )
        @log.line
      end
      @children = FollowRun.new( options: options, target_version: @app.target_version, reporter: reporter, build: build, printer: printer,
                                file_wrapper: @file_wrapper ).call( report, file_run )
    end

    def print_report(report, reporter)
      reporter.events( report )
      Summary.new( log: @log, verbosity: @verbosity ).report( report )
    end

    def session(options)
      input, output = @io
      @session ||= Interview::Session.for_console( input: input, output: output, non_interactive: options.yes )
      return @session
    end

    # Runs the block, turning anything that ends the run into the report's failure.
    # Returns the block's value, or nil when it did not finish.
    def attempt(report)
      return yield
    rescue Interview::Aborted, OutputPlanner::Declined, Interrupt => e
      return stopped( report, e )
    rescue Migration::Error => e
      return failed( report, e.message, e.line )
    rescue StandardError => e
      @log.line( e.backtrace.join( "\n" ), Verbosity::DEBUG )
      return failed( report, "Internal error (#{e.class}): #{e.message}", nil )
    end

    def stopped(report, exception)
      report.aborted = true
      report.failure = exception.is_a?( OutputPlanner::Declined ) ? "#{exception.message}." : 'Stopped at your request.'
      return nil
    end

    def failed(report, message, line)
      report.failure = message
      report.events << Event.new( label: 'ERROR', changed: false, lines: line.nil? ? nil : [line, line], path: [],
                                  change: message, rule: 'run', dropped: [], relocated: [] )
      return nil
    end

    def finish(report, reporter, planner)
      print_report( report, reporter )
      combined( report ) unless @children.empty?
      path = planner&.report_path
      ReportFile.write( path, ReportFile.render( @log.entries, verbosity: @verbosity, transcript: @session&.transcript || [] ), @file_wrapper ) unless path.nil?
    rescue SystemCallError, IOError => e
      @log.line( "The report could not be written: #{e.message}", Verbosity::ERRORS )
    end

    def combined(report)
      @log.line
      Summary.new( log: @log, verbosity: @verbosity ).combined( [report] + @children )
    end

    def exit_code(report)
      return EXIT_OK unless report.failed?

      return report.aborted ? EXIT_ABORTED : EXIT_ERROR
    end
  end
end
