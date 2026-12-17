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

    # 1.2.0's changes to plugin configuration: new defaults offered as pins, renamed and
    # retired settings, and settings Ceedling now reads more strictly
    module Plugins
      IDE = 'report_tests_ide_stdout'
      GTEST = 'report_tests_gtestlike_stdout'

      # A pin asked only of a project that enables `plugin` and leaves `path` unset
      def self.pin_rule(id, plugin, path, old_value, question:, change:)
        return RuleKit.rule( id ) do |plan|
          next unless Support.plugin?( plan, plugin ) && Support.absent?( plan, path )

          Support.pin( plan, path, old_value, question: question, change: change )
        end
      end

      S12_4 = pin_rule( 'S12-4', IDE, [IDE.to_sym, :format], :legacy, change: 'failed and ignored tests are listed as GCC diagnostics',
                        question: Interview::Confirm.new(
                          id: 'report_tests_ide_stdout.format', title: 'Keep the IDE report\'s earlier lines (:report_tests_ide_stdout ↳ :format: :legacy)?',
                          context: ['Since 1.2.0 failed and ignored tests print as GCC diagnostics, which IDEs read without',
                                    'set up. Pin :legacy only if a script or IDE setting matches the earlier lines.'],
                          default: false, safe_default: false ) )

      S12_5 = pin_rule( 'S12-5', GTEST, [GTEST.to_sym, :ignored_as_skipped], false, change: 'ignored tests are reported as skipped',
                        question: Interview::Confirm.new(
                          id: 'report_tests_gtestlike_stdout.ignored_as_skipped',
                          title: 'Keep ignored tests out of the GTest-like report\'s skipped tests (:ignored_as_skipped: FALSE)?',
                          context: ['Since 1.2.0 a test ignored with TEST_IGNORE() is reported as a GoogleTest skipped test.'],
                          default: false, safe_default: false ) )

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
                      'This hook was documented to get the object file as ${1}. Since 1.2.0 it gets the source',
                      'file as ${1} and the object file as ${2}.'],
            default: true, safe_default: false )
        end
      end

      S12_11 = RuleKit.rule( 'S12-11' ) do |plan|
        path = [:cppcheck, :xml_report_version]
        reports = Array( plan.value( [:cppcheck, :reports], [] ) ).map( &:to_s )
        next unless Support.plugin?( plan, 'cppcheck' ) && Support.absent?( plan, path ) && !(reports & ['xml', 'html']).empty?

        Support.pin( plan, path, 3, change: 'XML reports are Cppcheck\'s version 2, which every release accepts',
                                    question: Interview::Confirm.new(
                                      id: 'cppcheck.xml_report_version', title: 'Keep Cppcheck XML reports at version 3 (:cppcheck ↳ :xml_report_version)?',
                                      context: ['Since 1.2.0 XML reports default to version 2, since older Cppcheck releases refuse 3.',
                                                'Pin 3 only if your Cppcheck accepts it and a tool reads version 3 reports.'],
                                      default: false, safe_default: false ) )
      end

      RULES = [S12_4, S12_5, S12_6, S12_7, S12_8, S12_9, S12_11].freeze
    end
  end
end
