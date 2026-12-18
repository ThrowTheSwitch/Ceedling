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

    # :cmock, :unity, :test_runner, :libraries and :release_build
    module Runner
      CMOCK = :cmock
      RUNNER = :test_runner

      # CMock's helper list is :unity_helper_path. FALSE meant no helper.
      class C1 < Rule
        ID = 'C1'
        PATH = [CMOCK, :unity_helper].freeze

        def apply(plan)
          value = plan.value( PATH )
          return RuleKit.where( plan, PATH, 'Removal' ) { plan.remove( PATH, reason: 'FALSE meant no helper' ) } if [false, nil].include?( value )

          RuleKit.rename_key( ID, PATH, :unity_helper_path, reason: 'renamed' ).new.apply( plan )
        end
      end

      # Options the runner generator now always takes from :cmock or :unity, overwriting any
      # :test_runner value. 0.31 let :test_runner's win. A :test_runner value equal to the
      # one used anyway goes; one that differs is reported.
      class RunnerOption < Rule
        def apply(plan)
          self.class::OPTIONS.each do |option, (section, default)|
            path = [RUNNER, option]
            RuleKit.where( plan, path, 'Change' ) { settle( plan, path, [section, option], default ) }
          end
        end

        private

        def settle(plan, path, target, default)
          return absent( plan, path, target ) unless plan.present?( target ) || plan.indirect?( target )
          return plan.remove( path, reason: "#{KeyPath.render( target )} sets the same value" ) if plan.value( path ) == plan.value( target, default )

          conflict( plan, path, target )
        end

        def conflict(plan, path, target)
          plan.warning( path, "#{KeyPath.render( path )} differs from #{KeyPath.render( target )}", reason: "#{KeyPath.render( target )} overwrites it now",
                        action: "Keep the value you want in #{KeyPath.render( target )} and remove #{KeyPath.render( path )}." )
        end
      end

      # :use_param_tests moved to :unity
      class C2 < RunnerOption
        ID = 'C2'
        OPTIONS = { use_param_tests: [:unity, false] }.freeze
        DEFINES = ['UNITY_SUPPORT_TEST_CASES', 'UNITY_SUPPORT_VARIADIC_MACROS'].freeze

        def apply(plan)
          super
          redundant_defines( plan ) if plan.value( [RUNNER, :use_param_tests] ) == true || plan.value( [:unity, :use_param_tests] ) == true
        end

        private

        def absent(plan, path, target)
          plan.move( path, target, reason: 'the runner takes it from :unity now' )
        end

        # Parameterized tests now define Unity's support symbols themselves
        def redundant_defines(plan)
          lists = [[:unity, :defines], [:defines, :test]].select { |path| redundant?( plan, path ) }
          return if lists.empty?

          plan.decide( question( plan, lists ) ) do |remove|
            lists.each { |path| remove ? removed( plan, path ) : nil }
          end
        end

        def redundant?(plan, path)
          list = plan.value( path )
          return plan.present?( path ) && list.is_a?( Array ) && list.any? { |item| DEFINES.include?( item.to_s ) }
        end

        def question(plan, lists)
          return Interview::Confirm.new(
            id: 'unity.param_test_defines', title: 'Remove the now redundant parameterized test symbols?',
            context: [*lists.map { |path| plan.locate( path ) },
                      ':unity ↳ :use_param_tests now defines UNITY_SUPPORT_TEST_CASES and ' \
                      'UNITY_SUPPORT_VARIADIC_MACROS. Listing them too does no harm.'],
            default: true, safe_default: false )
        end

        def removed(plan, path)
          reason = ':unity ↳ :use_param_tests defines it now'
          kept = plan.value( path ).reject { |item| DEFINES.include?( item.to_s ) }
          return plan.rewrite( path, kept, reason: reason ) if kept.empty?

          plan.value( path ).each_index { |index| plan.remove( path + [index], reason: reason ) if DEFINES.include?( plan.value( path + [index] ).to_s ) }
        end
      end

      # CMock's runner options, which 0.31 defaulted as now
      class C3 < RunnerOption
        ID = 'C3'
        OPTIONS = { mock_prefix: [CMOCK, 'Mock'], mock_suffix: [CMOCK, ''], enforce_strict_ordering: [CMOCK, true] }.freeze

        private

        def absent(plan, path, target)
          return plan.remove( path, reason: "it is #{KeyPath.render( target )}'s default" ) if plan.value( path ) == self.class::OPTIONS[path.last].last

          conflict( plan, path, target )
        end
      end

      # Mocks are generated in a directory per test below :mock_path
      C4 = RuleKit.rule( 'C4' ) do |plan|
        next unless plan.present?( [CMOCK, :mock_path] )

        plan.notice( [CMOCK, :mock_path], 'Each test\'s mocks are in a directory of its own below :cmock ↳ :mock_path now',
                     reason: '0.31 put every mock directly in it',
                     action: 'Update anything that reads mocks from :cmock ↳ :mock_path itself, such as include paths or scripts.' )
      end

      L1 = [:test_preprocess, :release_preprocess, :placement].map do |key|
        RuleKit.remove( "L1.#{key}", [:libraries, key], reason: 'Ceedling no longer reads it' )
      end

      # Release objects are no longer split into out/c and out/asm
      R1 = RuleKit.rule( 'R1' ) do |plan|
        artifacts = plan.value( [:release_build, :artifacts] )
        next unless artifacts.is_a?( Array ) && artifacts.any? { |path| path.to_s.match?( %r{/out/(c|asm)/} ) }

        plan.notice( [:release_build, :artifacts], 'Release objects are no longer in out/c/ or out/asm/',
                     reason: 'the release build output directory layout changed',
                     action: 'Point :release_build ↳ :artifacts entries at their files below the release build\'s out/ directory.' )
      end

      RULES = [C1, C2, C3, C4, *L1, R1].freeze
    end
  end
end
