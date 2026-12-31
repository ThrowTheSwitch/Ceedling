# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'unicode/display_width'
require 'ceedling/interview/renderer'
require 'migration/report/glyphs'

module Migration

  # Where everything the migration reports goes: to the console through Loginator, and
  # into a record a report file can be written from afterward. Text goes out undecorated
  # by Loginator; the migration supplies its own glyphs, and leaves them out of the console
  # wherever Loginator's decorations are off (by default on Windows).
  #
  # Given a `wrapper` (an Interview::Renderer, for a terminal), a line logged with a `hang`
  # wraps on the console at the terminal's width, its continuation lines starting `hang`
  # columns in, or under the text after its first word for `hang: :lead`. List items wrap
  # under their text. The record keeps every line whole.
  class ReportLog
    Entry = Struct.new( :verbosity, :text )

    attr_reader :entries

    def initialize(loginator:, wrapper: nil)
      @loginator = loginator
      @wrapper = wrapper
      @entries = []
      # Loginator decorates nothing when its decorations are off
      @glyphs = !loginator.decorate( '', LogLabels::PASS ).empty?
    end

    # Lines wrap at the terminal's width, measured as each is printed, and only when
    # `output` is a terminal: piped output keeps each line whole
    def self.for_console(loginator:, output:)
      terminal = output.respond_to?( :tty? ) && output.tty?
      return new( loginator: loginator, wrapper: terminal ? Interview::Renderer.new( output: output ) : nil )
    end

    def line(text = '', verbosity = Verbosity::NORMAL, hang: nil)
      @entries << Entry.new( verbosity, text )
      @loginator.log( text.empty? ? "\n" : wrap( console( text ), hang ), verbosity, LogLabels::NONE )
    end

    # `title` between rules of dashes as wide as it is, as Ceedling's own summaries are
    def banner(title, verbosity = Verbosity::NORMAL)
      @entries << Entry.new( verbosity, ReportLog.banner( Glyphs.plain( title ) ) )
      @loginator.log( ReportLog.banner( console( title ) ), verbosity, LogLabels::NONE )
    end

    def self.banner(title)
      rule = '-' * Unicode::DisplayWidth.of( title )
      return "#{rule}\n#{title}\n#{rule}"
    end

    # A bulleted list in Loginator's style, with `<none>` when empty
    def list(items, header, verbosity = Verbosity::NORMAL)
      text = items.empty? ? "#{header} <none>" : ([header] + items.map { |item| " • #{item}" }).join( "\n" )
      @entries << Entry.new( verbosity, text )
      @loginator.log_list( items.map { |item| item_text( console( item ) ) }, header, verbosity, LogLabels::NONE )
    end

    private

    # Room narrower than this would put a word or two on each line; overflow reads better
    MIN_ROOM = 20

    # An item as Loginator will print it after its bullet, wrapped under its own text
    def item_text(item)
      return wrap( " • #{item}", 3 ).delete_prefix( ' • ' )
    end

    def wrap(text, hang)
      hang = Unicode::DisplayWidth.of( text[/\A\S+\s+/] || '' ) if hang == :lead
      return text if @wrapper.nil? || hang.nil? || @wrapper.width - hang < MIN_ROOM

      # The wrapper keeps a line's leading spaces on its continuations, and hangs from there
      return @wrapper.wrap( text, hang: hang - text[/\A */].length ).join( "\n" )
    end

    def console(text)
      return text if @glyphs

      return text.split( "\n", -1 ).map { |line| Glyphs.plain( line ) }.join( "\n" )
    end
  end
end
