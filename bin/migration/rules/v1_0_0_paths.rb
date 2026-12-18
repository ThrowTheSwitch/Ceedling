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

    # :paths. 0.31 test builds also searched :source directories for headers; test builds
    # since 1.0.0 search only :include (with :test and :support).
    module Paths
      SOURCE = [:paths, :source].freeze
      INCLUDE = [:paths, :include].freeze

      # Offers to copy :source entries into :include so test builds find the same headers
      class PA1 < Rule
        ID = 'PA1'
        INDIRECT = 'it arrives through an alias or merge and has no text of its own'

        def apply(plan)
          missing = missing_entries( plan )
          return if missing.empty?
          return plan.unmigrated( INCLUDE, 'Addition to :paths ↳ :include not made', reason: INDIRECT ) if plan.indirect?( INCLUDE )

          plan.decide( question( plan, missing ) ) do |copy|
            next left( plan ) unless copy

            copied( plan, missing )
          end
        end

        private

        # :source entries test builds no longer search, or none when :include is not a list
        def missing_entries(plan)
          source = plan.value( SOURCE )
          include = plan.value( INCLUDE, [] )
          return [] unless source.is_a?( Array ) && include.is_a?( Array )

          return source.map( &:to_s ) - include.map( &:to_s )
        end

        def question(plan, missing)
          return Interview::Confirm.new(
            id: 'paths.include', title: 'Search :source directories for headers (:paths ↳ :include)?',
            context: [plan.locate( SOURCE ),
                      '0.31 test builds found headers in :source directories. Test builds now search only ' \
                      ':include, :test and :support. Copying these entries keeps headers found:',
                      *missing.map { |entry| "  #{entry}" }],
            default: true, safe_default: false )
        end

        def copied(plan, missing)
          reason = 'test builds no longer search :source directories for headers'
          return plan.add( INCLUDE, missing, reason: reason, after: SOURCE.last ) unless plan.present?( INCLUDE )

          plan.rewrite( INCLUDE, plan.value( INCLUDE ) + missing, reason: reason )
        end

        def left(plan)
          plan.notice( SOURCE, 'Headers in :paths ↳ :source are not found by test builds',
                       reason: '0.31 test builds searched :source for headers; now only :include, :test and :support',
                       action: 'Add directories holding headers that tests include to :paths ↳ :include.' )
        end
      end

      # The Bullseye plugin's include list in :paths is gone
      class PA4 < Rule
        ID = 'PA4'
        PATH = [:paths, :bullseye_toolchain_include].freeze

        def apply(plan)
          RuleKit.where( plan, PATH, 'Removal' ) do
            action = Array( plan.value( PATH ) ).empty? ? nil : 'If tests need these headers, add them to :paths ↳ :test_toolchain_include.'
            plan.remove( PATH, reason: 'the Bullseye plugin no longer reads it', action: action )
          end
        end
      end

      RULES = [PA1, PA4].freeze
    end
  end
end
