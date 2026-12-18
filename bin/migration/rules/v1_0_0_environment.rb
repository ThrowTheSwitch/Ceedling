# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0

    # :environment, a list of single-pair hashes: a variable name and a string or list
    module Environment
      ENVIRONMENT = [:environment].freeze

      # [index, name, value] for each single-pair entry with text of its own
      def self.entries(plan)
        list = plan.value( ENVIRONMENT )
        return [] unless list.is_a?( Array ) && plan.present?( ENVIRONMENT )

        return list.each_with_index.filter_map do |entry, index|
          next unless entry.is_a?( Hash ) && entry.length == 1 && plan.present?( [:environment, index] )

          [index, *entry.first]
        end
      end

      # 0.31 joined a list with nothing between items, except :path, joined with the path
      # separator. Lists now join with spaces.
      class E1 < Rule
        ID = 'E1'

        def apply(plan)
          lists = Environment.entries( plan ).select { |_index, name, value| joined?( name, value ) }
          return if lists.empty?

          plan.decide( question( plan, lists ) ) do |join|
            lists.each { |index, name, value| join ? joined( plan, index, name, value ) : left( plan, index, name ) }
          end
        end

        private

        def joined?(name, value)
          return value.is_a?( Array ) && value.length > 1 && value.all?( String ) && !name.to_s.casecmp?( 'path' )
        end

        def question(plan, lists)
          return Interview::Confirm.new(
            id: 'environment.join', title: 'Join :environment lists as 0.31 did?',
            context: [*lists.map { |index, name, _value| plan.locate( [:environment, index, name] ) },
                      '0.31 joined these lists with nothing between items. Ceedling now joins them with ' \
                      'spaces. Joining them here into one string keeps each value as it was.'],
            default: true, safe_default: false )
        end

        # The whole list item is rewritten, since its key shares a line with the item's dash
        def joined(plan, index, name, value)
          plan.rewrite( [:environment, index], { name => value.join }, reason: 'lists join with spaces now; this is the value 0.31 set' )
        end

        def left(plan, index, name)
          plan.notice( [:environment, index, name], "#{KeyPath.render( [:environment, index, name] )} now joins with spaces",
                       reason: '0.31 joined list items with nothing between them',
                       action: "Check that #{name.to_s.upcase} still gets the value tools need." )
        end
      end

      # Names that differ only in case set one variable
      E2 = RuleKit.rule( 'E2' ) do |plan|
        Environment.entries( plan ).group_by { |_index, name, _value| name.to_s.upcase }.each_value do |same|
          next if same.length < 2

          plan.warning( [:environment, same.last.first], "#{same.last[1].to_s.upcase} is set #{same.length} times", reason: 'Ceedling rejects repeated names',
                        action: "Keep one :environment entry for #{same.last[1].to_s.upcase}; 0.31 used the last." )
        end
      end

      # The rake_columns entry 0.31 projects copied from its defaults
      E3 = RuleKit.rule( 'E3' ) do |plan|
        copies = Environment.entries( plan ).select { |_index, name, value| name == :rake_columns && value.to_s == '120' }
        reason = 'a copy of a 0.31 default Ceedling no longer uses'
        # Removing every entry one by one would leave an empty value, not an empty list
        next plan.remove( ENVIRONMENT, reason: reason ) if !copies.empty? && copies.length == plan.value( ENVIRONMENT ).length

        copies.each { |index, _name, _value| plan.remove( [:environment, index], reason: reason ) }
      end

      RULES = [E1, E2, E3].freeze
    end
  end
end
