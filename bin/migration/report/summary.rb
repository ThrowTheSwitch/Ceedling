# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'migration/report/metrics'
require 'migration/report/event_format'
require 'migration/verify/confidence'

module Migration

  # The summary printed at the end of every run, an error or abort included: the figures,
  # everything the user must still do, and how likely the result is to be ready to use.
  class Summary
    def initialize(log:, verbosity:)
      @log = log
      @verbosity = verbosity
    end

    def report(report)
      @log.line( "Migration summary ⏩️ #{report.input} ➡️ #{report.output || '(nothing)'}" )
      @log.line
      @verbosity >= Verbosity::OBNOXIOUS ? detailed( report ) : brief( report )
      @log.line
      actions( report.actions )
      @log.line( statement( report ) )
    end

    # After --follow, one line per file and a statement for them all
    def combined(reports)
      @log.line( "Migration summary ⏩️ #{reports.length} files" )
      reports.each do |report|
        @log.line( "  #{Confidence::GLYPHS[Summary.tier( report )]} #{report.input} ➡️ #{Metrics.output( report )}" )
      end
      @log.line( combined_statement( reports ) )
    end

    # The worst tier of several files, for --follow
    def self.worst(tiers)
      return %i[red orange yellow green].find { |tier| tiers.include?( tier ) } || :green
    end

    def self.action_count(reports)
      return reports.sum { |report| report.actions.length }
    end

    def self.tier(report)
      return Confidence.tier( events: report.events, check: report.check, failure: report.failure )
    end

    private

    def brief(report)
      metric( '✏️ ', 'Changes:', report.changes.length )
      problems( report )
    end

    def detailed(report)
      metric( '🧭', 'Source era:', Metrics.era( report ) )
      metric( '📂', 'Sections:', Metrics.sections( report ) )
      metric( '✏️ ', 'Changes:', Metrics.changes( report ) )
      metric( '🗳️ ', 'Decisions:', Metrics.decisions( report ) )
      metric( '💬', 'Comments:', Metrics.comments( report ) )
      metric( '🚧', 'Unmigrated:', Metrics.unmigrated( report ) )
      problems( report )
      metric( '🔬', 'Verification:', Metrics.verification( report ) )
      outcome( report )
    end

    def outcome(report)
      metric( '💾', 'Output:', Metrics.output( report ) )
      referenced = Metrics.referenced( report )
      metric( '🔗', 'Referenced:', referenced ) unless referenced.nil? || referenced.empty?
    end

    def problems(report)
      metric( 'ℹ️ ', 'Notices:', report.count( 'NOTICE' ) )
      metric( '⚠️ ', 'Warnings:', report.count( 'WARNING' ) )
      metric( '❌', 'Errors:', report.count( 'ERROR' ) )
    end

    def metric(glyph, name, value)
      width = @verbosity >= Verbosity::OBNOXIOUS ? 15 : 10
      @log.line( "  #{glyph} #{name.ljust( width )}#{value}" )
    end

    def actions(events)
      header = events.empty? ? 'Action required:' : "Action required (#{events.length}):"
      @log.list( events.map { |event| action_item( event ) }, header )
    end

    def action_item(event)
      change = event.change.to_s.sub( /[.\s]+\z/, '' )
      return "#{EventFormat.reference( event )} — #{change}. #{event.action}"
    end

    # The statement for the worst file, except that a failed mixin did not stop its parent
    # being written
    def combined_statement(reports)
      parent = reports.first
      failed = reports.drop( 1 ).select( &:failed? )
      return failed_mixins( failed ) if !parent.failed? && failed.any?

      tier = Summary.worst( reports.map { |report| Summary.tier( report ) } )
      return Confidence.statement( tier, actions: Summary.action_count( reports ), failure: parent.failure, dry_run: parent.dry_run )
    end

    def failed_mixins(failed)
      return "#{Confidence::GLYPHS[:red]} Not every file is ready to use: #{failed.map( &:input ).join( ', ' )} could not be migrated."
    end

    def statement(report)
      return Confidence.statement( Summary.tier( report ), actions: report.actions.length, failure: report.failure, dry_run: report.dry_run )
    end
  end
end
