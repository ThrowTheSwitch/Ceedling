# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_plugins_lists'
require 'migration/rules/v1_0_0_plugins_reports'
require 'migration/rules/v1_0_0_plugins_gcov'
require 'migration/rules/v1_0_0_plugins_dependencies'
require 'migration/rules/v1_0_0_tools_arguments'
require 'migration/document/key_path'

module Migration
  module V1_0_0

    # Built-in plugins: their 1.0.0 names, and their configuration's new shape. Runs after
    # the :tools rules, so the Command Hooks and Beep settings 0.31 kept in :tools are moved
    # here, after the tool rules have seen them.
    module Plugins

      # K1: plugins renamed in 1.0.0. A plugin enabled under both names is kept once.
      RENAMES = {
        'fake_function_framework' => 'fff', 'compile_commands_json' => 'compile_commands_json_db',
        'raw_output_report' => 'report_tests_raw_output_log', 'stdout_gtestlike_tests_report' => 'report_tests_gtestlike_stdout',
        'stdout_ide_tests_report' => 'report_tests_ide_stdout', 'stdout_pretty_tests_report' => 'report_tests_pretty_stdout',
        'teamcity_tests_report' => 'report_tests_teamcity_stdout', 'stdout_teamcity_tests_report' => 'report_tests_teamcity_stdout',
        'warnings_report' => 'report_build_warnings_log'
      }.freeze

      K1 = RuleKit.rule( 'K1' ) do |plan|
        seen = Plugins.enabled( plan )
        Lists.edit( plan, ENABLED, reason: 'the plugin was renamed in 1.0.0', label: 'RENAMED' ) do |name|
          renamed = RENAMES[name.to_s]
          next nil if renamed.nil?
          next Lists::REMOVE if seen.include?( renamed )

          seen << renamed
          renamed
        end
      end

      # K4: there is no colour plugin any more
      K4 = RuleKit.rule( 'K4' ) do |plan|
        Lists.edit( plan, ENABLED, reason: 'the colour_report plugin was removed in 1.0.0' ) { |name| name.to_s == 'colour_report' ? Lists::REMOVE : nil }
      end

      # K5: Command Hooks tools live under :command_hooks, named by hook
      K5 = ToolScan::HOOKS.map do |hook|
        RuleKit.move( "K5.#{hook}", [:tools, hook], [:command_hooks, hook], reason: 'Command Hooks tools live under :command_hooks now' )
      end

      # K6: Beep settings live under :beep
      K6 = { beep_on_done: :on_done, beep_on_error: :on_error }.map do |old, new|
        RuleKit.move( "K6.#{new}", [:tools, old], [:beep, new], reason: 'Beep settings live under :beep now' )
      end

      # K13: 0.31's Bullseye settings. The plugin defines its own tools since 1.2.0, and a
      # definition in :tools replaces the plugin's own.
      K13 = [
        RuleKit.remove( 'K13.auto_license', [:bullseye, :auto_license], reason: 'licensing is set up with Bullseye itself, or :bullseye ↳ :license_manager_file' ),
        RuleKit.remove( 'K13.lib_path', [:plugins, :bullseye_lib_path], reason: 'the Bullseye plugin links its library itself' ),
        RuleKit.rule( 'K13.tools' ) do |plan|
          tools = plan.value( [:tools] )
          next unless tools.is_a?( Hash )

          tools.keys.grep( /\Abullseye_/ ).each do |name|
            plan.notice( [:tools, name], "#{KeyPath.render( [:tools, name] )} replaces the Bullseye plugin’s own definition",
                         reason: 'the plugin was rebuilt in 1.2.0, with tools of its own',
                         action: "Remove #{KeyPath.render( [:tools, name] )} unless it is needed; the plugin’s definition is in its defaults." )
          end
        end
      ].freeze

      # K14: module_generator's directories are its :path_* options now. 0.31 put headers
      # with sources unless :inc_root said otherwise, so that is kept.
      class K14 < Rule
        ID = 'K14'
        SECTION = :module_generator
        RENAMES = { source_root: :path_src, inc_root: :path_inc, test_root: :path_tst }.freeze
        REASON = 'module_generator’s directories are its :path_* options now'

        def apply(plan)
          RENAMES.each { |old, new| RuleKit.rename_key( ID, [SECTION, old], new, reason: REASON ).new.apply( plan ) }
          RuleKit.remove( ID, [SECTION, :project_root], reason: 'module_generator no longer reads it' ).new.apply( plan )
          headers( plan )
        end

        private

        def headers(plan)
          source = plan.value( [SECTION, :source_root] )
          return if source.nil? || plan.present?( [SECTION, :inc_root] ) || plan.present?( [SECTION, :path_inc] )

          plan.add( [SECTION, :path_inc], source, reason: '0.31 put headers with sources unless :inc_root said otherwise' )
        end
      end

      RULES = [K1, K4, *REPORT_RULES, *K5, *K6, *GCOV_RULES, K12, K12Subprojects, *K13, K14].freeze
    end
  end
end
