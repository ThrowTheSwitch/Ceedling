# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'migration/rules/rule_kit'
require 'migration/document/key_path'

module Migration
  module V1_2_0

    # Queries the rules of the later steps (1.1.0 onward) share: which plugins a project
    # enables, whether a setting is absent altogether, and the strings below a section
    module Support

      # Whether :plugins ↳ :enabled names `name`
      def self.plugin?(plan, name)
        return Array( plan.value( [:plugins, :enabled], [] ) ).map( &:to_s ).include?( name )
      end

      # Neither written in the file nor arriving through an alias or merge
      def self.absent?(plan, path)
        return !plan.present?( path ) && !plan.indirect?( path )
      end

      # Each string at or below `path` in the configuration, as [path, string], in file order
      def self.strings(plan, path)
        return walk( plan.value( path ), path )
      end

      def self.walk(value, path)
        return [[path, value]] if value.is_a?( String )
        return value.flat_map { |key, child| walk( child, path + [key] ) } if value.is_a?( Hash )
        return value.each_with_index.flat_map { |child, index| walk( child, path + [index] ) } if value.is_a?( Array )

        return []
      end
      private_class_method :walk

      # Whether test preprocessing is on: chosen outright, or forced by Partials
      def self.test_preprocessing?(plan)
        return true if plan.value( [:project, :use_partials] ) == true

        return [:all, :tests, :mocks].include?( plan.value( [:project, :use_test_preprocessor], :none ) )
      end

      # Removes each of `keys` under `parent`. When they are all its entries, the parent goes
      # instead, since a block emptied entry by entry would be left reading as null.
      def self.remove_keys(plan, parent, keys, reason:)
        return plan.remove( parent, reason: reason ) if keys.sort == plan.keys( parent ).sort

        keys.each { |key| plan.remove( parent + [key], reason: reason ) }
      end

      # A PIN: asks whether to keep an earlier release's default by writing it out at `path`.
      # Not pinning is both the default and the safe default, and is noted with `change`,
      # what the new default does differently.
      def self.pin(plan, path, old_value, question:, change:)
        plan.decide( question ) do |pin|
          next plan.add( path, old_value, reason: 'keeps the default of earlier releases' ) if pin

          plan.notice( path, "#{KeyPath.render( path )} takes its new default", reason: change )
        end
      end
    end
  end
end
