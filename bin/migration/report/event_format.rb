# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/labels'

module Migration

  # One Event as one log line: line numbers, label, change, and after an em dash, why
  #
  #   Line 9       RENAMED       :cmock ↳ :unity_helper ➡️ :unity_helper_path
  #   Lines 22–26  RESTRUCTURED  :import ➡️ :mixins ↳ :enabled — 1 comment relocated
  module EventFormat
    def self.line(event, width: 0, now_line: nil)
      text = "#{reference( event ).ljust( width )}  #{Labels.pad( event.display_label )}  #{event.change}".rstrip
      text += " (now line #{now_line})" if !now_line.nil? && now_line != event.first_line
      notes = notes( event )
      return notes.empty? ? text : "#{text} — #{notes.join( '; ' )}"
    end

    def self.notes(event)
      return [event.reason, comment_note( event.relocated, 'relocated' ), comment_note( event.dropped, 'dropped' )].compact
    end

    # " (line 5)" or " (lines 5, 9)", or '' for none
    def self.lines_note(lines)
      return '' if lines.empty?

      return " (line#{lines.length > 1 ? 's' : ''} #{lines.join( ', ' )})"
    end

    # "Line 9", "Lines 22–26", "Added" for text the migration wrote, or "File" for the file
    # as a whole
    def self.reference(event)
      first, last = event.lines
      return event.changed ? 'Added' : 'File' if first.nil?

      return first == last ? "Line #{first}" : "Lines #{first}–#{last}"
    end

    def self.comment_note(comments, what)
      return nil if comments.nil? || comments.empty?

      return "#{comments.length} comment#{comments.length > 1 ? 's' : ''} #{what}#{lines_note( comments.filter_map( &:first ) )}"
    end

    private_class_method :notes, :comment_note
  end
end
