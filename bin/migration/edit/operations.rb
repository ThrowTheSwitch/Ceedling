# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/operation_support'
require 'migration/edit/block_emitter'
require 'migration/edit/removal'
require 'migration/edit/placement'
require 'migration/edit/flow_edits'
require 'migration/edit/mover'

module Migration

  # The edits rules make, each as text edits paired with their effect on the data.
  #
  # Everything that can be done to a token is done to that token alone (renaming a key,
  # rewriting a scalar), and everything that moves an entry moves its original lines,
  # comments included. Only a restructure writes new YAML for existing content, and it
  # keeps the comments it replaces by moving them above the new block.
  #
  # An operation that cannot be made safely raises Unsupported.
  class Operations
    include OperationSupport

    MIGRATED_FROM = '# [migrated from line %<line>d]'

    def initialize(doc)
      @doc = doc
      @emitter = BlockEmitter.new( doc.style )
      @flow = FlowEdits.new( doc, @emitter, ->(parent, value) { rewrite( parent.path, parent.key, value ) } )
      @mover = Mover.new( doc, @emitter )
    end

    def rename_key(path, new_key)
      key_node = renamable!( path, new_key )
      return @flow.rewrite( entry!( path ), new_key, @doc.value( path ) ) if flow_symbol?( entry!( path ), new_key )

      edit = token_edit( key_node, @emitter.key_token( new_key ) )
      return result( [edit], [Effect::Rename.new( path, new_key )], path )
    end

    # A new value for an existing entry. A scalar replacing a scalar, or a collection
    # replacing a one-line flow collection, is a token edit; anything else rewrites the entry.
    def replace_value(path, value)
      entry = entry!( path )
      return flow_value( entry, value ) if flow_in_place?( entry, value )
      return rewrite( path, entry.key, value ) if collection?( value ) || entry.collection? || entry.block_scalar?

      return @flow.rewrite( entry, entry.key, value ) if flow_symbol?( entry, value )

      return scalar_value( entry, value )
    end

    def remove(path)
      entry = entry!( path )
      return @flow.remove( entry ) if Removal.in_flow?( @doc, entry )

      removal = Removal.new( @doc, path )
      return result( [removal.edit], [Effect::Delete.new( removal.path )], removal.path, dropped: removal.comments )
    end

    # A new entry `key: value` under `parent_path`, creating missing parents
    def insert(parent_path, key, value, after: nil)
      path = parent_path + [key]
      raise Unsupported.new( "#{KeyPath.render( path )} already exists" ) if @doc.present?( path )

      placement = Placement.new( @doc, parent_path, after: after )
      return @flow.insert( placement.anchor, key, value ) if placement.anchor&.flow?

      edits = placement.edits( @emitter ) { |indent| @emitter.entry( key, value, indent ) }
      return result( edits, [Effect::Set.new( path, value )], path )
    end

    # The entry at `path` moved, with its comments, to `to_path`
    def move(path, to_path)
      return @mover.move( path, to_path )
    end

    # The entry at `path` replaced by `new_key: value`, written new. Comments inside the old
    # entry are kept above the new one, each marked with the line it came from.
    def rewrite(path, new_key, value)
      entry = entry!( path )
      return @flow.rewrite( entry, new_key, value ) if Removal.in_flow?( @doc, entry )

      whole_lines!( entry )
      relocated = @doc.comments.comments_within( entry.first_line, entry.last_line )
      edit = LinesEdit.new( first_line: entry.first_line, last_line: entry.last_line, lines: rewritten_lines( entry, new_key, value, relocated ) )
      return result( [edit], rewrite_effects( path, new_key, value ), path[0...-1] + [new_key], relocated: relocated )
    end

    private

    def renamable!(path, new_key)
      key_node = entry!( path ).key_node
      raise Unsupported.new( "#{KeyPath.render( path )} is a sequence item, not a key" ) if key_node.nil?

      renamed = path[0...-1] + [new_key]
      raise Unsupported.new( "#{KeyPath.render( renamed )} already exists" ) if @doc.present?( renamed )

      return key_node
    end

    def whole_lines!(entry)
      raise Unsupported.new( "#{entry} does not occupy whole lines of its own" ) unless Removal.whole_lines?( @doc, entry )
    end

    def scalar_value(entry, value)
      edit = token_edit( entry.value_node, @emitter.scalar( value, flow: Removal.in_flow?( @doc, entry ) ), pad: entry.null? )
      return result( [edit], [Effect::Set.new( entry.path, value )], entry.path )
    end

    # A `:symbol` written inside a flow collection, which libyaml rejects
    def flow_symbol?(entry, token)
      return token.is_a?( Symbol ) && Removal.in_flow?( @doc, entry )
    end

    def flow_in_place?(entry, value)
      return entry.flow? && !entry.multiline_flow? && collection?( value ) && @emitter.flowable?( value )
    end

    # A one-line flow collection stays one: `[a, b]` becomes `[a, c]`
    def flow_value(entry, value)
      return result( [token_edit( entry.value_node, @emitter.flow( value ) )], [Effect::Set.new( entry.path, value )], entry.path )
    end

    def collection?(value)
      return value.is_a?( Hash ) || value.is_a?( Array )
    end

    def rewritten_lines(entry, new_key, value, relocated)
      prefix = ' ' * entry.indent
      comments = relocated.map { |line, text| "#{prefix}#{format( MIGRATED_FROM, line: line + 1 )} #{text.sub( /\A#\s?/, '' )}".rstrip }
      return comments + @emitter.item( value, entry.indent ) if entry.sequence_item?

      return comments + @emitter.entry( new_key, value, entry.indent )
    end
  end
end
