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
      removal = Removal.new( @doc, path )
      first = moved_first_line( entry )
      effects = [Effect::Delete.new( removal.path ), Effect::Set.new( to_path, @doc.value( path ) )]
      edits = [removal.edit] + insertion( entry, first, to_path )
      dropped = removal.comments.reject { |line, _text| line.between?( first, entry.last_line ) }
      return result( edits, effects, to_path, dropped: dropped )
    end

    private

    def movable!(path, to_path)
      entry = entry!( path )
      raise Unsupported.new( "#{KeyPath.render( to_path )} already exists" ) if @doc.present?( to_path )
      raise Unsupported.new( "#{entry} cannot be moved line by line" ) if entry.sequence_item? || !Removal.whole_lines?( @doc, entry )

      return entry
    end

    def insertion(entry, first, to_path)
      lines = renamed_key_lines( entry, first, to_path.last )
      return Placement.new( @doc, to_path[0...-1] ).edits( @emitter ) { |indent| Reindent.shift( lines, indent - entry.indent ) }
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
