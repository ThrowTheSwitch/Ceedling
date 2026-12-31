# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/operation_support'
require 'migration/edit/removal'
require 'migration/edit/placement'
require 'migration/edit/reindent'

module Migration

  # Moves an entry, its original lines and the comments directly above it, to a new key
  # path: out of its old place and, re-indented, into the new one. Parents missing at the
  # destination are created. A comment that leaves with the entry's emptied parent is
  # reported as dropped.
  class Mover
    include OperationSupport

    def initialize(doc, emitter)
      @doc = doc
      @emitter = emitter
    end

    def move(path, to_path)
      entry = movable!( path, to_path )
      removal = Removal.new( @doc, path, keep: to_path[0...-1] )
      first = moved_first_line( entry )
      edits = [removal.edit] + insertion( entry, first, to_path )
      dropped = removal.comments.reject { |line, _text| line.between?( first, entry.last_line ) }
      return result( edits, effects( removal, path, to_path ), to_path, dropped: dropped )
    end

    def effects(removal, path, to_path)
      return [Effect::Delete.new( removal.path ), Effect::Set.new( to_path, @doc.value( path ) )]
    end

    private

    def movable!(path, to_path)
      entry = entry!( path )
      raise Unsupported.new( "#{KeyPath.render( to_path )} already exists" ) if @doc.present?( to_path )
      raise Unsupported.new( "#{entry} cannot be moved line by line" ) if entry.sequence_item? || !Removal.whole_lines?( @doc, entry )
      raise Unsupported.new( "#{entry} cannot be moved inside itself" ) if to_path[0...path.length] == path

      return unaliased!( entry )
    end

    # An alias moved above its anchor, or an anchor moved below an alias, no longer loads
    def unaliased!(entry)
      raise Unsupported.new( "#{entry} holds an anchor or alias that moving could separate" ) if @doc.index.aliasing?( entry.first_line, entry.last_line )

      return entry
    end

    def insertion(entry, first, to_path)
      lines = renamed_key_lines( entry, first, to_path.last )
      placement = destination( entry, to_path )
      return placement.edits( @emitter ) { |indent| Reindent.shift( lines, indent - entry.indent ) }
    end

    def destination(entry, to_path)
      placement = Placement.new( @doc, to_path[0...-1] )
      raise Unsupported.new( "#{placement.anchor} is a flow collection that lines cannot be moved into" ) if placement.anchor&.flow?

      # A block scalar ending the moved lines changes value moving to or from the file's end
      Removal.bare_ending!( @doc, entry.last_line ) if [entry.last_line + 1, placement.line].include?( @doc.lines.length )
      return placement
    end

    # Comments directly above a moved entry travel with it
    def moved_first_line(entry)
      return @doc.comments.leading_lines( entry.first_line, entry.indent ).first || entry.first_line
    end

    def renamed_key_lines(entry, first, new_key)
      lines = @doc.lines[first..entry.last_line].map( &:dup )
      return lines if new_key == entry.key

      key_node = entry.key_node
      lines[entry.first_line - first][key_node.start_column...key_node.end_column] = @emitter.key_token( new_key )
      return lines
    end
  end
end
