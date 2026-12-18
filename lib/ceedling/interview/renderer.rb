# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'io/console'
require 'unicode/display_width'

module Interview

  # Everything a person reads during an interview, and nothing else.
  #
  # Rendering lives apart from asking so every source shares one look and the layout can be
  # tested without a terminal. Text wraps to the terminal width measured in display columns,
  # not characters, so emoji, CJK text, and the ↳ arrow in configuration paths line up.
  class Renderer

    DEFAULT_WIDTH = 80

    # Narrower than this and wrapping would put a word or two per line; overflow reads better
    MIN_ROOM = 20

    # Question text starts after a list bullet, as Loginator writes lists, and everything
    # under a question lines up with that text
    INDENT = 3

    CONTROLS_HINT = '?=help, d=defaults for rest, q=quit'

    # What every reply can be, shown once before the first question
    LEGEND = [
      'Answer each question with:',
      ' • y or n: yes or no; the capital letter is the default (Enter)',
      ' • a number: one of the listed choices',
      ' • ?: more about this question',
      ' • d: take the defaults for every remaining question',
      ' • q: quit'
    ].freeze

    attr_reader :output

    # `width` fixes the wrap width, for tests and for output that is not a terminal. Left
    # nil, the terminal is measured on every use so a resized window is honored.
    def initialize( output: $stdout, width: nil )
      @output = output
      @width  = width
    end

    def width() = @width || terminal_width

    # What each reply can be, followed by a blank line
    def legend
      LEGEND.each { |line| emit( wrap( line, hang: INDENT - 1 ) ) }
      @output.puts
    end

    # The title as a list item, the context under it, and for a choice its numbered options
    def question( question )
      emit( wrap( "• #{question.title}", indent: 1, hang: INDENT - 1 ) )
      question.context.each { |line| emit( wrap( line, indent: INDENT ) ) }
      options( question ) if question.kind == :choice
    end

    # A blank line once a question is done with, so the next starts apart from it
    def answered() = @output.puts

    def prompt( question )
      @output.print( Prompts.for( question ) )
      @output.flush
    end

    def help( question )
      emit( wrap( question.help || 'No further help for this question.', indent: INDENT ) )
    end

    def problem( message ) = emit( wrap( "! #{message}", indent: INDENT, hang: 2 ) )

    def notice( message ) = emit( wrap( message, indent: INDENT ) )

    # Lines of text no wider than the wrap width. Each line of the text wraps on its own,
    # keeping its own leading spaces on every piece; `indent` precedes every line and `hang`
    # further indents the continuation lines. A word wider than the room is left whole.
    def wrap( text, indent: 0, hang: 0 )
      return text.to_s.split( "\n", -1 ).flat_map { |line| wrap_line( line, indent, hang ) }
    end

    private

    def emit( lines ) = lines.each { |line| @output.puts( line ) }

    # Numbered options in one column, the recommendation marked after the longest label
    def options( question )
      column = question.options.map { |_value, label| display( label ) }.max
      @output.puts
      question.options.each_with_index do |(value, label), index|
        @output.puts( option_line( question, index, label, value == question.default ? column : nil ) )
      end
      @output.puts
    end

    # `column` is given only for the recommended option, which is the only one padded
    def option_line( question, index, label, column )
      number = (index + 1).to_s.rjust( question.options.size.to_s.size )
      line = "#{' ' * INDENT}#{number}) #{label}"
      return line if column.nil?

      return "#{line}#{' ' * (column - display( label ))}  (recommended)"
    end

    def wrap_line( line, indent, hang )
      lead = (' ' * indent) + line[/\A[ \t]*/]
      words = line.strip.scan( /\S+\s*/ )
      return [''] if words.empty?

      first, *rest = fill( words, [width - display( lead ), MIN_ROOM].max, hang )
      return ["#{lead}#{first}"] + rest.map { |piece| "#{lead}#{' ' * hang}#{piece}" }
    end

    # Greedy fill: a word starts a new line when adding it would pass the room. Spacing
    # between words on one line is kept as written, so aligned context stays aligned.
    def fill( words, room, hang )
      lines = [+'']
      words.each do |word|
        lines << +'' if overflows?( lines.last, word, lines.size == 1 ? room : room - hang )
        lines.last << word
      end
      return lines.map( &:rstrip )
    end

    def overflows?( line, word, limit ) = !line.empty? && display( line + word.rstrip ) > limit

    def display( text ) = Unicode::DisplayWidth.of( text )

    def terminal_width
      return DEFAULT_WIDTH unless @output.respond_to?( :tty? ) && @output.tty? && @output.respond_to?( :winsize )

      columns = @output.winsize[1]
      return columns.positive? ? columns : DEFAULT_WIDTH
    rescue SystemCallError, IOError
      return DEFAULT_WIDTH
    end

  end

  # The prompt line for each kind of question, which names its default and its controls
  module Prompts

    LEAD = ' ' * Renderer::INDENT

    def self.for( question )
      return send( question.kind, question )
    end

    def self.choice( question )
      count = question.options.size
      range = count == 1 ? '1' : "1-#{count}"
      return "#{LEAD}Choice [#{range}, #{Renderer::CONTROLS_HINT}] (#{question.number_of( question.default )}): "
    end

    def self.confirm( question )
      marks = question.default ? 'Y/n' : 'y/N'
      return "#{LEAD}[#{marks}/?/d/q]: "
    end

    def self.text( question )
      default = question.default.nil? ? '' : " [#{question.default}]"
      return "#{LEAD}Value (#{Renderer::CONTROLS_HINT})#{default}: "
    end

  end

end
