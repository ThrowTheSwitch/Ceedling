# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # How the file is written, so that anything the migration adds looks like the rest of
  # it: the indent step between a key and its children, whether a block sequence's dashes
  # sit under its key or indented past it, and whether booleans are written TRUE or true.
  # Each is the file's most common choice, with Ceedling's own templates as the fallback.
  class StyleProfile
    attr_reader :indent_width, :sequence_indent, :true_token, :false_token

    def initialize(index, lines)
      @indent_width = most_common( indent_steps( index ) ) || 2
      @sequence_indent = most_common( sequence_offsets( index ) ) || @indent_width
      @true_token, @false_token = boolean_tokens( lines )
      freeze
    end

    def boolean(value)
      return value ? @true_token : @false_token
    end

    private

    def most_common(values)
      return nil if values.empty?

      return values.tally.max_by { |value, count| [count, -value] }.first
    end

    # Indent steps between mapping keys and their child keys
    def indent_steps(index)
      return index.entries.values.filter_map do |entry|
        parent = index.entry( entry.parent_path )
        next nil if parent.nil? || entry.sequence_item? || parent.sequence_item? || parent.flow?

        step = entry.indent - parent.indent
        step.positive? ? step : nil
      end
    end

    # How far a block sequence's dashes sit past their key: 0 for dashes under the key
    def sequence_offsets(index)
      return index.entries.values.filter_map do |entry|
        parent = index.entry( entry.parent_path )
        next nil unless entry.sequence_item? && !parent.nil? && !parent.sequence_item? && !parent.flow?

        entry.indent - parent.indent
      end
    end

    def boolean_tokens(lines)
      upper = lines.sum { |line| line.scan( /:\s+(?:TRUE|FALSE)\b/ ).length }
      lower = lines.sum { |line| line.scan( /:\s+(?:true|false)\b/ ).length }
      return lower > upper ? ['true', 'false'] : ['TRUE', 'FALSE']
    end
  end
end
