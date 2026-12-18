# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'

module Migration

  # The closed vocabulary of log labels and what each means. A log line opens with line
  # numbers, then exactly one of these, then the change, then optionally why. Labels are
  # padded to the longest one a log shows, so it reads as columns.
  module Labels
    CHANGES = ['RENAMED', 'REWRITTEN', 'MOVED', 'REMOVED', 'ADDED', 'RESTRUCTURED'].freeze

    LEVELS = {
      'RENAMED'      => Verbosity::NORMAL,    # A key or list value renamed in place
      'REWRITTEN'    => Verbosity::NORMAL,    # A scalar value changed
      'MOVED'        => Verbosity::NORMAL,    # An entry relocated to another key path
      'REMOVED'      => Verbosity::NORMAL,    # An entry deleted
      'ADDED'        => Verbosity::NORMAL,    # An entry inserted
      'RESTRUCTURED' => Verbosity::NORMAL,    # A block regenerated in a new shape
      'DECIDED'      => Verbosity::NORMAL,    # Done as an interview answer chose
      'DEFAULTED'    => Verbosity::NORMAL,    # Done by safe default, with no answer given
      'NOTICE'       => Verbosity::NORMAL,    # Information that may need attention
      'UNMIGRATED'   => Verbosity::NORMAL,    # Recognized old configuration left as it is
      'WARNING'      => Verbosity::NORMAL,    # Likely rejected or misbehaving in current Ceedling
      'ERROR'        => Verbosity::ERRORS,    # Processing failed
      'SKIPPED'      => Verbosity::NORMAL,    # A referenced file not migrated
      'UNCHANGED'    => Verbosity::OBNOXIOUS  # Lines needing nothing
    }.freeze

    ALL = LEVELS.keys.freeze

    WIDTH = ALL.map( &:length ).max

    def self.level(label)
      return LEVELS.fetch( label )
    end

    # `label` padded to `width`, by default the longest label there is
    def self.pad(label, width = WIDTH)
      raise ArgumentError.new( "Unknown migration log label '#{label}'" ) unless LEVELS.key?( label )

      return label.ljust( width )
    end
  end
end
