# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'contract/contract'
require 'contract/normalizer'

module Contract

  # One `#include` in a row's file, as the row wrote it.
  #
  # `key` names the directive in reports: the includer, then the spelling in its quotes
  # or angle brackets, or the Partials macro and its arguments as written.
  Directive = Struct.new( :includer, :spelling, :angle, :macro, :args, keyword_init: true ) do
    def partial?
      return !macro.nil?
    end

    # Unity, CMock, CException and Ceedling's own headers, which every build supplies
    def framework?
      return !partial? && Directives::FRAMEWORK.include?( File.basename( spelling ) )
    end

    # The Partial's module directory as written, nil for a macro without one
    def partial_dir
      return macro.end_with?( '_AT' ) ? args[0] : nil
    end

    def partial_module
      return macro.end_with?( '_AT' ) ? args[1] : args[0]
    end

    def key
      return "#{includer} #{macro}(#{args.join( ', ' )})" if partial?
      return "#{includer} <#{spelling}>" if angle

      return "#{includer} \"#{spelling}\""
    end
  end

  # Finds the `#include` directives in a row's C files by their text
  module Directives

    FRAMEWORK = %w[unity.h unity_internals.h cmock.h CException.h ceedling.h].freeze

    C_FILE  = /\.(c|h|hpp|hh|hxx|cpp|cc)\z/.freeze
    INCLUDE = /\A\s*#\s*include\s*(?:"([^"]+)"|<([^>]+)>|((?:TEST|MOCK)_PARTIAL_\w+)\s*\(([^)]*)\))/.freeze

    CONDITIONAL = /\A\s*#\s*(if|ifdef|ifndef|elif|elifdef|elifndef|else|endif)\b/.freeze
    IF_ZERO     = /\A\s*#\s*if\s+0\s*\z/.freeze

    # The text before an `#include <…>` header name, which may hold `//` or `/*` as plain text
    BEFORE_ANGLE_NAME = /\A\s*#\s*include\s*\z/.freeze

    # Every directive in `tree`, a Hash of path to text, in file and line order, without
    # the framework headers
    def self.scan(tree)
      found = tree.keys.sort.flat_map { |path| C_FILE.match?( path ) ? in_file( path, tree[path] ) : [] }
      return found.reject( &:framework? )
    end

    INCLUDE_PATH = /\bTEST_INCLUDE_PATH\s*\(\s*"((?:[^"\\]|\\.)*)"\s*\)/.freeze

    # The directories each test file names with TEST_INCLUDE_PATH(), as a Hash of path to
    # directories in the order the file writes them. Only live code counts, as for an
    # `#include`. A backslash separates as a slash does, and a trailing slash drops, as a
    # project file's paths do.
    def self.include_paths(tree)
      found = tree.select { |path, _| C_FILE.match?( path ) }.transform_values do |text|
        live_lines( text ).join( "\n" ).scan( INCLUDE_PATH ).map do |(literal)|
          Normalizer.unescape_c( literal ).tr( '\\', '/' ).chomp( '/' )
        end
      end
      return found.reject { |_, dirs| dirs.empty? }
    end

    def self.in_file(path, text)
      return live_lines( text ).filter_map do |line|
        match = INCLUDE.match( line )
        next if match.nil?

        if match[3]
          args = match[4].split( ',' ).map( &:strip )
          Directive.new( includer: path, macro: match[3], args: args )
        else
          Directive.new( includer: path, spelling: match[1] || match[2], angle: !match[2].nil? )
        end
      end
    end

    # Each line as the preprocessor reads its directives: a backslash at a line's end joins
    # it to the next, comments become a space, a block comment may span lines, and the
    # lines of an `#if 0` block are dropped up to its `#else`, `#elif` or `#endif`, or
    # C23's `#elifdef` or `#elifndef`. Every other conditional keeps all its branches,
    # since which one a build takes is not known here.
    def self.live_lines(text)
      in_comment = false
      dead = 0

      return text.gsub( /\\\r?\n/, '' ).each_line.filter_map do |line|
        code, in_comment = uncommented( line, in_comment )
        directive = code[CONDITIONAL, 1]

        if dead.positive?
          case directive
          when 'if', 'ifdef', 'ifndef' then dead += 1
          when 'endif'                 then dead -= 1
          when 'else', 'elif', 'elifdef', 'elifndef' then dead = 0 if dead == 1
          end
          next
        end

        if IF_ZERO.match?( code )
          dead = 1
          next
        end

        code
      end
    end

    # The line with its comments replaced by a space, and whether a block comment is
    # still open at its end. Quoted text, up to a quote no backslash escapes, and an
    # angle header name are kept as written.
    def self.uncommented(line, in_comment)
      code  = +''
      index = 0
      quote = nil

      while index < line.length
        if in_comment
          close = line.index( '*/', index )
          return [code, true] if close.nil?

          code << ' '
          index = close + 2
          in_comment = false
          next
        end

        char = line[index]
        if quote
          if char == '\\'
            code << line[index, 2]
            index += 2
            next
          end

          code << char
          quote = nil if char == quote
          index += 1
        elsif char == '<' && BEFORE_ANGLE_NAME.match?( code )
          close = line.index( '>', index ) || (line.length - 1)
          code << line[index..close]
          index = close + 1
        elsif char == '"' || char == "'"
          quote = char
          code << char
          index += 1
        elsif line[index, 2] == '/*'
          in_comment = true
          index += 2
        elsif line[index, 2] == '//'
          break
        else
          code << char
          index += 1
        end
      end

      return [code.chomp, in_comment]
    end

  end

end
