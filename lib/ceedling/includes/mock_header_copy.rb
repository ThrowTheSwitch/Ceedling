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

  # CMock's copy has no comments
  def self.braces(text)
    return text.b.gsub( QuotedIncludes::INERT, '' ).count( '{' )
  end
  private_class_method :braces

end
