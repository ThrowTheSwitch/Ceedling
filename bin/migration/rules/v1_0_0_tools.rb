# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_plugins_lists'
require 'migration/rules/v1_0_0_tools_arguments'
require 'migration/rules/v1_0_0_tools_definitions'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0

    # :tools, and inline Ruby anywhere in the configuration. Command Hooks tools and Beep
    # settings that 0.31 kept in :tools are left to the plugin rules, which run later.
    module Tools
      TOOLS = ToolScan::TOOLS

      # T4: `#{…}` inline Ruby anywhere in the configuration
      class T4 < Rule
        ID = 'T4'
        PATTERN = /(?<!\\)#\{/

        def apply(plan)
          strings( plan.doc.data, [] ).each do |path, _text|
            plan.notice( path, "`\#{…}` inline Ruby",
                         reason: 'since 1.1.0 inline Ruby is expanded only when Ceedling runs with --ruby-replacement',
                         action: "Run Ceedling with --ruby-replacement, or replace the `\#{…}` with a literal value." )
          end
        end

        private

        def strings(value, path)
          case value
          when Hash  then value.flat_map { |key, item| strings( item, path + [key] ) }
          when Array then value.each_with_index.flat_map { |item, index| strings( item, path + [index] ) }
          when String then value.match?( PATTERN ) ? [[path, value]] : []
          else []
          end
        end
      end

      # T5: built-in plugins are found without `#{Ceedling.load_path}`
      T5 = RuleKit.rule( 'T5' ) do |plan|
        Lists.edit( plan, [:plugins, :load_paths], reason: 'built-in plugins are found without it' ) do |path|
          path.to_s.include?( 'Ceedling.load_path' ) ? Lists::REMOVE : nil
        end
      end

      # T6: tools no longer run in the background
      T6 = RuleKit.rule( 'T6' ) do |plan|
        ToolScan.tools( plan ).select { |_name, tool| tool.key?( :background_exec ) }.each do |name, _tool|
          path = [TOOLS, name, :background_exec]
          RuleKit.where( plan, path, 'Removal' ) { plan.remove( path, reason: 'tools no longer run in the background' ) }
        end
      end

      # T9: 0.31's includes preprocessor has no direct successor
      T9 = RuleKit.rule( 'T9' ) do |plan|
        next unless plan.value( [TOOLS, :test_includes_preprocessor] ).is_a?( Hash )

        plan.warning( [TOOLS, :test_includes_preprocessor], ':tools ↳ :test_includes_preprocessor is no longer used',
                      reason: 'since 1.1.0 :test_bare_includes_preprocessor does this work, with different arguments',
                      action: 'To customize it, define :tools ↳ :test_bare_includes_preprocessor from its default, then remove this one.' )
      end

      # T10: Ceedling tracks dependencies from compiler output now
      T10 = RuleKit.rule( 'T10' ) do |plan|
        path = [TOOLS, :test_dependencies_generator]
        RuleKit.where( plan, path, 'Removal' ) { plan.remove( path, reason: 'test builds track dependencies from compiler output now' ) }
        next unless plan.present?( [TOOLS, :release_dependencies_generator] )

        plan.notice( [TOOLS, :release_dependencies_generator], ':tools ↳ :release_dependencies_generator is no longer used',
                     reason: 'release builds track dependencies from compiler output now',
                     action: 'Remove :tools ↳ :release_dependencies_generator, moving any flags it needs to :release_compiler.' )
      end

      # T12: 0.31's built-in tools read $CC, $CFLAGS, and the like
      class T12 < Rule
        ID = 'T12'
        NAMES = %w[CC CPPFLAGS CFLAGS CCLD LDFLAGS LDLIBS AS ASFLAGS GCOV].freeze

        def apply(plan)
          names = Array( plan.value( [:environment] ) ).grep( Hash ).flat_map( &:keys ).map( &:to_s ).select { |name| NAMES.include?( name.upcase ) }
          return if names.empty?

          plan.notice( [:environment], "#{names.join( ', ' )} no longer reach Ceedling’s built-in tools",
                       reason: '0.31’s built-in tools read the compiler and its flags from these environment variables; 1.0.0’s do not',
                       action: 'Set the compiler in :tools and its flags in :flags.' )
        end
      end

      # T13: the test fixture quotes the test executable's path by default now
      T13 = RuleKit.rule( 'T13' ) do |plan|
        next unless plan.value( [TOOLS, :test_fixture, :executable] ) == '${1}'

        plan.notice( [TOOLS, :test_fixture, :executable], ':tools ↳ :test_fixture ↳ :executable is ${1}, unquoted',
                     reason: 'Ceedling’s own definition quotes the test executable’s path, as "${1}"',
                     action: 'Write it as \'"${1}"\' if test executables could sit in a path with spaces.' )
      end

      RULES = [T8, T1, T2, T3, T5, T4, T6, T7, T9, T10, T11, T12, T13].freeze
    end
  end
end
