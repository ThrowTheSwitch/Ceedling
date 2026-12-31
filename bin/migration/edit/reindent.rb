# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # Moves lines of YAML left or right as a block, keeping every line's indentation relative
  # to the others, which is all YAML's structure depends on. Blank lines stay empty.
  module Reindent

    def self.shift(lines, delta)
      return lines.map { |line| shift_line( line, delta ) }
    end

    def self.shift_line(line, delta)
      return '' if line.strip.empty?
      return (' ' * delta) + line if delta.positive?

      return line[[-delta, line[/\A */].length].min..]
    end

    private_class_method :shift_line
  end
end
