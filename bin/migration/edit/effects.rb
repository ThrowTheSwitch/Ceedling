# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # What a change does to the configuration's data, stated separately from what it does to
  # the text. Verification applies these to the data loaded before a change and compares
  # the result with the data loaded after it, so a text edit that lands in the wrong place
  # is caught instead of written.
  module Effect
    Set    = Struct.new( :path, :value )
    Delete = Struct.new( :path )
    Rename = Struct.new( :path, :key )

    # A deep copy of `data` with `effects` applied in order
    def self.apply(data, effects)
      result = deep_copy( data )
      effects.each { |effect| apply_one( result, effect ) }
      return result
    end

    def self.deep_copy(value)
      case value
      when Hash  then value.to_h { |key, item| [key, deep_copy( item )] }
      when Array then value.map { |item| deep_copy( item ) }
      else value
      end
    end

    def self.apply_one(data, effect)
      parent = container( data, effect.path[0...-1], create: effect.is_a?( Set ) )
      key = effect.path.last
      case effect
      when Set    then parent[key] = deep_copy( effect.value )
      when Delete then delete( parent, key )
      when Rename then rename( parent, key, effect.key )
      end
    end

    # The Hash or Array at `path`, creating missing Hashes along the way when asked to
    def self.container(data, path, create:)
      return path.reduce( data ) do |node, part|
        node[part] = {} if create && node.is_a?( Hash ) && !node[part].is_a?( Hash ) && !node[part].is_a?( Array )
        node[part]
      end
    end

    def self.delete(parent, key)
      return parent.delete_at( key ) if parent.is_a?( Array )

      parent.delete( key )
    end

    # Keeps the renamed key in its place among its siblings
    def self.rename(parent, old_key, new_key)
      renamed = parent.to_a.map { |key, value| [key == old_key ? new_key : key, value] }
      parent.clear
      renamed.each { |key, value| parent[key] = value }
    end

    private_class_method :apply_one, :container, :delete, :rename
  end
end
