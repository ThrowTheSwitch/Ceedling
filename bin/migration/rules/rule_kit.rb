# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule'
require 'migration/document/key_path'

module Migration

  # Builders for the many rules that are one plain change to one key: remove it, rename it,
  # move it, or map its old values to new ones. Each built rule reports a key that arrives
  # only through an alias or merge as unmigrated, since that key has no text to change.
  module RuleKit

    def self.rule(id, &apply)
      klass = Class.new( Rule )
      klass.const_set( :ID, id )
      klass.define_method( :apply, &apply )
      return klass
    end

    def self.remove(id, path, reason:, action: nil)
      return rule( id ) do |plan|
        RuleKit.where( plan, path, 'Removal' ) { plan.remove( path, reason: reason, action: action ) }
      end
    end

    def self.rename_key(id, path, new_key, reason: nil)
      return rule( id ) do |plan|
        RuleKit.where( plan, path, 'Rename' ) do
          next plan.rename_key( path, new_key, reason: reason ) unless plan.present?( path[0...-1] + [new_key] )

          plan.unmigrated( path, "#{KeyPath.render( path )} and #{KeyPath.render( path[0...-1] + [new_key] )} both present",
                           action: "Merge #{KeyPath.render( path )} into #{KeyPath.render( path[0...-1] + [new_key] )} by hand, then remove it." )
        end
      end
    end

    def self.move(id, path, to_path, reason: nil)
      return rule( id ) do |plan|
        RuleKit.where( plan, path, 'Move' ) do
          next plan.move( path, to_path, reason: reason ) unless plan.present?( to_path )

          plan.unmigrated( path, "#{KeyPath.render( path )} and #{KeyPath.render( to_path )} both present",
                           action: "Keep one of #{KeyPath.render( path )} and #{KeyPath.render( to_path )}, under #{KeyPath.render( to_path )}." )
        end
      end
    end

    # Rewrites old values found in `mapping` (old => new); other values are left alone
    def self.map_value(id, path, mapping, reason: nil)
      return rule( id ) do |plan|
        RuleKit.where( plan, path, 'Value change' ) do
          plan.rewrite( path, mapping[plan.value( path )], reason: reason ) if mapping.key?( plan.value( path ) )
        end
      end
    end

    # Yields when `path` has text of its own. A key present only through an alias or merge
    # is reported unmigrated instead.
    def self.where(plan, path, what)
      return yield if plan.present?( path )
      return nil unless plan.indirect?( path )

      return plan.unmigrated( path, "#{what} of #{KeyPath.render( path )} not made", reason: 'it arrives through an alias or merge and has no text of its own' )
    end
  end
end
