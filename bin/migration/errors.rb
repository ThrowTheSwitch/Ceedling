# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # Every failure the migration reports to the user. It ends the run for the file at
  # hand with nothing written, and carries a 1-based line (and column) when one applies.
  class Error < StandardError
    attr_reader :line, :column

    def initialize(message, line: nil, column: nil)
      super( message )
      @line = line
      @column = column
    end
  end

  # The file is not YAML Ceedling could read, or not a project configuration at all
  class ParseError < Error; end

  # A text edit did not have the effect on the data its rule declared. This is a defect in
  # a rule or an edit operation, never a problem with the user's file.
  class VerificationError < Error; end

  # Two files reference each other through :mixins or :import
  class CycleError < Error; end
end
