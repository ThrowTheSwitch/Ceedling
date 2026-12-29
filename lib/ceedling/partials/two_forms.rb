# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/test_invoker/compilation_retryinator'
require 'ceedling/constants'

module Partials
  # A generated Partial header's two forms, and how one file holds both.
  #
  # A Partial's headers stand in for a module's real header. Whether they can share a file with
  # that header, and with other modules' headers, depends on C that only the compiler reads
  # correctly. So each header is written twice over. The first form suits nearly every test. The
  # second includes more and defines less, for a file the first form doesn't compile.
  module TwoForms
    # Selects the second form. Without it, every generated header reads as its first form.
    MACRO = 'CEEDLING_PARTIALS_SECOND_FORM'.freeze unless const_defined?(:MACRO, false)

    # What every generated header opens and closes with (see PartialHeaderWriter)
    OPENING = /\A#ifndef \S+\n#define \S+\n\n/ unless const_defined?(:OPENING, false)
    CLOSING = %r{^#endif // \S+\n\n\z} unless const_defined?(:CLOSING, false)

    # One header holding both forms, each given as the whole header it would be alone. Equal
    # forms need only one.
    #
    # Both stand inside the header's one include guard. The macro's test takes the blank line
    # below the guard, so each line of the first form keeps its number, which compiler messages
    # and debug information show.
    def self.merge(first, second)
      return first if first == second

      opening = first[OPENING]
      closing = first[CLOSING]
      one, two = [first, second].map { |text| text.delete_prefix( opening ).delete_suffix( closing ) }

      return "#{opening.chomp}#ifndef #{MACRO}\n#{one}#else\n#{two}#endif\n#{closing}"
    end

    # The ways to compile a file that may read generated headers: `attempt`, then the same with
    # their second form. The first form always goes first, so which form an object holds follows
    # from the files alone and never from an earlier build.
    #
    # `arg_hash` holds the compile's own arguments, which `attempt` changes some of.
    def self.attempts(attempt, arg_hash)
      return [attempt, second_attempt( attempt, arg_hash )]
    end

    # Repeats `attempt` with the second form, quietly, since its file already has a progress line.
    #
    # It writes a dependency file of its own. A compile that fails then leaves the first form's
    # in place, which is the failure a developer is shown.
    def self.second_attempt(attempt, arg_hash)
      defines, dependencies = arg_hash.merge( attempt.changes ).values_at( :defines, :dependencies )
      changes = { defines: defines + [MACRO], dependencies: second_dependencies( dependencies ) }

      return CompilationRetryinator::Attempt.new(
        name: :"#{attempt.name}_second_form", changes: attempt.changes.merge( changes ), verbosity: Verbosity::OBNOXIOUS
      )
    end

    # The dependency file of the second form, by that of the first
    def self.second_dependencies(dependencies)
      return "#{dependencies}.second_form"
    end

    # Whether `attempt` compiles with the second form
    def self.second?(attempt)
      return attempt.changes.fetch( :defines, [] ).include?( MACRO )
    end
  end
end
