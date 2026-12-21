# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The Unity test file opening that defines an empty setUp() and tearDown()
UNITY_TEST_PREAMBLE = "#include \"unity.h\"\nvoid setUp(void) {}\nvoid tearDown(void) {}\n".freeze

# The Partials test file opening, whose test defines its own setUp() and tearDown() or none
PARTIALS_TEST_PREAMBLE = "#include \"unity.h\"\n#include \"ceedling.h\"\n".freeze

# The few shapes of C source that specs write into projects.
#
# Every function returns a file's text, or a Hash of paths to texts, and touches nothing
# else. A spec writes the text itself, with its own `write`, `File.write` or file tree.
# Call these as `CFixtures.name( ... )`, since a lambda defined in a `describe` body can't
# reach an included module's methods.
module CFixtures
  # An include is bare for a system header and for a macro call such as TEST_PARTIAL_ALL_MODULE(calc)
  BARE_INCLUDE = /\A(?:<|[A-Z0-9_]+\()/

  # The directive that includes `name`, quoted unless it is a system header or a macro call
  def include_line(name)
    return "#include #{name}\n" if name.match?( BARE_INCLUDE )
    return "#include \"#{name}\"\n"
  end

  # A test file of the preamble, an include for each name in order, then the body as given
  def test_file(*includes, body: '', preamble: :unity)
    head = case preamble
           when :unity    then UNITY_TEST_PREAMBLE
           when :partials then PARTIALS_TEST_PREAMBLE + "void setUp(void) {}\nvoid tearDown(void) {}\n"
           when :none     then ''
           else raise ArgumentError, "Unknown test file preamble #{preamble.inspect}"
           end

    return [head, *includes.map { |name| include_line( name ) }, body].join
  end

  # The lines inside a one-line include guard, with #endif commented by the guard if asked
  def guarded_header(guard, *lines, endif_comment: false)
    return "#ifndef #{guard}\n#define #{guard}\n#{lines_text( lines )}#endif#{endif_comment ? " // #{guard}" : ''}\n"
  end

  # A source file that includes the header, or each of an Array of them, or none for nil
  def module_source(header, *lines)
    return Array( header ).map { |name| include_line( name ) }.join + lines_text( lines )
  end

  # One prototype per function, unguarded. A bare name is an int function of no arguments.
  def mockable_header(*functions)
    return lines_text( functions.map { |function| prototype( function ) } )
  end

  # A header and the source that defines its functions, each returning `value`. Each function
  # is a bare C identifier, since the source defines it as `int name(void)`.
  def c_module(stem, *functions, value: 0, guard: nil, include_header: true)
    other = functions.find { |function| !function.match?( /\A[A-Za-z_][A-Za-z0-9_]*\z/ ) }
    raise ArgumentError, "A c_module function must be a C identifier, not #{other}" if other

    prototypes = functions.map { |function| prototype( function ) }
    header     = guard.nil? ? lines_text( prototypes ) : guarded_header( guard, *prototypes )
    includes   = include_header ? "#{File.basename( stem )}.h" : nil
    definition = functions.map { |function| "int #{function}(void) { return #{value}; }" }

    return { "#{stem}.h" => header, "#{stem}.c" => module_source( includes, *definition ) }
  end

  # A Partial's module header, whose guard is named from its file, and the source that includes it
  def partials_module(stem, prototypes:, source:)
    base = "#{File.basename( stem )}.h"
    name = base.gsub( /[^A-Za-z0-9]/, '_' ).upcase
    raise ArgumentError, "A guard named from #{stem} would start with a digit" if name.match?( /\A\d/ )

    return {
      "#{stem}.h" => guarded_header( name, *Array( prototypes ).map { |text| "#{text};" } ),
      "#{stem}.c" => module_source( base, *Array( source ) )
    }
  end

  # The text of lines, each with exactly one trailing newline
  def lines_text(lines)
    return lines.map { |line| line.end_with?( "\n" ) ? line : "#{line}\n" }.join
  end

  # A function as a prototype: a name alone is int name(void), and a whole prototype only gets its semicolon
  def prototype(function)
    return function.include?( '(' ) ? "#{function};" : "int #{function}(void);"
  end

  module_function :include_line, :test_file, :guarded_header, :module_source, :mockable_header, :c_module,
                  :partials_module, :lines_text, :prototype
end
