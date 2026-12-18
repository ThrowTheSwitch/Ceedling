# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # Where the comments are. Psych discards comments, so they are found in the text: a `#`
  # starts a comment when it begins a line or follows whitespace, and is not inside a
  # scalar. Scalar positions come from the node index, which makes a `#` inside a quoted
  # string or a block scalar's text part of the data, as YAML says it is.
  #
  # Each line is one of :blank, :comment (only a comment), :directive (`---`, `...`, `%`),
  # or :content (data, possibly followed by a trailing comment).
  class CommentMap
    DIRECTIVE = /\A(?:---|\.\.\.)(?:\s|\z)|\A%/

    def initialize(lines, scalar_spans)
      @lines = lines
      @occupied = occupied_ranges( scalar_spans )
      @comment_columns = lines.each_index.map { |line| find_comment( line ) }.freeze
      freeze
    end

    def kind(line)
      text = @lines[line]
      return :blank if text.strip.empty?
      return :directive if text.match?( DIRECTIVE )
      return :comment if @comment_columns[line] == text.index( /\S/ )

      return :content
    end

    # Column where the line's comment starts, or nil
    def comment_column(line)
      return @comment_columns[line]
    end

    # The comment on a line, `#` included, or nil
    def comment(line)
      column = @comment_columns[line]
      return column.nil? ? nil : @lines[line][column..].rstrip
    end

    def trailing_comment?(line)
      return kind( line ) == :content && !@comment_columns[line].nil?
    end

    # The comment-only lines directly above `line`, with no blank line between and
    # indented at least to `indent`: the comments a reader takes to describe what follows
    def leading_lines(line, indent = 0)
      first = line
      first -= 1 while first.positive? && kind( first - 1 ) == :comment && @lines[first - 1][/\A */].length >= indent
      return (first...line).to_a
    end

    # Every comment within lines `first`..`last`, as [line, comment] pairs: comment-only
    # lines and comments trailing data
    def comments_within(first, last)
      return (first..last).filter_map { |line| comment( line ).then { |text| text.nil? ? nil : [line, text] } }
    end

    private

    # Per line, the [start, end) column ranges holding scalar text
    def occupied_ranges(spans)
      ranges = Hash.new { |hash, key| hash[key] = [] }
      spans.each do |first_line, first_column, last_line, last_column|
        (first_line..last_line).each do |line|
          ranges[line] << [line == first_line ? first_column : 0, line == last_line ? last_column : Float::INFINITY]
        end
      end
      return ranges
    end

    def find_comment(line)
      text = @lines[line]
      column = -1
      while (column = text.index( '#', column + 1 ))
        return column if comment_start?( text, column ) && !occupied?( line, column )
      end
      return nil
    end

    def comment_start?(text, column)
      return column.zero? || text[column - 1].match?( /[ \t]/ )
    end

    def occupied?(line, column)
      return @occupied.fetch( line, [] ).any? { |first, last| column >= first && column < last }
    end
  end
end
