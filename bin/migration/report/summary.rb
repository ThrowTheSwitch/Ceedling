# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'ceedling/constants'
require 'migration/report/event_format'
require 'migration/verify/confidence'

module Migration

  # The summary printed at the end of every run, an error or abort included: a banner block
  # of counts like Ceedling's test summary, everything the user must still do, and how
  # likely the result is to be ready to use.
  #
  #   --------------------
  #   🟢 MIGRATION SUMMARY
  #   --------------------
  #   CHANGES:  3
  #   NOTICES:  1
  #   WARNINGS: 0
  #   ERRORS:   0
  class Summary
    COUNTS = [['CHANGES:', nil], ['NOTICES:', 'NOTICE'], ['WARNINGS:', 'WARNING'], ['ERRORS:', 'ERROR']].freeze

    def initialize(log:, verbosity:)
      @log = log
      @verbosity = verbosity
    end

    def report(report)
      @log.banner( "#{Confidence::GLYPHS[Summary.tier( report )]} MIGRATION SUMMARY" )
      counts( report )
      @log.line
      actions( report.actions )
      @log.line( statement( report ), hang: :lead )
    end

    # After --follow, one line of counts per file, then a statement for each
    def combined(reports)
      @log.banner( "#{Confidence::GLYPHS[Summary.worst( reports.map { |report| Summary.tier( report ) } )]} OVERALL MIGRATION SUMMARY" )
      file_lines( reports )
      @log.line
      reports.each { |report| @log.line( statement( report ), hang: :lead ) }
    end

    # The worst tier of several files, for --follow
    def self.worst(tiers)
      return %i[red orange yellow green].find { |tier| tiers.include?( tier ) } || :green
    end

    def self.tier(report)
      return Confidence.tier( events: report.events, check: report.check, failure: report.failure )
    end

    # The result's path, or the input's when no result was planned
    def self.path(report)
      return report.output || report.input
    end

    private

    # The figures as [name, count] pairs, counting only events the log shows
    def figures(report)
      verbose = @verbosity >= Verbosity::OBNOXIOUS
      return COUNTS.map { |name, label| [name, label.nil? ? report.changes.length : report.count( label, verbose: verbose )] }
    end

    def file_lines(reports)
      width = reports.map { |report| Summary.path( report ).length }.max
      reports.each { |report| @log.line( file_line( report, width ) ) }
    end

    # One file's glyph, path and counts on one line
    def file_line(report, width)
      figures = figures( report ).map { |name, value| "#{name.delete( ':' )} #{value}" }.join( '  ' )
      return "#{Confidence::GLYPHS[Summary.tier( report )]} #{Summary.path( report ).ljust( width )} #{figures}"
    end

    def counts(report)
      figures = figures( report )
      width = figures.map { |_name, value| value.to_s.length }.max
      figures.each { |name, value| @log.line( "#{name.ljust( 10 )}#{value.to_s.rjust( width )}" ) }
    end

    def actions(events)
      header = events.empty? ? 'Action required:' : "Action required (#{events.length}):"
      @log.list( events.map { |event| action_item( event ) }, header )
    end

    def action_item(event)
      change = event.change.to_s.sub( /[.\s]+\z/, '' )
      return [EventFormat.reference( event ), "#{change}. #{event.action}"].reject( &:empty? ).join( '  ' )
    end

    def statement(report)
      return Confidence.statement( Summary.tier( report ), path: Summary.path( report ), actions: report.actions.length,
                                                           failure: report.failure, dry_run: report.dry_run, planned: !report.output.nil? )
    end
  end
end
