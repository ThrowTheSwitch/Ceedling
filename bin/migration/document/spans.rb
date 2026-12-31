# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/document/psych_compat'

module Migration

  # Where a node's text really is. Psych ends a block collection or block scalar at the
  # next token, which can be lines later, past blank lines and comments that belong to
  # whatever follows. Edits need the end of the content itself.
  module Spans

    # [line, column] just past a node's content
    def self.content_end(node, lines)
      return block_scalar_end( node, lines ) if PsychCompat.block_scalar?( node )
      return content_end( node.children.last, lines ) if block_collection?( node ) && !node.children.empty?

      return [node.end_line, node.end_column]
    end

    def self.block_collection?(node)
      return (node.is_a?( Psych::Nodes::Mapping ) || node.is_a?( Psych::Nodes::Sequence )) && !PsychCompat.flow?( node )
    end

    # A block scalar's content ends on its last non-blank line before Psych's end mark.
    # With no content lines at all, it ends at its own `|` or `>` header.
    def self.block_scalar_end(node, lines)
      last = last_content_line( node, lines )
      return [last, lines[last].length] unless last.nil?

      header = lines[node.start_line][node.start_column..].to_s[/\A\S*/]
      return [node.start_line, node.start_column + header.length]
    end

    def self.last_content_line(node, lines)
      limit = node.end_column.zero? ? node.end_line - 1 : node.end_line
      return limit.downto( node.start_line + 1 ).find { |line| !lines.fetch( line, '' ).strip.empty? }
    end

    # [line, column] of a block sequence item's dash, which can sit on an earlier line than
    # the item itself (`-` alone, the item below). Flow sequence items have no dash.
    def self.dash_position(item, sequence, lines)
      return [item.start_line, item.start_column] if PsychCompat.flow?( sequence )

      line = item.start_line
      before = lines[line][0...item.start_column]
      until before.rstrip.end_with?( '-' ) || line.zero?
        line -= 1
        before = lines[line].to_s
      end
      return [line, before.rindex( '-' ) || item.start_column]
    end

    private_class_method :block_collection?, :block_scalar_end, :last_content_line
  end
end
