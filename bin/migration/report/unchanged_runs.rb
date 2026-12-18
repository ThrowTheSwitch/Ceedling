# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/event'
require 'migration/document/key_path'

module Migration

  # The lines no event touched, as UNCHANGED events, one for each maximal run of
  # contiguous lines, each naming the top-level sections it spans. A run may cross section
  # boundaries; any event's lines end it.
  module UnchangedRuns
    def self.events(document, events)
      covered = covered_lines( document.lines.length, events )
      return runs( covered ).map { |first, last| unchanged( document, first, last ) }
    end

    def self.covered_lines(count, events)
      covered = Array.new( count + 1, false )
      events.flat_map { |event| event_lines( event ) }.each { |line| covered[line] = true }
      return covered
    end

    # The original lines an event concerns, the comments it dropped or relocated included
    def self.event_lines(event)
      first, last = event.lines
      lines = first.nil? ? [] : (first..last).to_a
      return lines + ((event.dropped || []) + (event.relocated || [])).filter_map( &:first )
    end

    # [first, last] 1-based runs of uncovered lines
    def self.runs(covered)
      runs = []
      (1...covered.length).each do |line|
        next if covered[line]

        runs.last && runs.last[1] == line - 1 ? runs.last[1] = line : runs << [line, line]
      end
      return runs
    end

    def self.unchanged(document, first, last)
      sections = document.children( [] ).select { |entry| entry.first_line + 1 <= last && entry.last_line + 1 >= first }
      names = sections.map { |entry| KeyPath.render( [entry.key] ) }
      change = names.empty? ? '(comments and blank lines)' : names.join( ', ' )
      return Event.new( label: 'UNCHANGED', changed: false, lines: [first, last], path: [], change: change, dropped: [], relocated: [] )
    end

    private_class_method :covered_lines, :event_lines, :runs, :unchanged
  end
end
