# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # A replacement of text from (first_line, first_column) up to, but not including,
  # (last_line, last_column). The replacement may hold line breaks, so it can join or split
  # lines. Renaming a key or rewriting a scalar is one of these, and leaves every other
  # character on the line, comments included, exactly as it was.
  TextEdit = Struct.new( :first_line, :first_column, :last_line, :last_column, :text, keyword_init: true ) do
    def start
      return [first_line, first_column]
    end

    def finish
      return [last_line, last_column]
    end

    def insertion?
      return false
    end

    def apply(lines)
      joined = lines[first_line][0...first_column] + text + lines[last_line][last_column..].to_s
      return [first_line, last_line, joined.split( "\n", -1 )]
    end
  end

  # A replacement of whole lines first_line..last_line by `lines`, which may be empty (a
  # removal). With last_line = first_line - 1 it inserts `lines` before first_line.
  LinesEdit = Struct.new( :first_line, :last_line, :lines, keyword_init: true ) do
    def start
      return [first_line, 0]
    end

    def finish
      return [last_line + 1, 0]
    end

    def insertion?
      return last_line < first_line
    end

    def apply(_lines)
      return [first_line, last_line, lines]
    end
  end
end
