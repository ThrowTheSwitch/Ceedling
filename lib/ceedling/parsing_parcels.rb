# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/c_comments'
require 'ceedling/encodinator'

# Gives C text to other modules line by line, tidied for simple patterns to search.
#
# Encoding is cleaned, lines that a final backslash joins are one, and each comment is a space.
# Lines are joined before comments are looked for, which is the order C defines.
#
# Two things span lines and are still read a line at a time:
#  - A directive that a comment block carries onto the next line, as in `#define A /* two
#    lines */ 5`, is given as two lines.
#  - A raw string over several lines, a GNU extension to C, is read as plain code.
class ParsingParcels

  # The backslash that joins a line to the next, with the blanks and line break after it
  LINE_JOIN = /\\\s*\z/ unless const_defined?(:LINE_JOIN, false)

  # Tidies `input` and gives its lines to the block, one at a time.
  # @param input [IO, File, String] The input source to parse line by line
  # @yield [line] Gives each cleaned line to the block
  # @yieldparam line [String] The cleaned code line
  def code_lines(input)
    code_lines_with_num(input) { |line, _line_num| yield(line) }
  end

  # Tidies `input` and gives its lines to the block, one at a time, with their line numbers.
  #
  # @param input [IO, File, String] The input source to parse line by line
  # @yield [line, line_num, end_line_num, in_comment] A block that declares fewer parameters
  #   simply doesn't see the later values.
  # @yieldparam line [String] The cleaned code line. Empty for a line wholly within a comment
  #   block.
  # @yieldparam line_num [Integer] The line number (1-indexed) where this line appears in the input.
  #   For continuation lines (lines ending with backslash), the line number of the first line in the
  #   continuation sequence is provided.
  # @yieldparam end_line_num [Integer] The line number (1-indexed) of the LAST physical line this
  #   logical line spans. Identical to `line_num` for an ordinary, uncontinued line; for a folded
  #   backslash continuation it's the run's final physical line, not its first.
  # @yieldparam in_comment [Boolean] Whether the line starts within a comment block that an earlier
  #   line opened.
  def code_lines_with_num(input)
    in_comment = false

    joined_lines( input ) do |line, line_num, end_line_num|
      code, still_in_comment = strip_comments( line, in_comment )
      yield( code, line_num, end_line_num, in_comment )
      in_comment = still_in_comment
    end
  end

  private ######################################################################

  # Each line with those that a final backslash joins to it, and the numbers of its first and
  # last. Encoding is cleaned over the whole text at once, since that costs by the call as much
  # as by the size.
  def joined_lines(input)
    content  = ( input.respond_to?( :read ) ? input.read : input ).clean_encoding
    joined   = nil
    line_num = 0
    first    = 0

    content.each_line do |line|
      line_num += 1
      first = line_num if joined.nil?

      join = line.index( LINE_JOIN )
      if join
        joined = (joined || +'') << line[0, join]
        next
      end

      yield( joined.nil? ? line : joined << line, first, line_num )
      joined = nil
    end

    # The text can end on a line that asks for another
    yield( joined, first, line_num ) unless joined.nil?
  end

  # The line with a space for each comment, and whether a comment block is open at its end
  def strip_comments(line, in_comment)
    if in_comment
      close = line.index( '*/' )
      return +'', true if close.nil?

      line = " #{line[(close + 2)..]}"
    end

    # Most lines hold neither, and the search for comments costs more than this
    return line, false unless line.include?( '//' ) || line.include?( '/*' )

    return without_comments( line )
  end

  # The line break stays out of the search. A comment could take it, as one block left open
  # does, and one that ends in a backslash, though its lines are joined already.
  def without_comments(line)
    text = line.chomp
    code = +''
    kept = 0
    open = false

    CComments.each( text ) do |from, to, closed|
      code << text.byteslice( kept, from - kept ) << ' '
      kept = to
      open = !closed
    end

    code << text.byteslice( kept..) << line.byteslice( text.bytesize..)
    return code, open
  end

end
