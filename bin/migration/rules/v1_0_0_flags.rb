# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_defines'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0

    # :flags. 0.31 keyed every operation's flags by the name of the file being built
    # (`*` for any), taking the first that matched: a literal name, then a pattern, then
    # the wildcard. Release flags are now one plain list per operation, and test flags a
    # plain list or test filename matchers whose flags add up.
    module Flags
      FLAGS = :flags

      # Operations under `context` keyed by filename, as [path, hash] pairs
      def self.keyed_operations(plan, context)
        operations = plan.value( [FLAGS, context] )
        return [] unless operations.is_a?( Hash )

        return operations.select { |_op, value| value.is_a?( Hash ) }.map { |op, value| [[FLAGS, context, op], value] }
      end

      def self.wildcard_only?(hash)
        return !hash.empty? && hash.keys.all? { |key| TestMatchers.wildcard?( key ) }
      end

      # An operation whose only key is the wildcard becomes its plain list
      def self.flatten(id, context)
        return RuleKit.rule( id ) do |plan|
          Flags.keyed_operations( plan, context ).each do |path, hash|
            next unless Flags.wildcard_only?( hash )

            RuleKit.where( plan, path, 'Conversion' ) do
              plan.rewrite( path, hash.values.first, reason: 'flags for every file are a plain list now' )
            end
          end
        end
      end

      F1 = flatten( 'F1', :release )

      F3 = flatten( 'F3', :test )

      # Release flags for particular files have no form now
      F2 = RuleKit.rule( 'F2' ) do |plan|
        Flags.keyed_operations( plan, :release ).each do |path, _hash|
          plan.warning( path, "Per-file flags #{KeyPath.render( path )} left as is", reason: 'release flags are one plain list per operation now',
                        action: "Make #{KeyPath.render( path )} a plain list of flags for every file; Ceedling rejects per-file flags there." )
        end
      end

      # Test flags keyed by test file become test filename matchers, kept away from the
      # wildcard's files as 0.31's first match did. Flags keyed by other files, which 0.31
      # applied only to building that file, have no form now.
      class F4 < Rule
        ID = 'F4'
        CHOICES = [['convert', 'Convert them to test filename matchers'], ['leave', 'Leave as is (unmigrated)']].freeze

        def apply(plan)
          convertible, other = operations( plan ).partition { |_path, hash| tests_only?( plan, hash ) }
          other.each { |path, _hash| per_file( plan, path ) }
          return if convertible.empty?

          plan.decide( question( plan, convertible ) ) do |choice|
            convertible.each { |path, hash| choice == 'convert' ? convert( plan, path, hash ) : left( plan, path ) }
          end
        end

        private

        def operations(plan)
          return Flags.keyed_operations( plan, :test ).reject { |_path, hash| Flags.wildcard_only?( hash ) }
        end

        def tests_only?(plan, hash)
          prefix = plan.value( [:project, :test_file_prefix], 'test_' ).to_s
          return hash.keys.all? { |key| TestMatchers.wildcard?( key ) || key.to_s.start_with?( prefix ) }
        end

        def question(plan, operations)
          return Interview::Choice.new(
            id: 'flags.per_test', title: 'Per-test flags under :flags ↳ :test',
            context: [*operations.map { |path, _hash| plan.locate( path ) },
                      '0.31 gave each file the flags of the first key matching its name. Test filename matchers ' \
                      'now give every file of a matching test the flags of all matching keys.'],
            options: CHOICES, default: 'convert', safe_default: 'leave' )
        end

        def convert(plan, path, hash)
          RuleKit.where( plan, path, 'Conversion' ) do
            plan.restructure( path, matchers( plan, hash ), reason: 'per-test flags are test filename matchers now' )
          end
        end

        def matchers(plan, hash)
          extension = TestMatchers.extension( plan )
          wildcard, specific = hash.partition { |key, _flags| TestMatchers.wildcard?( key ) }
          patterns = specific.map { |key, _flags| pattern( key ) }
          result = wildcard.empty? ? {} : { TestMatchers.except( patterns, extension ) => wildcard.first.last }
          patterns.zip( specific ) { |pattern, (_key, flags)| result[TestMatchers.only( pattern, extension )] = flags }
          return result
        end

        # 0.31 matched a plain name literally and anything else as a whole-name pattern
        def pattern(key)
          return key.to_s.match?( /\A\w+\z/ ) ? Regexp.escape( key.to_s ) : key.to_s
        end

        def left(plan, path)
          plan.warning( path, "Per-test flags #{KeyPath.render( path )} left as is", reason: 'Ceedling reads their keys as test filename matchers now',
                        action: "Check that each key under #{KeyPath.render( path )} matches the tests meant, as a substring, wildcard or /regex/." )
        end

        def per_file(plan, path)
          plan.warning( path, "Per-file flags #{KeyPath.render( path )} left as is", reason: 'flags now apply to every file of a test, not to one file',
                        action: "Rewrite #{KeyPath.render( path )} as a plain list or as test filename matchers." )
        end
      end

      RULES = [F1, F2, F3, F4].freeze
    end
  end
end
