# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/includes/quoted_includes'
require 'ceedling/includes/whole_file_include_guard'

# How the copy of a header that CMock writes beside a mock differs from the header.
#
# Pure functions over text, read as bytes.
module MockHeaderCopy

  # A name, its parentheses, which can hold one more pair, any attributes, and a body
  DEFINITION = /\b([A-Za-z_]\w*)\s*\((?>[^()]+|\([^()]*\))*+\)\s*(?:__attribute__\s*\(\([^{;]*?\)\)\s*)*\{/n unless const_defined?(:DEFINITION, false)

  # What reads like a definition inside a body
  KEYWORDS = %w[if for while switch].freeze unless const_defined?(:KEYWORDS, false)

  # Whether CMock left function bodies out of its copy of `input`, the text it read. It takes out
  # those of inline functions, whatever words a project declares them with, so their braces tell.
  def self.leaves_bodies_out?(input, copy)
    return braces( input ) != braces( copy )
  end

  # Whether one include guard keeps the second of the two out of a file that reads both
  def self.shares_guard?(header, copy)
    macro = WholeFileIncludeGuard.macro( header )
    return !macro.nil? && macro == WholeFileIncludeGuard.macro( copy )
  end

  # The functions whose bodies `header` has, and that neither its copy nor the source of its mock
  # defines. CMock mocks one declared `extern` only where its settings say so.
  def self.functions_dropped(header, copy, mock)
    return ( defined( header ) - defined( copy ) ).reject { |name| mocks?( mock, name ) }
  end

  # CMock writes a function out, and a parameter can have the same name. An FFF fake gives the name
  # to a macro.
  def self.mocks?(mock, name)
    return mock.b.match?( /(?<!\w)#{name}\s*\(|\bDEFINE_FAKE_\w+\s*\([^;\n]*(?<!\w)#{name}\s*[,)]/n )
  end

  def self.defined(text)
    return text.b.gsub( QuotedIncludes::INERT, ' ' ).scan( DEFINITION ).flatten.uniq - KEYWORDS
  end

  # CMock's copy has no comments
  def self.braces(text)
    return text.b.gsub( QuotedIncludes::INERT, '' ).count( '{' )
  end
  private_class_method :braces, :defined, :mocks?

end
