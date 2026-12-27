# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Reads the file paths a toolchain's output mentions.
#
# Toolchains place a path in many ways: `a.h:12:3` (GCC, Clang), `"a.h",12` (IAR),
# `"a.h", line 12` (Arm armcc, TI, Green Hills), `a.h(12)` (MSVC), and inside prose such
# as `declared at line 5 of "a.h"`. Rather than parse each format, a path is any token
# that ends in a wanted extension. A double-quoted path may hold spaces. An unquoted one
# ends at whitespace or punctuation no path holds, apart from a Windows drive letter's
# colon. Reading too much is safe here: a caller compares each path against files it
# knows, so a stray match finds nothing.
module ToolchainOutput
  HEADER_EXTENSIONS = %w[h hh hpp hxx].freeze

  # Characters that end an unquoted path
  PATH_STOP = %q{\s"'`(),:;<>\[\]}

  # What a compiler asked for color puts around its words. GCC ends each with a second sequence.
  COLOR = /\e\[[\d;]*[mK]/

  # The location a line opens with, in each family's format. An echoed source line opens with
  # space, a gutter, or C text that no location starts with. A path here holds no colon past its
  # drive letter, which also keeps the scan linear.
  ERROR_PATH = %q{(?!//\s)(?=\S)(?:[A-Za-z]:)?[^:"|*\n]+}
  LOCATION   = /
    \A(?:
      #{ERROR_PATH}:\d+(?::\d+)?: |              # GCC, Clang
      "[^"\n]+",\s?(?:line\s)?\d+(?:\s\(col\.\s\d+\))?:? |  # IAR, Arm armcc, TI, Green Hills
      #{ERROR_PATH}\(\d+(?:,\d+)*\)\s?:          # MSVC
    )
  /xi

  # What follows the path in an unquoted location
  LINE_NUMBER = /(?::\d+(?::\d+)?:|\(\d+(?:,\d+)*\)\s?:)\s*\z/

  # A location and then the word error. Only what follows the location counts, so the word in a
  # path or in a message means nothing.
  ERROR_LINE = /#{LOCATION}\s*(?:fatal\s|internal\scompiler\s)?error(?=\s*[\[:\#]|\s+[A-Z]*\d)/i

  # GCC, Clang, MSVC, and then EDG front ends, such as IAR's and Arm's
  MISSING_FILE = /no such file or directory|file not found|\bC1083\b|(?:could|can)\s?not open (?:source|input)/i

  # Where such an error gives the file's name, the surest first. Clang can add advice with more
  # quotes in it. MSVC can say the rest in the user's language, with an apostrophe in it.
  MISSING_NAMES = [/'([^']+)' file not found/, /"([^"]+)"/, /error: (.+?): no such file/i, /.*'([^']+)'/].freeze

  WARNING_LINE = /#{LOCATION}\s*warning/i

  # What marks a line as giving the place of an earlier declaration
  EARLIER = /previous|originally|see declaration|declared at line/i

  # The same inside an EDG message, which can break at any blank, and names no file where it is the one
  # it opens with
  DECLARED_AT = /\bat\s+line\s+(?<line>\d+)(?:\s+of\s+"(?<file>[^"]+)")?/i

  # What GCC prints ahead of the messages in one function
  CONTEXT_LINE = /: (?:In|At) [^:]*:\s*\z/

  # A line of the #include chain that a compiler prints ahead of a message
  CHAIN_LINE = /\A(?:In file included|\s+) from /

  # Headers the output names, each once, in order of first mention
  def self.headers(output)
    return paths( output, "(?:#{HEADER_EXTENSIONS.join( '|' )})" )
  end

  # The first line that reports an error, trimmed, or nil. A warning that -Werror turns into an
  # error is one.
  def self.first_error(output)
    return lines_of( output ).find { |line| line.match?( ERROR_LINE ) }&.strip
  end

  # The first line that a tool says of itself, or else the first that says anything, trimmed, or nil. A
  # warning about a file can stand ahead of what stopped the tool.
  def self.first_words(output)
    lines = unplaced_lines( output ).grep_v( CONTEXT_LINE ) + lines_of( output )
    return lines.map( &:strip ).find { |line| !line.empty? }
  end

  # Where the first error stands, and where its message or its notes place an earlier declaration of
  # the same name, as `[file, line number]`
  def self.clashing_places(output)
    report = first_report( output )
    opened = clash_lines( report ).filter_map { |line| opening_place( line ) }
    inside = report.join.to_enum( :scan, DECLARED_AT ).map { [$~[:file] || opened.first.first, $~[:line].to_i] }

    return opened + inside
  end

  # What the first error says, with the notes that place an earlier declaration. Empty without an error
  # at a line.
  def self.first_clash(output)
    return clash_lines( first_report( output ) ).join
  end

  # The file that asked for one the compiler could not find, and that one's name, as the first error
  # gives them. Nil for any other error. Either can have any name. GCC gives the missing one no quotes.
  def self.missing_file(output)
    error = first_error( output )
    return nil unless error&.match?( MISSING_FILE )

    message = error.delete_prefix( error[LOCATION] )
    name    = MISSING_NAMES.lazy.filter_map { |pattern| message[pattern, 1] }.first
    return name && [opening_place( error ).first, name]
  end

  # Whether the first error is one that only a change to the files read can take away. A failure
  # with no such line may be the machine's. A missing file can be added, and no list of the files
  # read names it.
  def self.blames_source?(output)
    error = first_error( output )
    return !error.nil? && !error.match?( MISSING_FILE )
  end

  # The lines that a tool says of itself. They open with no location, with no space, as an echoed
  # source line does, and with no #include chain, whose paths can hold any word.
  def self.unplaced_lines(output)
    return lines_of( output ).grep( /\A\S/ ).grep_v( Regexp.union( LOCATION, CHAIN_LINE ) )
  end

  # The headers whose #include directives led to the first error, innermost first. GCC prints
  # that chain from the inside out, and indents each line after the first. Clang prints it from
  # the outside in.
  def self.including_headers(output)
    lines = lines_of( output )
    error = lines.index { |line| line.match?( ERROR_LINE ) }
    return [] if error.nil?

    chain = nearest_chain( lines.first( error ) )
    chain = chain.reverse if chain.last.to_s.start_with?( 'In file' )
    return headers( chain.join )
  end

  # The file and line number that a line opens with, or nil
  def self.opening_place(line)
    place = line[LOCATION]
    return nil if place.nil?

    file = place[/\A"([^"]+)"/, 1] || place.sub( LINE_NUMBER, '' )
    return [file, place.sub( file, '' )[/\d+/].to_i]
  end

  # The lines from the first error up to the next message that is no note
  def self.first_report(output)
    error, *rest = lines_of( output ).drop_while { |line| !line.match?( ERROR_LINE ) }
    return [error, *rest.take_while { |line| !line.match?( Regexp.union( ERROR_LINE, WARNING_LINE ) ) }].compact
  end

  def self.clash_lines(report)
    return report.first( 1 ) + report.drop( 1 ).grep( EARLIER )
  end

  def self.lines_of(output)
    return output.to_s.scrub.gsub( COLOR, '' ).lines
  end

  # The last run of chain lines
  def self.nearest_chain(lines)
    return lines.slice_when { |a, b| a.match?( CHAIN_LINE ) != b.match?( CHAIN_LINE ) }.to_a.reverse.find { |run| run.first.match?( CHAIN_LINE ) }.to_a
  end

  # Object files the output names, each once, in order of first mention
  def self.objects(output, extension:)
    return paths( output, Regexp.escape( extension.delete_prefix( '.' ) ) )
  end

  # Tokens are scanned whole, quoted strings first, and each is kept only when it ends in
  # the extension. Testing the ending after the scan keeps the pass linear on long tokens.
  def self.paths(output, extension)
    return [] if output.nil?

    ending = /\.#{extension}\z/i
    tokens = lines_of( output ).join.scan( /"([^"\n]*)"|((?:[A-Za-z]:)?[^#{PATH_STOP}]+)/ ).map { |quoted, bare| quoted || bare }

    return tokens.select { |token| token.match?( ending ) }.uniq
  end
  private_class_method :opening_place, :first_report, :clash_lines, :lines_of, :paths, :nearest_chain
end
