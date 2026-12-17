# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/edit/operation_support'

module Migration

  # Edits inside a flow collection (`[a, b]`, `{a: 1}`). A flow collection is rewritten
  # whole on its one line, since it holds no comments to keep. One written across several
  # lines, or one that would come to hold a `:symbol` (which libyaml rejects in flow style),
  # is regenerated in block style instead; `block_rewrite` makes that rewrite.
  class FlowEdits
    include OperationSupport

    def initialize(doc, emitter, block_rewrite)
      @doc = doc
      @emitter = emitter
      @block_rewrite = block_rewrite
    end

    def remove(entry)
      effects = [Effect::Delete.new( entry.path )]
      return collection( entry.parent_path, effects, entry.path )
    end

    def insert(parent, key, value)
      path = parent.path + [key]
      return collection( parent.path, [Effect::Set.new( path, value )], path )
    end

    def rewrite(entry, new_key, value)
      effects = rewrite_effects( entry.path, new_key, value )
      return collection( entry.parent_path, effects, entry.parent_path + [new_key] )
    end

    private

    # The whole flow collection at `parent_path` written again with `effects` applied
    def collection(parent_path, effects, path)
      parent = @doc.entry( parent_path )
      value = Effect.apply( { root: @doc.value( parent_path ) }, effects.map { |effect| rebased( effect, parent_path ) } )[:root]
      return result( [token_edit( parent.value_node, @emitter.flow( value ) )], effects, path ) if one_line?( parent, value )

      return @block_rewrite.call( parent, value ).tap { |res| res.path = path }
    end

    def one_line?(parent, value)
      return !parent.multiline_flow? && @emitter.flowable?( value )
    end

    def rebased(effect, parent_path)
      return effect.class.new( [:root] + effect.path[parent_path.length..], *effect.to_a[1..] )
    end
  end
end
