# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'strscan'

# Finds the comments in C text, as a compiler does.
#
# Whichever starts first decides what follows: a comment, or a literal that can hold `//` and
# `/*` as plain text. So one walk from left to right takes each literal whole, and what opens a
# comment outside of them is one.
#
# Five things are read by a simple rule rather than by the language the compiler is set to:
#  - `//` opens a comment, though strict C89 has no such comments.
#  - `R"(` opens a raw string, a GNU extension to C.
#  - `<…>` names a file only directly after an #include and its like, and not after a comment
#    there or in `__has_include( <…> )`.
#  - A number, or the opening of a raw string, ends where a line does, even at a backslash
#    that joins the next.
#  - Trigraphs, such as `??/` for a backslash, are plain text.
#
# Pure functions over text of any encoding that extends ASCII.
module CComments

  # A backslash that joins its line to the next. Compilers allow blanks after it.
  SPLICE = /\\[ \t\r]*\n/ unless const_defined?(:SPLICE, false)

  # A line can end between the two characters of an escape
  ESCAPE = /\\(?:#{SPLICE})*+./ unless const_defined?(:ESCAPE, false)

  # A quote without a partner, as in the words of an #error, takes the rest of its line
  STRING    = /"(?:#{SPLICE}|#{ESCAPE}|[^"\\\n])*+"?/ unless const_defined?(:STRING, false)
  CHARACTER = /'(?:#{SPLICE}|#{ESCAPE}|[^'\\\n])*+'?/ unless const_defined?(:CHARACTER, false)

  # A raw string has no escapes, can span lines, and ends with the delimiter it opened with
  RAW_PREFIX = /(?:u8|[uUL])?R(?=")/ unless const_defined?(:RAW_PREFIX, false)
  RAW_STRING = /#{RAW_PREFIX}"([^()\\\s]{0,16})\(.*?\)\1"/m unless const_defined?(:RAW_STRING, false)

  # A name is taken whole so that the 8 in u8'a' starts no number. A number is taken whole
  # since C23 lets an apostrophe separate its digits, as in 1'000.
  NAME   = /[A-Za-z_]\w*+/ unless const_defined?(:NAME, false)
  NUMBER = /[0-9](?:'?\w|\.)*+/ unless const_defined?(:NUMBER, false)

  # Each name and number in a line's code, and each string and character as one piece. A raw
  # string comes first, since its R would otherwise be a name. Its delimiter is a group, so
  # `String#scan` gives that in place of the piece, and `String#gsub` without a block gives the piece.
  WORD_OR_LITERAL = Regexp.union( RAW_STRING, NAME, NUMBER, STRING, CHARACTER ) unless const_defined?(:WORD_OR_LITERAL, false)

  # Text with no part in a comment or a literal
  PLAIN = %r{(?:[^/"'\n\w]++|(?!#{RAW_PREFIX})#{NAME}|#{NUMBER})++} unless const_defined?(:PLAIN, false)

  # A directive up to the end of the header it names in <>, whose path can hold `//` or `/*`
  BRACKETED_HEADER = /[ \t]*(?:\#|%:)[ \t]*(?:include(?:_next)?|import|embed)[ \t]*<[^>\n]*>/ unless const_defined?(:BRACKETED_HEADER, false)

  # A line can end between the two characters that open or close a comment
  LINE_COMMENT = %r{/(?:#{SPLICE})*+/(?:#{SPLICE}|[^\n])*+} unless const_defined?(:LINE_COMMENT, false)
  BLOCK_OPEN   = %r{/(?:#{SPLICE})*+\*} unless const_defined?(:BLOCK_OPEN, false)
  BLOCK_CLOSE  = %r{\*(?:#{SPLICE})*+/} unless const_defined?(:BLOCK_CLOSE, false)

  # Yields each comment's first byte, the byte past its last, and whether it ends. A `//`
  # comment stops short of its line break. A `/*` without its `*/` runs to the end of the text.
  def self.each(text)
    scanner  = StringScanner.new( text )
    literals = Literals.new( scanner )

    until scanner.eos?
      next if literals.skip

      from   = scanner.pos
      closed = skip_comment( scanner )
      next scanner.pos += 1 if closed.nil?

      yield from, scanner.pos, closed
      literals.directive_ahead
    end
  end

  # Moves past the comment at the scanner. Gives whether it ends, or nil where none starts.
  def self.skip_comment(scanner)
    return true if scanner.skip( LINE_COMMENT )
    return nil unless scanner.skip( BLOCK_OPEN )
    return true if scanner.skip_until( BLOCK_CLOSE )

    scanner.terminate
    return false
  end
  private_class_method :skip_comment

  # Moves a scanner past all that is no comment
  class Literals

    QUOTED = Regexp.union( STRING, CHARACTER ) unless const_defined?(:QUOTED, false)

    def initialize(scanner)
      @scanner         = scanner
      @raw             = true
      @directive_ahead = true
    end

    # A comment counts as a blank, so a directive can still follow one
    def directive_ahead
      @directive_ahead = true
    end

    # Whether it moved. It doesn't at a slash, which may open a comment.
    def skip
      return true if directive_or_plain
      return line_break if @scanner.peek( 1 ) == "\n"

      return raw_string || !@scanner.skip( QUOTED ).nil?
    end

    private

    def line_break
      @scanner.pos += 1
      @directive_ahead = true
      return true
    end

    def directive_or_plain
      header, @directive_ahead = @directive_ahead, false
      return true if header && @scanner.skip( BRACKETED_HEADER )

      return !@scanner.skip( PLAIN ).nil?
    end

    # One that never ends is no raw string, and the search for its end reads all the text
    # ahead. So the first of those ends the search for more.
    def raw_string
      return false unless @scanner.match?( RAW_PREFIX )
      return true if @raw && @scanner.skip( RAW_STRING )

      @raw = false
      return !@scanner.skip( RAW_PREFIX ).nil?
    end
  end
  private_constant :Literals

end
