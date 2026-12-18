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

    # Test filename matchers, as :defines ↳ :test and :flags ↳ :test take them since 1.0.0.
    # 0.31 picked one list per file; matchers now add up, every matching list applying.
    # `except` keeps 0.31's choice by keeping a general list away from files that had
    # their own.
    module TestMatchers
      WILDCARDS = ['*', '.*'].freeze

      def self.extension(plan)
        return Regexp.escape( plan.value( [:extension, :source], '.c' ).to_s )
      end

      # A matcher for test files named by `pattern`, a regular expression for a filename
      # without its extension
      def self.only(pattern, extension)
        return :"/(^|\\/)#{pattern}#{extension}$/"
      end

      # A matcher for every test file but those `patterns` name
      def self.except(patterns, extension)
        return :"/^(?!(.*\\/)?(?:#{patterns.join( '|' )})#{extension}$)/"
      end

      def self.wildcard?(key)
        return WILDCARDS.include?( key.to_s )
      end
    end

    # :defines
    module Defines
      DEFINES = :defines
      TEST = [DEFINES, :test].freeze
      KNOWN = [:test, :test_preprocess, :preprocess, :release, :release_preprocess, :use_test_definition].freeze

      # 0.31's per-test lists: a :defines key named for a test file, its symbols replacing
      # :test's for that test
      def self.per_test_keys(plan)
        prefix = plan.value( [:project, :test_file_prefix], 'test_' ).to_s
        defines = plan.value( [DEFINES] )
        return [] unless defines.is_a?( Hash )

        return defines.keys.select { |key| key.is_a?( Symbol ) && !KNOWN.include?( key ) && key.to_s.start_with?( prefix ) && defines[key].is_a?( Array ) }
      end

      D2 = RuleKit.remove( 'D2', [DEFINES, :release_preprocess], reason: 'release builds are not preprocessed' )

      # A test's filename symbol gained underscores: TEST_FOO is _TEST_FOO_
      D4 = RuleKit.rule( 'D4' ) do |plan|
        next unless plan.value( [DEFINES, :use_test_definition] ) == true

        plan.notice( [DEFINES, :use_test_definition], 'The symbol for a test file is _TEST_FOO_ now, not TEST_FOO',
                     reason: 'it gained leading and trailing underscores, and other characters become underscores',
                     action: 'Update C code that checks a test file symbol, e.g. `#ifdef TEST_FOO` becomes `#ifdef _TEST_FOO_`.' )
      end

      # Matchers apply to test builds only
      D5 = RuleKit.rule( 'D5' ) do |plan|
        next unless plan.value( [DEFINES, :release] ).is_a?( Hash )

        plan.warning( [DEFINES, :release], 'Test filename matchers under :defines ↳ :release', reason: 'Ceedling rejects them there',
                      action: 'Make :defines ↳ :release a plain list of symbols.' )
      end

      # :test_preprocess is :preprocess now. 0.31 added its symbols to :test's while
      # preprocessing; :preprocess replaces :test's, so it holds both. Left empty, it
      # goes: without :preprocess, preprocessing uses :test's symbols, as 0.31 did.
      class D1 < Rule
        ID = 'D1'
        PATH = [DEFINES, :test_preprocess].freeze
        TARGET = [DEFINES, :preprocess].freeze

        def apply(plan)
          RuleKit.where( plan, PATH, 'Rename' ) do
            added = plan.value( PATH )
            next plan.remove( PATH, reason: 'it adds no symbols, and preprocessing uses :test\'s' ) if added.nil? || added == []
            why = problem( plan, added )
            next unmigrated( plan, why ) unless why.nil?

            replace( plan, added )
          end
        end

        private

        def problem(plan, added)
          return ':defines ↳ :preprocess already exists' if plan.present?( TARGET ) || plan.indirect?( TARGET )
          return 'it is not a list' unless added.is_a?( Array )
          return ':defines ↳ :test is not a list' unless plan.value( TEST, [] ).is_a?( Array )

          return nil
        end

        def replace(plan, added)
          test = plan.value( TEST, [] )
          return plan.rename_key( PATH, :preprocess, reason: 'renamed' ) if test.empty?
          return plan.remove( PATH, reason: 'its symbols are all in :test, which preprocessing uses' ) if (added.flatten - test.flatten).empty?
          return unmigrated( plan, 'per-test symbol lists would need their own preprocessing symbols' ) unless Defines.per_test_keys( plan ).empty?

          plan.restructure( PATH, (test + added).uniq, new_key: :preprocess,
                            reason: ':preprocess replaces the :test symbols while preprocessing, so it lists both' )
        end

        def unmigrated(plan, why)
          plan.unmigrated( PATH, ':defines ↳ :test_preprocess left as is', reason: why,
                           action: 'List every preprocessing symbol, :test\'s included, in :defines ↳ :preprocess, then remove :test_preprocess.' )
        end
      end

      # 0.31's per-test lists become test filename matchers under :defines ↳ :test. Each
      # replaced :test's symbols for its test; matchers add up, so keeping that means the
      # general list matches every test but those.
      class D3 < Rule
        ID = 'D3'
        CHOICES = [['exact', 'Matchers that keep 0.31\'s result (the :test list skips these tests)'],
                   ['accumulate', 'Matchers that add these symbols to the :test list'],
                   ['leave', 'Leave as is (unmigrated)']].freeze

        def apply(plan)
          keys = Defines.per_test_keys( plan )
          return if keys.empty?
          return unconvertible( plan, keys ) unless plan.value( TEST, [] ).is_a?( Array ) && keys.all? { |key| plan.present?( [DEFINES, key] ) }

          plan.decide( question( plan, keys ) ) do |choice|
            next keys.each { |key| left( plan, key ) } if choice == 'leave'

            convert( plan, keys, matchers( plan, keys, choice ) )
          end
        end

        private

        def question(plan, keys)
          return Interview::Choice.new(
            id: 'defines.per_test', title: 'Per-test symbol lists under :defines',
            context: [*keys.map { |key| plan.locate( [DEFINES, key] ) },
                      'In 0.31 each of these replaced :defines ↳ :test for one test. Ceedling ignores them now. ' \
                      'Test filename matchers under :defines ↳ :test do this, but their symbols add up.'],
            options: CHOICES, default: 'exact', safe_default: 'leave' )
        end

        def matchers(plan, keys, choice)
          extension = TestMatchers.extension( plan )
          general = plan.value( TEST, [] )
          names = keys.map { |key| Regexp.escape( key.to_s ) }
          hash = {}
          hash[choice == 'exact' ? TestMatchers.except( names, extension ) : :*] = general unless general.empty?
          keys.zip( names ) { |key, name| hash[TestMatchers.only( name, extension )] = plan.value( [DEFINES, key] ) }
          return hash
        end

        # Into :test if it is there, else in place of the first per-test list
        def convert(plan, keys, hash)
          reason = 'per-test symbols are test filename matchers under :defines ↳ :test now'
          at = plan.present?( TEST ) ? TEST : [DEFINES, keys.first]
          plan.restructure( at, hash, new_key: :test, reason: reason )
          (keys - [at.last]).each { |key| plan.remove( [DEFINES, key], reason: 'its symbols are in :defines ↳ :test now' ) }
        end

        def left(plan, key)
          plan.warning( [DEFINES, key], "Per-test symbols #{KeyPath.render( [DEFINES, key] )} left as is", reason: 'Ceedling ignores them now',
                        action: "Move these symbols under a test filename matcher in :defines ↳ :test, e.g. `:#{key}:`." )
        end

        def unconvertible(plan, keys)
          keys.each do |key|
            plan.unmigrated( [DEFINES, key], "Per-test symbols #{KeyPath.render( [DEFINES, key] )} left as is",
                             reason: ':defines ↳ :test is not a plain list, or the list has no text of its own',
                             action: 'Move these symbols under a test filename matcher in :defines ↳ :test.' )
          end
        end
      end

      RULES = [D1, D2, D3, D4, D5].freeze
    end
  end
end
