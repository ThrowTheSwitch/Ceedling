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
require 'migration/rules/rule'
require 'migration/rules/registry'
require 'migration/file_migrator'
require 'migration/file_events'
require 'migration/output_planner'

module Migration

  # One file through the pipeline: read, index, detect its era, run the version steps,
  # write, and check. Everything learned goes into the FileReport as it is learned, so a
  # failure part way through still leaves a report to summarize.
  class FileRun
    def initialize(app:, options:, session:, loader:, checker:, reporter:, file_wrapper:)
      @app = app
      @file_wrapper = file_wrapper
      @options = options
      @session = session
      @loader = loader
      @checker = checker
      @reporter = reporter
    end

    # Text to data the way Ceedling loads a project file
    def self.loader(yaml_wrapper)
      return lambda do |text|
        yaml_wrapper.load_string( text )
      rescue YamlLoadException => e
        raise ParseError.new( e.message )
      end
    end

    # Read, detect the era, and migrate, writing nothing
    def prepare(report)
      source = SourceText.read( OutputPlanner.read( report.input, @file_wrapper ) )
      report.original = ConfigDocument.build( source: source, filename: report.input, loader: @loader )
      detect( report, source )
      outcome = migrate( report, report.original, Registry.steps_from( report.era.era ) )
      report.migrated = outcome.document
      report.origins = outcome.origins
    end

    # Write (unless a dry run) and check what prepare made
    def finish(report, planner)
      write( report, planner, TextWriter.render( report.migrated.source ) )
    end

    # Point `:mixins ↳ :enabled` entries at the migrated files written for them, as
    # [Reference, new text] pairs
    def relink(report, renames)
      rule = Class.new( Rule )
      rule.const_set( :ID, 'F1' )
      rule.define_method( :apply ) do |plan|
        renames.each { |reference, text| plan.rewrite( [:mixins, :enabled, reference.index], text, reason: 'the migrated file written for it' ) }
      end
      outcome = migrate( report, report.migrated, [Step.new( 'follow', [rule] )], origins: report.origins )
      report.migrated = outcome.document
      report.origins = outcome.origins
    end

    private

    def detect(report, source)
      report.events.concat( FileEvents.source( source ) )
      report.era = VersionDetector.detect( report.original.data, source.text, from: @options.from )
      report.events.concat( FileEvents.hint( report.original, report.era ) )
      @reporter.era( report.era )
    end

    def migrate(report, document, steps, origins: nil)
      migrator = FileMigrator.new( loader: @loader, context: context( report ), session: @session, logger: @reporter.method( :debug ) )
      return migrator.run( document, steps, events: report.events, origins: origins )
    end

    def context(report)
      return Context.new( era: report.era.era, target_version: @app.target_version, release_version: @app.release_version,
                          input_name: File.basename( report.input ), date: @app.date, follow: @options.follow )
    end

    def write(report, planner, bytes)
      unless @options.dry_run
        planner.write( bytes )
        report.written = true
      end
      checked( report, bytes )
    end

    def checked(report, bytes)
      report.check = check( report, bytes )
      debug_command( report.check )
      report.events.concat( FileEvents.check( report.check ) )
      report.events.concat( FileEvents.unfollowed( report.migrated.data ) ) unless @options.follow
    end

    def debug_command(check)
      @reporter.debug( "Checked with: #{check.command.join( ' ' )}" ) unless check.command.nil?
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
      TextWriter.write( hidden, bytes, @file_wrapper )
      return @checker.check( hidden, ruby_replacement: ruby )
    ensure
      @file_wrapper.rm_f( hidden ) unless hidden.nil?
    end
  end
end
