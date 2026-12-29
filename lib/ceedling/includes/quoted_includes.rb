# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Reads and respells the paths a C file quotes in its #include directives.
#
# A quoted path is the only kind a compiler looks for beside the including file. The reading is
# literal, with no macro expanded and no condition evaluated, so an #include in a branch the
# compiler skips counts too. Text in comments and in other strings doesn't.
#
# Pure functions over text of any encoding, read as bytes.
module QuotedIncludes

  # What may stand between a directive's parts: blanks, comments and line continuations. Atomic,
  # since a comment once matched must never stretch to the end of a later one.
  GAP = %r{(?>(?:[ \t\v\f]|\\\r?\n|/\*.*?\*/)*)}mn unless const_defined?(:GAP, false)

  # Text that is no directive and could look like one. A quote its line never closes, as an
  # apostrophe in an #error's words, ends with that line.
  INERT = %r{//(?>(?:\\\r?\n|[^\n])*)|/\*.*?(?:\*/|\z)|"(?:\\\r?\n|\\.|[^"\\\n])*(?:"|(?=\n)|\z)|'(?:\\\r?\n|\\.|[^'\\\n])*(?:'|(?=\n)|\z)}mn unless const_defined?(:INERT, false)

  # What opens a directive: the start of a line, which a byte order mark may stand ahead of, and a
  # `#` in either of its spellings
  HASH = /^(?:(?<=\A)\xEF\xBB\xBF)?#{GAP}(?:\#|%:)#{GAP}/n unless const_defined?(:HASH, false)

  # GCC and Clang take #import in C as an #include read once
  INCLUDE = /#{HASH}(?:include|import)#{GAP}"/n unless const_defined?(:INCLUDE, false)

  # What else looks for a quoted path where an #include would
  PROBE = /(?:\b__has_(?:include|embed)#{GAP}\(|#{HASH}embed)#{GAP}"/n unless const_defined?(:PROBE, false)

  # A quoted path in an #include or a probe, with all ahead of it, or inert text
  QUOTED = /(?<include>#{INCLUDE})(?<path>[^"\n]+)"|(?<probe>#{PROBE})(?<path>[^"\n]+)"|#{INERT}/n unless const_defined?(:QUOTED, false)

  # An #include whose file no quoted path gives: one a macro names, or an #include_next, which
  # searches on from the directory its own file was found in. A probe a macro names is one too.
  UNQUOTED = /#{HASH}(?:include_next\b|(?:include|import|embed)#{GAP}[A-Za-z_])|\b__has_(?:include|embed)#{GAP}\(#{GAP}[A-Za-z_]|(?<inert>#{INERT})/n unless const_defined?(:UNQUOTED, false)

  # Each path an #include quotes, once
  def self.paths(content)
    found = []
    scan( content, QUOTED ) { |match| found << decoded( match[:path] ) if match[:include] }
    return found.uniq
  end

  # Whether some #include finds its file by more than a quoted or bracketed path
  def self.unquoted?(content)
    scan( content, UNQUOTED ) { |match| return true unless match[:inert] }
    return false
  end

  # `content` with each path in an #include or a probe replaced by the block's answer for
  # it. No line moves.
  def self.respell(content)
    return content.b.gsub( QUOTED ) do |text|
      match = Regexp.last_match
      ahead = match[:include] || match[:probe]
      ahead ? ahead + yield( decoded( match[:path] ) ).b + '"' : text
    end
  end

  def self.scan(content, pattern)
    content = content.b
    return unless content.match?( /include|import|embed/n )

    content.scan( pattern ) { yield Regexp.last_match }
  end

  # A path as the rest of Ceedling spells paths
  def self.decoded(path)
    return path.dup.force_encoding( Encoding::UTF_8 )
  end
  private_class_method :scan, :decoded

end
