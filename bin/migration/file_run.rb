# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'date'
require 'ceedling/exceptions'
require 'migration/errors'
require 'migration/context'
require 'migration/source/source_text'
require 'migration/source/text_writer'
require 'migration/document/config_document'
require 'migration/version_detector'
require 'migration/rules/registry'
require 'migration/file_migrator'
require 'migration/file_events'
require 'migration/output_planner'

module Migration

  # One file through the pipeline: read, index, detect its era, run the version steps,
  # write, and check. Everything learned goes into the FileReport as it is learned, so a
  # failure part way through still leaves a report to summarize.
  class FileRun
    def initialize(app:, options:, session:, loader:, checker:, reporter:)
      @app = app
      @options = options
      @session = session
      @loader = loader
      @checker = checker
      @reporter = reporter
    end

    def call(report, planner)
      source = SourceText.read( OutputPlanner.read( report.input ) )
      report.original = ConfigDocument.build( source: source, filename: report.input, loader: @loader )
      detect( report, source )
      outcome = migrate( report )
      report.migrated = outcome.document
      write( report, planner, TextWriter.render( outcome.document.source ) )
    end

    private

    def detect(report, source)
      report.events.concat( FileEvents.source( source ) )
      report.era = VersionDetector.detect( report.original.data, source.text, from: @options.from )
      report.events.concat( FileEvents.hint( report.original, report.era ) )
      @reporter.era( report.era )
    end

    def migrate(report)
      migrator = FileMigrator.new( loader: @loader, context: context( report ), session: @session, logger: @reporter.method( :debug ) )
      outcome = migrator.run( report.original, Registry.steps_from( report.era.era ), events: report.events )
      return outcome
    end

    def context(report)
      return Context.new( era: report.era.era, target_version: @app.target_version, release_version: @app.release_version,
                          input_name: File.basename( report.input ), date: @app.date )
    end

    def write(report, planner, bytes)
      unless @options.dry_run
        planner.write( bytes )
        report.written = true
      end
      report.check = check( report, bytes )
      report.events.concat( FileEvents.check( report.check ) )
    end

    def check(report, bytes)
      return CheckResult.new( status: :not_run, problems: [], reason: 'not a project file' ) unless report.migrated.data.key?( :project )

      ruby = report.migrated.source.text.include?( '#{' )
      return @checker.check( report.output, ruby_replacement: ruby ) if report.written

      return check_hidden_copy( report.input, bytes, ruby )
    end

    # A dry run checks a hidden copy beside the input, removed afterward
    def check_hidden_copy(input, bytes, ruby)
      hidden = File.join( File.dirname( input ), ".#{File.basename( input, '.*' )}.migrate-check-#{Process.pid}.yml" )
      TextWriter.write( hidden, bytes )
      return @checker.check( hidden, ruby_replacement: ruby )
    ensure
      File.delete( hidden ) if File.exist?( hidden )
    end
  end
end
