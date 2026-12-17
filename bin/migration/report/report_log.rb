# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'

module Migration

  # Where everything the migration reports goes: to the console through Loginator, and
  # into a record a report file can be written from afterward. Text goes out undecorated
  # by Loginator; the migration supplies its own glyphs.
  class ReportLog
    Entry = Struct.new( :verbosity, :text )

    attr_reader :entries

    def initialize(loginator:)
      @loginator = loginator
      @entries = []
    end

    def line(text = '', verbosity = Verbosity::NORMAL)
      @entries << Entry.new( verbosity, text )
      @loginator.log( text.empty? ? "\n" : text, verbosity, LogLabels::NONE )
    end

    # A bulleted list in Loginator's style, with `<none>` when empty
    def list(items, header, verbosity = Verbosity::NORMAL)
      text = items.empty? ? "#{header} <none>" : ([header] + items.map { |item| " • #{item}" }).join( "\n" )
      @entries << Entry.new( verbosity, text )
      @loginator.log_list( items, header, verbosity, LogLabels::NONE )
    end
  end
end
