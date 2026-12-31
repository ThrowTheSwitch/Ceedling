# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/document/key_path'
require 'migration/document/psych_compat'

module Migration

  # One mapping entry (`key: value`) or sequence item (`- value`) in a configuration, with
  # where it sits in the text. Lines and columns are 0-based here, as Psych reports them.
  # Logging converts to 1-based.
  #
  # `first_line` is the line of the key or the sequence dash. `last_line` / `end_column`
  # mark where the entry's content ends, which is not where Psych says a block collection
  # or block scalar ends: Psych ends those at the next token, past any blank lines and
  # comments that follow.
  class Entry
    attr_reader :path, :key_node, :value_node, :first_line, :last_line, :end_column, :indent

    def initialize(path:, key_node:, value_node:, first_line:, indent:, content_end:)
      @path = path.freeze
      @key_node = key_node
      @value_node = value_node
      @first_line = first_line
      @indent = indent
      @last_line, @end_column = content_end
      freeze
    end

    # The key (Symbol / String) of a mapping entry, or the index of a sequence item
    def key
      return @path.last
    end

    def parent_path
      return @path[0...-1]
    end

    def sequence_item?
      return @key_node.nil?
    end

    def kind
      case @value_node
      when Psych::Nodes::Mapping  then :mapping
      when Psych::Nodes::Sequence then :sequence
      when Psych::Nodes::Alias    then :alias
      else null? ? :null : :scalar
      end
    end

    def null?
      return @value_node.is_a?( Psych::Nodes::Scalar ) && @value_node.plain && ['', '~', 'null', 'Null', 'NULL'].include?( @value_node.value )
    end

    def collection?
      return [:mapping, :sequence].include?( kind )
    end

    def flow?
      return PsychCompat.flow?( @value_node )
    end

    # A flow collection written across several lines cannot be edited token by token
    # without risking its layout, so it is regenerated as block style instead
    def multiline_flow?
      return flow? && @value_node.start_line != @value_node.end_line
    end

    def block_scalar?
      return PsychCompat.block_scalar?( @value_node )
    end

    def anchor
      return @value_node.respond_to?( :anchor ) ? @value_node.anchor : nil
    end

    def lines
      return (@first_line..@last_line)
    end

    def single_line?
      return @first_line == @last_line
    end

    def to_s
      return KeyPath.render( @path )
    end
  end
end
