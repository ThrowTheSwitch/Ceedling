# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/includes/quoted_includes'

# The defaults of a header that preprocessing settled in the copy CMock writes beside a mock.
#
# A header gives a macro a default under `#ifndef`, for a file that defines none ahead of it. A copy
# made from preprocessed text holds the default outright, so it no longer gives way to that file.
#
# Pure functions over text, read as bytes.
module SettledDefaults

  # The macros a conditional asks to be undefined
  TESTED = /#{QuotedIncludes::HASH}(?:ifndef[ \t]+(?<name>\w+)|(?:el)?if\b(?<condition>[^\n]*))/n unless const_defined?(:TESTED, false)
  NEGATED = /!\s*defined\s*\(?\s*(\w+)/n unless const_defined?(:NEGATED, false)

  # A definition or an #undef. A parenthesis against the name makes a macro with parameters, which is
  # no setting.
  DEFINED = /#{QuotedIncludes::HASH}(?<word>define|undef)[ \t]+(?<name>\w+)(?![\w(])(?<value>[^\n]*)/n unless const_defined?(:DEFINED, false)

  # The filename that an #include ends in, or the macro that stands for its path
  INCLUDED = %r{#{QuotedIncludes::HASH}(?:include|import)\b[ \t]*(?:["<](?:[^">\n]*[/\\])?(?<name>[^">/\\\n]+)[">]|[A-Za-z_])}n unless const_defined?(:INCLUDED, false)

  # Parentheses around the whole of a value
  ENCLOSED = /\A(\((?:[^()]|\g<1>)*\))\z/n unless const_defined?(:ENCLOSED, false)

  INTEGER = /\A(0x\h+|0b[01]+|\d+)[ul]*\z/i unless const_defined?(:INTEGER, false)

  # `{ macro => value }` for each default of `header` that `copy` holds outright
  def self.in(header, copy)
    header, copy = [header, copy].map { |text| directives( text ) }
    defaults     = tested( header ) - tested( copy )

    return defaults.to_h { |macro| [macro, definitions( copy, macro ).last] }.compact
  end

  # The text with each directive on one line and no comments. A comment's text can look like a
  # directive, and a string can hold what looks like a comment.
  def self.directives(text)
    return text.b.gsub( /\\\r?\n/n, '' ).gsub( QuotedIncludes::INERT ) { |inert| inert.start_with?( '/' ) ? ' ' : inert }
  end

  # Each value that `directives` give `macro` and don't undefine again, once, in order
  def self.definitions(directives, macro)
    return [] unless directives.include?( macro )

    found = []
    directives.scan( DEFINED ) do
      match = $~
      next unless match[:name] == macro

      match[:word] == 'undef' ? found.clear : found << blanks( match[:value].strip, ' ' )
    end
    return found.uniq
  end

  def self.undefined?(directives, macro)
    return directives.include?( macro ) && directives.scan( DEFINED ).any? { |word, name, _| word == 'undef' && name == macro }
  end

  # The directives in parts that end where each #include brings in a file, as `[part, filename]`. The
  # filename is :unnamed where a macro gives it, and the last part has none.
  def self.parts(directives)
    ends  = directives.to_enum( :scan, INCLUDED ).map { [$~.begin( 0 ), $~[:name] || :unnamed] } << [directives.size, nil]
    start = 0
    return ends.map { |at, name| [directives[start...at], name].tap { start = at } }
  end

  # Whether two values are the same but for how they are written
  def self.same?(value, other)
    return plain( value ) == plain( other )
  end

  # A value without blanks and parentheses around it, and as a number if it is one
  def self.plain(value)
    text = blanks( value, '' )
    text = text[1..-2] while text.match?( ENCLOSED )
    number = text[INTEGER, 1]

    return ( number && Integer( number, exception: false ) ) || text
  end

  # The text with `one` in place of each run of blanks outside a string
  def self.blanks(text, one)
    return text.gsub( /#{QuotedIncludes::INERT}|\s+/n ) { |found| found.strip.empty? ? one : found }
  end

  def self.tested(directives)
    found = []
    directives.scan( TESTED ) { found.concat( $~[:name] ? [$~[:name]] : $~[:condition].scan( NEGATED ).flatten ) }
    return found.uniq
  end
  private_class_method :blanks, :tested, :plain

end
