# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'psych'
require 'migration/errors'

module Migration

  # The one place the migration touches Psych's node API, so Psych differences across the
  # Rubies Ceedling supports (Psych 3.x on Ruby 3.0, Psych 4 and 5 after) stay in one file.
  # Loading YAML into data is not here: that goes through Ceedling's YamlWrapper, which
  # already handles safe_load's change of calling convention at Psych 4.
  #
  # What differs, and how it is handled:
  #  - parse_stream took `filename` positionally before Psych 3.1 and as a keyword since.
  #    Every Psych on a supported Ruby takes the keyword, which `parse` checks for anyway so
  #    an unexpected installation fails with a clear message instead of an ArgumentError.
  #  - Node start/end marks arrived in Psych 3.1. Without them nothing here can work.
  #  - Psych::SyntaxError always reports a 1-based line and column, but its message text
  #    differs between versions, so only the numbers and the problem are ever shown.
  module PsychCompat

    def self.parse(text, filename)
      ensure_marks!
      return Psych.parse_stream( text, filename: filename )
    rescue Psych::SyntaxError => e
      raise ParseError.new( syntax_message( e ), line: e.line, column: e.column )
    end

    def self.syntax_message(error)
      problem = error.problem.to_s.strip
      problem = 'malformed YAML' if problem.empty?
      context = error.context.to_s.strip
      return context.empty? ? "YAML syntax error: #{problem}" : "YAML syntax error: #{problem} #{context}"
    end

    def self.marks?
      return Psych::Nodes::Node.method_defined?( :start_line )
    end

    def self.ensure_marks!
      return if marks?

      raise Error.new( "The installed Psych YAML library (#{Psych::VERSION}) does not report node positions, which migration needs. Psych 3.1 or later is required." )
    end

    # Psych reports a mapping's or sequence's style as an Integer constant whose namespace
    # differs by node class
    def self.flow?(node)
      case node
      when Psych::Nodes::Mapping  then node.style == Psych::Nodes::Mapping::FLOW
      when Psych::Nodes::Sequence then node.style == Psych::Nodes::Sequence::FLOW
      else false
      end
    end

    def self.block_scalar?(node)
      return node.is_a?( Psych::Nodes::Scalar ) && [Psych::Nodes::Scalar::LITERAL, Psych::Nodes::Scalar::FOLDED].include?( node.style )
    end

    private_class_method :syntax_message, :ensure_marks!
  end
end
