# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'migration/rules/rule_kit'
require 'migration/rules/v1_2_0_support'
require 'migration/document/key_path'

module Migration
  module V1_2_0

    # Settings 1.2.0 began checking more strictly, which need a person's attention rather
    # than an edit
    module Checks

      # A dependency's :environment entries must be NAME=value, NAME+=value, or NAME-=value.
      # Before 1.2.0 any other entry was skipped, and the text after += or -= lost its
      # leading spaces, which it now keeps.
      class S12_12 < Rule
        ID = 'S12-12'
        DEPS = [:dependencies, :deps].freeze
        ENTRY = /\A(\w+)\s*(?:(\+=|-=)(.*)|(=)\s*(.*))\z/

        def apply(plan)
          deps = plan.value( DEPS )
          return unless deps.is_a?( Array )

          deps.each_index do |index|
            entries = plan.value( DEPS + [index, :environment] )
            Array( entries ).each_with_index { |entry, item| check( plan, DEPS + [index, :environment, item], entry ) } if entries.is_a?( Array )
          end
        end

        def check(plan, path, entry)
          match = ENTRY.match( entry.to_s ) if entry.is_a?( String )
          return refused( plan, path, entry ) if match.nil?
          return unless match[2] && match[3].start_with?( ' ', "\t" )

          plan.notice( path, "#{KeyPath.render( path )} keeps the space after #{match[2]}",
                       reason: 'text after += and -= is used exactly since 1.2.0' )
        end

        def refused(plan, path, entry)
          plan.warning( path, "#{KeyPath.render( path )} #{plan.token( entry )} left as is", reason: 'Ceedling refuses it since 1.2.0',
                        action: 'Write each dependency :environment entry as NAME=value, NAME+=value, or NAME-=value.' )
        end
      end

      # A valgrind: build uses :flags ↳ :test for any operation :flags ↳ :valgrind does not
      # set, and stops at -fsanitize since 1.2.0. Suppression files gained a setting of their own.
      class S12_13 < Rule
        ID = 'S12-13'

        def apply(plan)
          return unless Support.plugin?( plan, 'valgrind' )

          sanitizing( plan ).each do |path, _text|
            plan.warning( path, "#{KeyPath.render( path )} reaches valgrind: builds", reason: 'a valgrind: build stops at -fsanitize flags',
                          action: 'Give :flags ↳ :valgrind its own flags without -fsanitize; the Sanitize plugin runs sanitizers.' )
          end
          suppressions( plan )
        end

        # -fsanitize flags in :flags ↳ :valgrind, and in :flags ↳ :test where :valgrind sets none
        def sanitizing(plan)
          own = plan.value( [:flags, :valgrind], {} )
          own = {} unless own.is_a?( Hash )
          test = Support.strings( plan, [:flags, :test] ).reject { |path, _| own.key?( path[2] ) }
          return (Support.strings( plan, [:flags, :valgrind] ) + test).select { |_, text| text.match?( /(\A|\s)-fsanitize/ ) }
        end

        def suppressions(plan)
          Support.strings( plan, [:valgrind, :arguments] ).each do |path, text|
            next unless text.include?( '--suppressions' )

            plan.notice( path, "#{KeyPath.render( path )} names a suppression file", reason: ':valgrind ↳ :suppressions lists them since 1.2.0' )
          end
        end
      end

      RULES = [S12_12, S12_13].freeze
    end
  end
end
