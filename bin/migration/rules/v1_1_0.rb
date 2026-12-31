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

  # Configuration changes Ceedling 1.1.0 made, and those of its patch releases that
  # rejected what 1.1.0 itself accepted
  module V1_1_0
    Support = V1_2_0::Support

    S11_1 = RuleKit.remove( 'S11-1', [:project, :use_deep_preprocessor],
                            reason: 'preprocessing is chosen by :use_test_preprocessor alone now' )

    # Command hook names follow the plugin hooks 1.1.0 renamed
    S11_2 = { pre_release: :pre_release_build, post_release: :post_release_build }.map do |old, new|
      RuleKit.rename_key( "S11-2.#{old}", [:command_hooks, old], new, reason: 'the release build hooks were renamed' )
    end

    # :untested_sources takes :ignore, :list, or :compile. 1.1.0's release notes showed
    # `:warn`, which Ceedling has always refused, as have the booleans some projects tried.
    class S11_3 < Rule
      ID = 'S11-3'
      PATH = [:gcov, :untested_sources].freeze
      OPTIONS = [:ignore, :list, :compile].freeze

      def apply(plan)
        RuleKit.where( plan, PATH, 'Value change' ) do
          value = plan.value( PATH )
          next if value.nil? || OPTIONS.include?( value )

          replacement = replacement( value )
          next plan.rewrite( PATH, replacement, reason: 'Ceedling accepts only :ignore, :list, or :compile' ) unless replacement.nil?

          plan.warning( PATH, "#{KeyPath.render( PATH )} #{plan.token( value )} left as is", reason: 'Ceedling refuses it',
                        action: 'Set :gcov ↳ :untested_sources to :ignore, :list, or :compile.' )
        end
      end

      def replacement(value)
        return :list if value == true || value.to_s == 'warn'
        return :ignore if value == false
        return value.to_sym if value.is_a?( String ) && OPTIONS.include?( value.to_sym )

        return nil
      end
    end

    # A 1.0 file's inline Ruby (`#{…}`) is expanded only when Ceedling runs with
    # --ruby-replacement. The 1.0.0 step already notes it in older files.
    class S11_4 < Rule
      ID = 'S11-4'

      def apply(plan)
        return unless plan.context.era == '1.0'

        Support.strings( plan, [] ).each do |path, text|
          next unless text.match?( /#\{.+\}/ )

          plan.notice( path, "#{KeyPath.render( path )} uses inline Ruby (`\#{…}`)", reason: 'it is expanded only with --ruby-replacement since 1.1.0',
                       action: 'Run Ceedling with --ruby-replacement, or replace the inline Ruby with plain text.' )
        end
      end
    end

    # 1.1.0 replaced the shallow and nested include preprocessors with one bare include
    # preprocessor, given different arguments. Ceedling never runs the old tools now.
    class S11_5 < Rule
      ID = 'S11-5'
      TOOLS = [:test_shallow_includes_preprocessor, :test_nested_includes_preprocessor].freeze

      def apply(plan)
        TOOLS.each do |tool|
          path = [:tools, tool]
          next unless plan.present?( path ) || plan.indirect?( path )

          plan.warning( path, "#{KeyPath.render( path )} is never used", reason: '1.1.0 replaced it with :test_bare_includes_preprocessor',
                        action: 'Define :tools ↳ :test_bare_includes_preprocessor instead, with its own arguments, or remove this tool.' )
        end
      end
    end

    # A gcovr threshold of 0 asked for nothing. 1.1.8 began refusing it.
    class S11_6 < Rule
      ID = 'S11-6'
      PARENT = [:gcov, :gcovr].freeze
      KEYS = [:fail_under_line, :fail_under_branch, :fail_under_decision, :fail_under_function].freeze

      def apply(plan)
        zero = KEYS.select { |key| plan.present?( PARENT + [key] ) && plan.value( PARENT + [key] ) == 0 }
        Support.remove_keys( plan, PARENT, zero, reason: 'a threshold of 0 sets no threshold, and Ceedling refuses it' ) unless zero.empty?
      end
    end

    RULES = [S11_1, *S11_2, S11_3, S11_4, S11_5, S11_6].freeze
  end
end
