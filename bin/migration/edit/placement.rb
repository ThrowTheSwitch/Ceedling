# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/edit'
require 'migration/edit/removal'

module Migration

  # Where a new entry goes, for a key path that may not exist yet.
  #
  # The new entry goes at the end of the deepest existing ancestor of its path, indented
  # like that ancestor's other children. Any missing levels in between are written as new
  # keys above it, so a move into a section the file does not have yet creates the section.
  # A new top-level section is set off from what precedes it by a blank line, as Ceedling's
  # templates write sections.
  class Placement
    attr_reader :anchor, :missing

    def initialize(doc, parent_path, after: nil)
      @doc = doc
      depth = (0..parent_path.length).reverse_each.find { |i| i.zero? || doc.present?( parent_path[0...i] ) }
      @anchor = doc.entry( parent_path[0...depth] )
      @missing = parent_path[depth..]
      @after = after.nil? ? nil : doc.entry( parent_path + [after] )
      check_anchor!
    end

    # Column for the first key written: the first missing level, or the entry itself
    def indent
      return 0 if @anchor.nil?

      first_child = @doc.children( @anchor.path ).first
      return first_child.nil? ? @anchor.indent + @doc.style.indent_width : first_child.indent
    end

    # The edits that place `lines_for` (a block taking an indent and returning lines). The
    # block receives the indent for the entry itself, below any missing levels written here.
    def edits(emitter, &lines_for)
      lines = nested( emitter, indent, @missing, &lines_for )
      Removal.bare_ending!( @doc, line - 1 ) if line == @doc.lines.length
      return [LinesEdit.new( first_line: line, last_line: line - 1, lines: spacing + lines )] + null_value_edits
    end

    # The line the new lines are inserted before
    def line
      return @after.last_line + 1 unless @after.nil?
      return @anchor.last_line + 1 unless @anchor.nil?

      last = @doc.children( [] ).last
      return last.nil? ? @doc.lines.length : last.last_line + 1
    end

    private

    def check_anchor!
      return if @anchor.nil?
      raise Unsupported.new( "#{@anchor} is anchored text an alias repeats; adding to it would change the alias too" ) if aliased?
      return if @anchor.kind == :null
      return if @anchor.kind == :mapping && (!@anchor.flow? || @missing.empty?)

      raise Unsupported.new( "#{@anchor} is not a block mapping that new entries can be added to" )
    end

    # The anchor lies inside an anchored node that an alias refers to
    def aliased?
      return @doc.index.protected_spans.any? { |first, last| first <= @anchor.first_line && @anchor.last_line <= last }
    end

    def nested(emitter, column, missing, &lines_for)
      return yield( column ) if missing.empty?

      return ["#{' ' * column}#{emitter.key_token( missing.first )}:"] + nested( emitter, column + @doc.style.indent_width, missing[1..], &lines_for )
    end

    # A new top-level section after existing content gets a blank line before it
    def spacing
      return [] unless @anchor.nil? && line.positive?

      return @doc.lines[line - 1].strip.empty? ? [] : ['']
    end

    # `:key: ~` or `:key: null` must lose its explicit null to take children
    def null_value_edits
      return [] if @anchor.nil? || @anchor.kind != :null

      node = @anchor.value_node
      return [] if node.start_line == node.end_line && node.start_column == node.end_column

      column = spaced_start( node.start_line, node.start_column )
      return [TextEdit.new( first_line: node.start_line, first_column: column, last_line: node.end_line, last_column: node.end_column, text: '' )]
    end

    # `column` moved back over the spaces before it
    def spaced_start(line, column)
      text = @doc.lines[line]
      column -= 1 while column.positive? && text[column - 1] == ' '
      return column
    end
  end
end
