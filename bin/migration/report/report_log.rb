# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'migration/report/glyphs'

module Migration

  # Where everything the migration reports goes: to the console through Loginator, and
  # into a record a report file can be written from afterward. Text goes out undecorated
  # by Loginator; the migration supplies its own glyphs, and leaves them out of the console
  # wherever Loginator's decorations are off (by default on Windows).
  class ReportLog
    Entry = Struct.new( :verbosity, :text )

    attr_reader :entries

    def initialize(loginator:)
      @loginator = loginator
      @entries = []
      # Loginator decorates nothing when its decorations are off
      @glyphs = !loginator.decorate( '', LogLabels::PASS ).empty?
    end

    def line(text = '', verbosity = Verbosity::NORMAL)
      @entries << Entry.new( verbosity, text )
      @loginator.log( text.empty? ? "\n" : console( text ), verbosity, LogLabels::NONE )
    end

    # A bulleted list in Loginator's style, with `<none>` when empty
    def list(items, header, verbosity = Verbosity::NORMAL)
      text = items.empty? ? "#{header} <none>" : ([header] + items.map { |item| " • #{item}" }).join( "\n" )
      @entries << Entry.new( verbosity, text )
      @loginator.log_list( items.map { |item| console( item ) }, header, verbosity, LogLabels::NONE )
    end

    private

    def console(text)
      return text if @glyphs

      return text.split( "\n", -1 ).map { |line| Glyphs.plain( line ) }.join( "\n" )
    end
  end
end
