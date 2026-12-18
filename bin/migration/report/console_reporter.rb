# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'unicode/display_width'
require 'migration/report/event_format'
require 'migration/report/unchanged_runs'
require 'migration/report/labels'

module Migration

  # The log of one file's migration as it is printed: a heading, then every event in
  # original line order, so the log reads down the file. --verbose adds the source era,
  # the lines that needed nothing, and notices of interest only there; events on text the
  # migration added come last. Columns are as wide as the lines shown need.
  class ConsoleReporter
    ERA_SOURCES = { from: 'set by --from', fingerprints: 'from old configuration found', hint: 'from :ceedling_version only',
                    none: 'no evidence; every step runs' }.freeze

    def initialize(log:, verbosity:)
      @log = log
      @verbosity = verbosity
    end

    def heading(report)
      @log.line( "Migrating #{report.input} ➡️ #{report.output || '(nothing)'}..." )
      @log.line
    end

    def era(source_era)
      name = source_era.era.nil? ? 'unknown' : "Ceedling #{source_era.era}.x"
      @log.line( "Source era: #{name} (#{ERA_SOURCES[source_era.source]})", Verbosity::OBNOXIOUS )
      source_era.evidence.each { |found| @log.line( "  • #{found}", Verbosity::OBNOXIOUS ) }
      @log.line( '', Verbosity::OBNOXIOUS )
    end

    def events(report)
      events = ordered( report )
      shown = events.select { |event| level( event ) <= @verbosity }
      width, label_width = widths( shown )
      events.each { |event| event_line( report, event, width, label_width ) }
      @log.line unless shown.empty?
    end

    def debug(message)
      @log.line( message, Verbosity::DEBUG )
    end

    private

    # The reference and label columns, as wide as the events shown need
    def widths(shown)
      return [shown.map { |event| EventFormat.reference( event ).length }.max || 0, shown.map { |event| event.display_label.length }.max || 0]
    end

    def event_line(report, event, width, label_width)
      prefix = EventFormat.prefix( event, width: width, label_width: label_width )
      text = "#{prefix}#{EventFormat.message( event, now_line: now_line( report, event ) )}".rstrip
      @log.line( text, level( event ), hang: Unicode::DisplayWidth.of( prefix ) )
    end

    def ordered(report)
      events = report.events
      events += UnchangedRuns.events( report.original, events ) if @verbosity >= Verbosity::OBNOXIOUS && !report.original.nil?
      return events.each_with_index.sort_by { |event, index| [event.first_line || Float::INFINITY, index] }.map( &:first )
    end

    def level(event)
      return event.verbose ? Verbosity::OBNOXIOUS : Labels.level( event.display_label )
    end

    # Where a moved or added entry now starts in the migrated file
    def now_line(report, event)
      return nil if event.target_path.nil? || report.migrated.nil? || !%w[MOVED ADDED].include?( event.label )

      entry = report.migrated.entry( event.target_path )
      return entry.nil? ? nil : entry.first_line + 1
    end
  end
end
