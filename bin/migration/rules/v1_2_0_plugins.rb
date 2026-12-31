# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'migration/rules/rule_kit'
require 'migration/rules/v1_2_0_support'
require 'migration/document/key_path'
require 'ceedling/interview/interview'

module Migration
  module V1_2_0

    # 1.2.0's changes to plugin configuration: new settings left to their defaults, renamed and
    # retired settings, and settings Ceedling now reads more strictly
    module Plugins
      IDE = 'report_tests_ide_stdout'
      GTEST = 'report_tests_gtestlike_stdout'

      # A setting new in 1.2.0 for a project that enables `plugin` and leaves `path` unset,
      # left to Ceedling's default
      def self.new_default_rule(id, plugin, path, change:)
        return RuleKit.rule( id ) do |plan|
          next unless Support.plugin?( plan, plugin ) && Support.absent?( plan, path )

          Support.new_default( plan, path, change: change )
        end
      end

      S12_4 = new_default_rule( 'S12-4', IDE, [IDE.to_sym, :format], change: 'failed and ignored tests are listed as GCC diagnostics' )

      S12_5 = new_default_rule( 'S12-5', GTEST, [GTEST.to_sym, :ignored_as_skipped], change: 'ignored tests are reported as skipped' )

      # :naming had no effect before 1.2.0. Removing it keeps names as typed, as before.
      class S12_6 < Rule
        ID = 'S12-6'
        PATH = [:module_generator, :naming].freeze

        def apply(plan)
          return unless Support.plugin?( plan, 'module_generator' ) && plan.present?( PATH )

          plan.decide( question( plan ) ) do |remove|
            next plan.remove( PATH, reason: 'it had no effect before 1.2.0; without it names keep the case typed' ) if remove

            plan.notice( PATH, "#{KeyPath.render( PATH )} now takes effect", reason: 'it had no effect before 1.2.0',
                         action: "Expect generated file names in the #{plan.token( plan.value( PATH ) )} convention." )
          end
        end

        def question(plan)
          return Interview::Confirm.new(
            id: 'module_generator.naming', title: 'Remove :module_generator ↳ :naming to keep names as typed?',
            context: [plan.locate( PATH ),
                      'Before 1.2.0 :naming had no effect and generated names kept the case typed. It now applies.'],
            default: false, safe_default: false )
        end
      end

      S12_7 = RuleKit.remove( 'S12-7', [:module_generator, :update_svn], reason: 'Subversion support is gone; Ceedling ignores it with a warning' )

      # The build warnings log :filename is a base name; each report adds its own extension
      class S12_8 < Rule
        ID = 'S12-8'
        PATH = [:report_build_warnings_log, :filename].freeze

        def apply(plan)
          RuleKit.where( plan, PATH, 'Value change' ) do
            name = plan.value( PATH )
            extension = name.is_a?( String ) ? File.extname( name ) : ''
            next if extension.empty?

            base = name.delete_suffix( extension )
            plan.rewrite( PATH, base, reason: 'it names a base now, and each report adds its own extension' )
            renamed( plan, name, base ) unless extension == '.log'
          end
        end

        def renamed(plan, name, base)
          plan.notice( PATH, "The text log is #{base}.log, not #{name}", reason: 'reports add their own extension',
                       action: "Update anything that reads #{name}." )
        end
      end

      # The compile hooks hand over the source as ${1} and the object as ${2} since 1.2.0.
      # :post_compile_execute was documented to get the object as ${1}, but got nothing.
      class S12_9 < Rule
        ID = 'S12-9'
        HOOK = [:command_hooks, :post_compile_execute].freeze
        TOKEN = '${1}'

        def apply(plan)
          found = Support.strings( plan, HOOK ).select { |path, text| text.include?( TOKEN ) && command_line?( path ) }
          return if found.empty?

          plan.decide( question( plan ) ) do |renumber|
            next found.each { |path, text| plan.rewrite( path, text.gsub( TOKEN, '${2}' ), reason: '${2} is the object file now' ) } if renumber

            plan.notice( HOOK, "#{KeyPath.render( HOOK )} ${1} left as is", reason: '${1} is the source file since 1.2.0',
                         action: 'Use ${2} in :post_compile_execute where the object file is meant.' )
          end
        end

        # A tool's :executable or one of its :arguments, of the one tool or of a list of tools
        def command_line?(path)
          return path.include?( :arguments ) || path.last == :executable
        end

        def question(plan)
          return Interview::Confirm.new(
            id: 'command_hooks.post_compile_execute', title: 'Change ${1} to ${2} in :command_hooks ↳ :post_compile_execute?',
            context: [plan.locate( HOOK ),
                      'This hook was documented to get the object file as ${1}. Since 1.2.0 it gets the source ' \
                      'file as ${1} and the object file as ${2}.'],
            default: true, safe_default: false )
        end
      end

      S12_11 = RuleKit.rule( 'S12-11' ) do |plan|
        path = [:cppcheck, :xml_report_version]
        reports = Array( plan.value( [:cppcheck, :reports], [] ) ).map( &:to_s )
        next unless Support.plugin?( plan, 'cppcheck' ) && Support.absent?( plan, path ) && !(reports & ['xml', 'html']).empty?

        Support.new_default( plan, path, change: 'XML reports are Cppcheck\'s version 2, which every release accepts' )
      end

      RULES = [S12_4, S12_5, S12_6, S12_7, S12_8, S12_9, S12_11].freeze
    end
  end
end
