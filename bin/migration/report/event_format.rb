# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/labels'

module Migration

  # One Event as one log line: line numbers, label, change, and in parentheses, why
  #
  #   Line 9       RENAMED      :cmock ↳ :unity_helper ➡️ :unity_helper_path
  #   Lines 22–26  RESTRUCTURED :import ➡️ :mixins ↳ :enabled (1 comment relocated from line 24)
  #
  # The reference and label columns are padded to the widths given, so the lines of one log
  # read as columns.
  module EventFormat
    def self.line(event, width: 0, label_width: Labels::WIDTH, now_line: nil)
      return "#{prefix( event, width: width, label_width: label_width )}#{message( event, now_line: now_line )}".rstrip
    end

    # The reference and label columns, up to where the message starts
    def self.prefix(event, width: 0, label_width: Labels::WIDTH)
      return "#{reference( event ).ljust( width )}  #{Labels.pad( event.display_label, label_width )} "
    end

    # The change, then why and anything else worth knowing in parentheses
    def self.message(event, now_line: nil)
      notes = notes( event, now_line )
      return notes.empty? ? event.change.to_s : "#{event.change} (#{notes.join( '; ' )})"
    end

    def self.notes(event, now_line)
      moved = now_line.nil? || now_line == event.first_line ? nil : "now line #{now_line}"
      return [moved, event.reason, comment_note( event.relocated, 'relocated' ), comment_note( event.dropped, 'dropped' )].compact
    end

    # "Line 9", "Lines 22–26", blank for text the migration wrote, or "File" for the file as
    # a whole
    def self.reference(event)
      first, last = event.lines
      return event.changed ? '' : 'File' if first.nil?

      return first == last ? "Line #{first}" : "Lines #{first}–#{last}"
    end

    # "2 comments dropped from lines 5, 9", or nil for none
    def self.comment_note(comments, what)
      return nil if comments.nil? || comments.empty?

      lines = comments.filter_map( &:first )
      from = lines.empty? ? '' : " from line#{lines.length > 1 ? 's' : ''} #{lines.join( ', ' )}"
      return "#{comments.length} comment#{comments.length > 1 ? 's' : ''} #{what}#{from}"
    end

    private_class_method :notes, :comment_note
  end
end
