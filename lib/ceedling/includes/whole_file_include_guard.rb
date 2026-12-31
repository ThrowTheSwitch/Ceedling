# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Whether a header's text has the include guard that HeaderCollisionGuidance asks for: an
# #ifndef and its #define first, and their #endif last. A guard of any other shape is taken
# for none, which costs a needless option there, and at most a needless copy of a header (see
# MockHeaderCopy).
module WholeFileIncludeGuard

  def self.in?(text)
    return !macro( text ).nil?
  end

  # The guard's macro, or nil
  def self.macro(text)
    code  = code_lines( text )
    macro = code.first.to_s[/\A#\s*ifndef\s+(\w+)\z/, 1]
    return nil unless macro && code[1].to_s.match?( /\A#\s*define\s+#{macro}(?!\w)/ )

    return closing_line( code ) == code.size - 1 ? macro : nil
  end

  # The lines that hold more than a comment, from the first that is no #pragma. They are read as
  # bytes, since a header may be in any encoding.
  def self.code_lines(text)
    text = text.b.delete_prefix( "\xEF\xBB\xBF".b ).gsub( %r{/\*.*?\*/|//[^\n]*}m, ' ' )
    return text.lines.map( &:strip ).reject( &:empty? ).drop_while { |line| line.match?( /\A#\s*pragma\b/ ) }
  end

  # The index of the line whose #endif closes the conditional the first line opens, or nil
  def self.closing_line(code)
    depth = 0

    return code.index do |line|
      depth += 1 if line.match?( /\A#\s*if/ )
      depth -= 1 if line.match?( /\A#\s*endif\b/ )
      depth.zero?
    end
  end
  private_class_method :code_lines, :closing_line
end
