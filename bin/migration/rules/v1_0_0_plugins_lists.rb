# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'

module Migration
  module V1_0_0

    module Plugins
      ENABLED = [:plugins, :enabled].freeze

      # The names of the plugins enabled, as strings
      def self.enabled(plan)
        return Array( plan.value( ENABLED ) ).map( &:to_s )
      end
    end

    # Edits to the items of one list, such as :plugins ↳ :enabled or a tool's :arguments.
    #
    # Each item is edited on its own line, so comments beside the others stay where they
    # are. A list written in flow style (`[a, b]`), or one that would be left empty, is
    # written again whole instead: a flow list holds no comments, and an emptied list
    # becomes `[]` rather than vanishing with its key.
    module Lists
      REMOVE = :__remove__

      # Calls the block with each item and its index; it returns nil to keep the item, REMOVE
      # to remove it, or the item's new value. `label` names a changed item's event. Returns
      # the [index, change] pairs.
      def self.edit(plan, path, reason:, label: 'REWRITTEN')
        list = plan.value( path )
        return [] unless list.is_a?( Array )

        changes = list.each_with_index.map { |item, index| [index, yield( item, index )] }.reject { |_index, change| change.nil? }
        return [] if changes.empty?

        RuleKit.where( plan, path, 'Change' ) { apply( plan, path, changes, reason: reason, label: label ) }
        return changes
      end

      def self.apply(plan, path, changes, reason:, label:)
        edited = edited_list( plan.value( path ), changes )
        return plan.rewrite( path, edited, reason: reason ) if edited.empty? || plan.entry( path )&.flow?

        changes.each do |index, change|
          next plan.remove( path + [index], reason: reason ) if change == REMOVE

          plan.rewrite( path + [index], change, reason: reason, label: label )
        end
      end

      def self.edited_list(list, changes)
        by_index = changes.to_h
        edited = list.each_with_index.map { |item, index| by_index.fetch( index, item ) }
        return edited.reject { |item| item == REMOVE }
      end

      private_class_method :apply, :edited_list
    end

    # New entries at several key paths, written as one block under each missing section.
    # Two separate additions that each create the same missing section would write it twice.
    module Additions

      # `additions` maps key paths to values
      def self.add(plan, additions, reason:)
        additions.group_by { |path, _value| head( plan, path ) }.each do |head, group|
          tree = group.reduce( nil ) { |merged, (path, value)| merge( merged, nest( path[head.length..], value ) ) }
          plan.add( head, tree, reason: reason )
        end
      end

      # The path down to the first key that is not there yet
      def self.head(plan, path)
        depth = (1..path.length).find { |length| !plan.present?( path[0...length] ) } || path.length
        return path[0...depth]
      end

      def self.nest(keys, value)
        return keys.reverse.reduce( value ) { |inner, key| { key => inner } }
      end

      def self.merge(left, right)
        return right if left.nil?

        return left.merge( right ) { |_key, old, new| old.is_a?( Hash ) && new.is_a?( Hash ) ? merge( old, new ) : new }
      end

      private_class_method :head, :nest, :merge
    end
  end
end
