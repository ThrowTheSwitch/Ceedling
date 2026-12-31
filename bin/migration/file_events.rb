# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/event'
require 'migration/file_graph'

module Migration

  # Events about the file itself rather than its configuration: how it was read, and
  # what `ceedling check` made of the result
  module FileEvents
    def self.source(source)
      events = []
      events << notice( [source.first_invalid_line] * 2, "Read as #{source.encoding}; it is not UTF-8", 'written back in the same encoding' ) if source.transcoded?
      unless source.mixed_eol_lines.empty?
        lines = source.mixed_eol_lines
        events << notice( [lines.first, lines.last], 'Mixed line endings', "#{lines.length} line(s) normalized to the file's usual ending" )
      end
      return events
    end

    # A NOTICE when :ceedling_version names a different era than the configuration shows
    def self.hint(document, era)
      return [] unless era.hint_disagrees?

      entry = document.entry( [:project, :ceedling_version] )
      lines = entry.nil? ? nil : [entry.first_line + 1, entry.last_line + 1]
      return [notice( lines, ":project ↳ :ceedling_version names #{era.hint}, but the configuration is #{era.era}",
                      'the configuration decides which migrations run', path: [:project, :ceedling_version] )]
    end

    def self.check(check)
      return [] if check.nil?

      return check.problems.map do |label, message|
        warning = label == 'ERROR'
        Event.new( label: warning ? 'WARNING' : 'NOTICE', changed: false, path: [], change: "ceedling check: #{message}",
                   action: warning ? 'Correct what ceedling check reported in the migrated file.' : nil,
                   rule: 'check', dropped: [], relocated: [] )
      end
    end

    # With --verbose, a NOTICE when the configuration enables mixin files --follow would
    # have migrated too
    def self.unfollowed(data)
      count = FileGraph.enabled( data ).length
      return [] if count.zero?

      event = notice( nil, "#{count} mixin file#{count == 1 ? '' : 's'} not migrated", 'use --follow to migrate them too', path: [:mixins, :enabled] )
      event.verbose = true
      return [event]
    end

    def self.notice(lines, change, reason, path: [])
      return Event.new( label: 'NOTICE', changed: false, lines: lines, path: path, change: change, reason: reason,
                        rule: 'source', dropped: [], relocated: [] )
    end

    private_class_method :notice
  end
end
