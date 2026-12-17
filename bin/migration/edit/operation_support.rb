# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/edit'
require 'migration/edit/effects'
require 'migration/edit/change_set'
require 'migration/edit/removal'
require 'migration/document/key_path'

module Migration

  # A change ready to submit, plus what it did to comments: those it took out of the file
  # and those it moved above a regenerated block, each as [0-based line, comment] pairs.
  # `path` is where the change took effect, which differs from the path asked for when a
  # removal took an emptied section with it.
  OperationResult = Struct.new( :change, :path, :dropped, :relocated, keyword_init: true )

  # Helpers shared by the classes that build operations. Each expects `@doc` (a
  # ConfigDocument) and `@emitter` (a BlockEmitter).
  module OperationSupport
    private

    def entry!(path)
      entry = @doc.entry( path )
      raise Unsupported.new( "#{KeyPath.render( path )} has no text of its own (it arrives through an alias or merge)" ) if entry.nil?

      return entry
    end

    def result(edits, effects, path, dropped: [], relocated: [])
      return OperationResult.new( change: Change.new( edits: edits, effects: effects ), path: path, dropped: dropped, relocated: relocated )
    end

    # A null value written as nothing at all needs a space before its new token
    def token_edit(node, text, pad: false)
      text = " #{text}" if pad && needs_space?( node )
      return TextEdit.new( first_line: node.start_line, first_column: node.start_column,
                           last_line: node.end_line, last_column: node.end_column, text: text )
    end

    def needs_space?(node)
      return false unless node.start_line == node.end_line && node.start_column == node.end_column

      return !@doc.lines[node.start_line][node.start_column - 1].to_s.match?( /\s/ )
    end

    def rewrite_effects(path, new_key, value)
      return [Effect::Set.new( path, value )] if path.last == new_key

      return [Effect::Delete.new( path ), Effect::Set.new( path[0...-1] + [new_key], value )]
    end
  end
end
