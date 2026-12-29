# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/filesystem/file_wrapper'

# Writes one of a Partial's generated headers one item at a time.
#
# GeneratorPartials decides what each item is. The writer keeps the state that spans items: the
# blank lines around functions and the source's later includes, which go where the module
# header's items end. Every generated header opens and closes the same way, so the writer owns
# both ends.
class PartialHeaderWriter

  # @param io   [IO]     Output file handle
  # @param name [String] The header's filename, from which its own include guard comes
  def initialize(io:, name:)
    @io     = io
    @guard  = FileWrapper.generate_include_guard( name )
    @written           = false
    @last_was_function = false
    @condition         = nil
  end

  # Everything above the header's own content: its include guard, the spoof of the real module
  # header's guard, and the includes that header carries.
  #
  # The order of the last two is the whole point. A carried header can transitively reach the
  # real module header, so the spoof has to be satisfied before any include is processed rather
  # than after. And relocated content names things a generated file does not define, so without
  # the includes it compiles only where something earlier in the translation unit happened to
  # supply those names.
  #
  # @param include_guard [String, nil] The real module header's own guard, or nil when it has none
  #   and so supplies nothing to spoof
  # @param includes      [Array]       The includes ahead of the header's content
  # @param flag          [String, nil] Defined ahead of the spoof only when the real header's guard
  #   isn't yet, so content the real header would supply follows only where it hasn't arrived
  # @param wanted        [String, nil] As `flag`, for the types and macros the real header would supply
  # @param clashes       [Array<String>] Names the real header defines that no file may hold
  #   beside this one. The compile stops where the real header came first.
  def preamble(include_guard, includes, flag: nil, wanted: nil, clashes: [])
    @io << "#ifndef #{@guard}\n"
    @io << "#define #{@guard}\n\n"
    _spoof( include_guard, [flag, wanted].compact ) if include_guard
    _stop( include_guard && wanted, clashes ) if clashes.any?
    return if includes.empty?

    includes.each { |include| @io << "#{include}\n" }
    @io << "\n"
  end

  # A line of content that is no function, such as a macro, a type or an extern. With `under`,
  # a file reads it only where that macro is defined. Neighbors under one macro share its #ifdef.
  def line(text, under: nil)
    _stand_under( under )
    @io << text << "\n"
    _wrote( function: false )
  end

  # A function's signature, set apart from what precedes it by a blank line
  def function(signature)
    _stand_under( nil )
    @io << "\n" if @written and !@last_was_function
    @io << signature << ";\n\n"
    _wrote( function: true )
  end

  # The source's includes after the module header, written where the header's items end, as the
  # source meets them when it compiles. The spoof keeps the real header out, so these includes
  # find its types and macros only in what a generated header writes ahead of them. `macros` are
  # header macros held back until the includes, which come first, `under` a macro as `line` takes.
  # Both lists are consumed, so only the first call with includes writes anything.
  def following_includes(includes, macros: [], under: nil)
    return if includes.empty?

    macros.each { |macro| line( macro.text, under: under ) }
    _stand_under( nil )
    @io << "\n" if @written and !@last_was_function
    includes.each { |include| @io << "#{include}\n" }
    @io << "\n"
    macros.clear
    includes.clear
    # The includes end in a blank line, as a function does
    _wrote( function: true )
  end

  # A blank line before the guard's close when the last item didn't already end in one
  def finish
    _stand_under( nil )
    @io << "\n" if @written and !@last_was_function
    @io << "#endif // #{@guard}\n\n"
  end

  private

  # Closes the #ifdef that content stands under and opens another, where the two differ
  def _stand_under(macro)
    return if macro == @condition

    @io << "#endif\n" if @condition
    @io << "#ifdef #{macro}\n" if macro
    @condition = macro
  end

  # `macros` note that the real header hasn't arrived, which its guard can't say once spoofed
  def _spoof(include_guard, macros)
    @io << "#ifndef #{include_guard}\n#{macros.map { |macro| "#define #{macro}\n" }.join}#endif\n" if macros.any?
    @io << "#define #{include_guard}\n\n"
  end

  # A real header without a guard leaves nothing that says whether it came first, so the
  # compile stops either way
  def _stop(wanted, clashes)
    error = "#error \"The real header defines #{clashes.join( ', ' )}, and may come before this one\"\n"
    @io << (wanted ? "#ifndef #{wanted}\n#{error}#endif\n\n" : "#{error}\n")
  end

  def _wrote(function:)
    @last_was_function = function
    @written           = true
  end
end
