# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'contract/contract'
require 'contract/loader'

module Contract

  # Compares lib/ceedling/CONTRACTS.md, which states what the rows hold, with the rows.
  module Document

    PATH = File.join( CHECKOUT, 'lib', 'ceedling', 'CONTRACTS.md' ).freeze

    # A section heading that opens with its area code, such as "## `RES`: Include resolution"
    AREA_HEADING = /\A## `([A-Z]+)`/.freeze

    # A row ID in backticks or plain, then the mark an unmet target carries. Any letters
    # count as an area code, so a mistyped one is found as an ID without a row.
    MENTION = /\b([A-Z]+-\d{3})\b`?(\s+\*\*\(target\)\*\*)?/.freeze

    # One place the document names a row. `area` is nil outside every area's section.
    Mention = Struct.new( :id, :area, :marked, keyword_init: true )

    # Everywhere `text` and `rows` disagree, one line each, and none when they agree
    def self.problems(text, rows)
      stated = mentions( text ).group_by( &:id )
      known  = rows.to_h { |row| [row.id, row] }

      wrong = stated.flat_map { |id, found| known.key?( id ) ? misstated( known[id], found ) : ["#{id} has no row"] }
      return wrong + (known.keys - stated.keys).map { |id| "#{id} is a row the document does not state" }
    end

    # What is wrong with the places that name one row. A row stated twice says only so,
    # since which statement is the misplaced one is not known.
    def self.misstated(row, found)
      return ["#{row.id} is stated #{found.size} times"] if found.size > 1

      mention = found.first
      wrong   = []
      unless row.id.start_with?( "#{mention.area}-" )
        wrong << "#{row.id} is stated in #{mention.area.nil? ? 'no area' : mention.area}'s section"
      end
      wrong << "#{row.id} has a target, which the document does not mark" if row.target && !mention.marked
      wrong << "#{row.id} is marked, but has no target" if mention.marked && !row.target
      return wrong
    end

    # Every place `text` names a row, in order
    def self.mentions(text)
      return sections( text ).flat_map do |area, lines|
        lines.join.scan( MENTION ).map { |id, mark| Mention.new( id: id, area: area, marked: !mark.nil? ) }
      end
    end

    # The document's lines cut at each second-level heading, each part with its area code,
    # or nil where the heading names no area
    def self.sections(text)
      parts = text.lines.slice_before { |line| line.start_with?( '## ' ) }
      return parts.map { |lines| [lines.first[AREA_HEADING, 1], lines] }
    end

  end

end
