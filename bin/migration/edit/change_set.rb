# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/edit'
require 'migration/edit/effects'

module Migration

  # One change: the text edits that make it and their effect on the data. It is accepted
  # or refused whole, so a change never lands half done.
  Change = Struct.new( :edits, :effects, keyword_init: true ) do
    def start
      return edits.map( &:start ).min
    end
  end

  # The changes one rule makes to one document snapshot. It refuses a change whose edits
  # overlap an accepted change's edits, or that touch text protected because an alias
  # refers to it, and applies the rest to the text in one pass.
  #
  # Edits are applied from the end of the text backward, so every edit's line and column
  # positions stay valid while earlier ones are applied. Insertions at the same point keep
  # the order they were added in.
  class ChangeSet
    attr_reader :changes

    def initialize(protected_spans: [])
      @protected_spans = protected_spans
      @changes = []
    end

    # True if accepted; false if it overlaps an accepted change or protected text
    def add(change)
      return false if conflicts?( change ) || protected?( change )

      @changes << change
      return true
    end

    def empty?
      return @changes.empty?
    end

    # A new set holding these changes and `change`
    def with(change)
      copy = ChangeSet.new( protected_spans: @protected_spans )
      (@changes + [change]).each { |each_change| copy.add( each_change ) }
      return copy
    end

    # The data effects in the order matching the text: last position first
    def effects
      ordered = @changes.each_with_index.sort_by { |change, i| [change.start, -i] }.reverse
      return ordered.flat_map { |change, _i| change.effects }
    end

    # New lines, and for each new line the original line it came from (nil when new)
    def apply(lines, origins)
      lines = lines.dup
      origins = origins.dup
      sorted_edits.each do |edit|
        first, last, replacement = edit.apply( lines )
        # Start and length, not a range: an insertion before line 0 is 0..-1, the whole file
        lines[first, last - first + 1] = replacement
        origins[first, last - first + 1] = replacement_origins( edit, origins, replacement )
      end
      return [lines, origins]
    end

    private

    def all_edits
      return @changes.flat_map( &:edits )
    end

    # Last position first. At one position a replacement goes before an insertion, and
    # insertions go in reverse so they end up in the order they were added.
    def sorted_edits
      return all_edits.each_with_index.sort_by { |edit, i| [edit.start, edit.insertion? ? 0 : 1, i] }.reverse.map( &:first )
    end

    # A text edit keeps its first line's origin; anything else it produces is new text
    def replacement_origins(edit, origins, replacement)
      return Array.new( replacement.length ) if edit.is_a?( LinesEdit )

      return [origins[edit.first_line]] + Array.new( [replacement.length - 1, 0].max )
    end

    def conflicts?(change)
      return change.edits.any? { |edit| (all_edits + (change.edits - [edit])).any? { |other| overlap?( edit, other ) } }
    end

    def overlap?(one, other)
      return contains_point?( other, one.start ) if one.insertion?
      return contains_point?( one, other.start ) if other.insertion?

      return (one.start <=> other.finish).negative? && (other.start <=> one.finish).negative?
    end

    def contains_point?(edit, point)
      return (edit.start <=> point).negative? && (point <=> edit.finish).negative?
    end

    def protected?(change)
      return change.edits.any? { |edit| @protected_spans.any? { |first, last| inside?( edit, first, last ) } }
    end

    # An insertion changes protected text only by landing between two of its lines
    def inside?(edit, first, last)
      return edit.first_line > first && edit.first_line <= last if edit.insertion?

      last_touched = edit.finish.last.zero? ? edit.finish.first - 1 : edit.finish.first
      return edit.first_line <= last && last_touched >= first
    end
  end
end
