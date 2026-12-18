# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/event'
require 'migration/document/key_path'

module Migration

  # How a Plan turns what a rule did into Events: original line numbers, the decision in
  # effect, and comments dropped or relocated translated to original lines
  module PlanEvents

    # Reports something with no change to the text. A `verbose` notice is logged and
    # counted only with --verbose.
    def notice(path, change, reason: nil, action: nil, verbose: false)
      return record( 'NOTICE', path, change, reason: reason, action: action, verbose: verbose )
    end

    def warning(path, change, reason: nil, action: nil)
      return record( 'WARNING', path, change, reason: reason, action: action )
    end

    # Recognized old configuration left as it is. Always an action item.
    def unmigrated(path, change, reason: nil, action: nil)
      return record( 'UNMIGRATED', path, change, reason: reason, action: action || "Update #{KeyPath.render( path )} by hand." )
    end

    private

    # An event for a change that was planned but in the end not made
    def revoked(event, why)
      event.action = "Make this change by hand: #{event.change}."
      event.change = "#{event.change} not made"
      event.reason = "could not be changed safely: #{why}"
      event.label = 'UNMIGRATED'
      event.decision = nil
      event.changed = false
      event.dropped = []
      event.relocated = []
    end

    def record(label, path, change, reason: nil, action: nil, changed: false, lines: nil, **extra)
      event = Event.new( label: label, decision: @decision, changed: changed, path: path, change: change, reason: reason,
                         action: decided_action( action ), rule: @rule_id, step: @step,
                         lines: lines || lines_of( path ), dropped: [], relocated: [], **extra )
      @events << event
      return event
    end

    # A safe default chosen on the user's behalf is always worth a look
    def decided_action(action)
      return action unless @decision == :defaulted && (action.nil? || action.empty?)

      return 'A cautious default was chosen without asking; rerun interactively to choose otherwise.'
    end

    # Original 1-based [first, last] lines of the entry at `path` or its nearest ancestor
    def lines_of(path)
      (path || []).length.downto( 1 ) do |depth|
        entry = @doc.entry( path[0...depth] )
        return original_lines( entry.first_line, entry.last_line ) unless entry.nil?
      end
      return nil
    end

    def original_lines(first, last)
      first_origin = @origins[first]
      return nil if first_origin.nil?

      last_origin = (first..last).map { |line| @origins[line] }.compact.max
      return [first_origin, last_origin]
    end

    def original_comments(comments)
      return comments.map { |line, text| [@origins[line], text] }
    end
  end
end
