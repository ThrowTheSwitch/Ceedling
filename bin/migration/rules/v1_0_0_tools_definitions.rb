# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_tools_arguments'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0
    module Tools

      # T7: 0.31 wrapped an executable holding a space in quotes; 1.0.0 passes it as written.
      # Since 0.31 quoted every such executable, one that worked then names a single program.
      class T7 < Rule
        ID = 'T7'

        def apply(plan)
          ToolScan.tools( plan ).each do |name, tool|
            executable = tool[:executable]
            next unless unquoted_with_space?( executable )

            path = [ToolScan::TOOLS, name, :executable]
            plan.decide( question( plan, path, executable ) ) { |choice| choice == 'quote' ? quoted( plan, path, executable ) : left( plan, path ) }
          end
        end

        private

        def unquoted_with_space?(executable)
          return false unless executable.is_a?( String ) && executable.strip.include?( ' ' )

          return !executable.strip.start_with?( '"', "'" ) && !executable.include?( '#{' )
        end

        def question(plan, path, executable)
          return Interview::Choice.new(
            id: 'tools.quote_executable', title: "Quote the executable `#{executable}`?",
            context: [plan.locate( path ),
                      '0.31 put quotes around an executable holding a space. Ceedling no longer does, so a ' \
                      'path with spaces must be quoted in the configuration.'],
            options: [['quote', "Quote it: \"#{executable}\""], ['leave', 'Leave it (a program followed by its arguments)']],
            default: 'quote', safe_default: 'quote' )
        end

        def quoted(plan, path, executable)
          plan.rewrite( path, "\"#{executable}\"", reason: 'Ceedling no longer quotes an executable holding spaces' )
        end

        def left(plan, path)
          plan.notice( path, "#{KeyPath.render( path )} left unquoted", reason: 'Ceedling no longer quotes an executable holding spaces',
                       action: 'If it names one program whose path holds spaces, put quotes around it: "\"path with spaces\"".' )
        end
      end

      # T8: the test preprocessors' new names. Their arguments are remapped by T1 and T2.
      class T8 < Rule
        ID = 'T8'
        RENAMES = { test_file_preprocessor: :test_file_full_preprocessor,
                    test_file_preprocessor_directives: :test_file_directives_only_preprocessor }.freeze

        def apply(plan)
          RENAMES.each do |old, new|
            path = [ToolScan::TOOLS, old]
            RuleKit.where( plan, path, 'Rename' ) { rename( plan, path, new ) }
          end
        end

        private

        def rename(plan, path, new)
          return conflict( plan, path, new ) if plan.present?( [ToolScan::TOOLS, new] )

          plan.decide( question( plan, path, new ) ) do |rename|
            next plan.rename_key( path, new, reason: 'the test preprocessors were renamed in 1.0.0' ) if rename

            plan.warning( path, "#{KeyPath.render( path )} left as is", reason: 'Ceedling no longer uses a tool by this name',
                          action: "Rename it :#{new}, giving it defines as ${3} and search paths as ${4}." )
          end
        end

        def question(plan, path, new)
          return Interview::Confirm.new(
            id: 'tools.preprocessor_names', title: "Rename #{KeyPath.render( path )} to :#{new}?",
            context: [plan.locate( path ),
                      'The test preprocessor tools were renamed in 1.0.0 and take defines as ${3} and search ' \
                      'paths as ${4}. Collection arguments in the definition are offered for remapping next.'],
            default: true, safe_default: false )
        end

        def conflict(plan, path, new)
          plan.unmigrated( path, "#{KeyPath.render( path )} and :tools ↳ :#{new} both present", reason: 'Ceedling uses only the second',
                           action: "Merge #{KeyPath.render( path )} into :tools ↳ :#{new} by hand, then remove it." )
        end
      end

      # T11: an empty tool definition replaces Ceedling's own arguments with none at all, and a
      # definition with no value at all is rejected
      T11 = RuleKit.rule( 'T11' ) do |plan|
        tools = plan.value( [ToolScan::TOOLS] )
        next unless tools.is_a?( Hash )

        tools.each do |name, tool|
          next if ToolScan.setting?( name ) || !(tool.nil? || (tool.is_a?( Hash ) && tool.keys.all?( :arguments ) && Array( tool[:arguments] ).empty?))

          path = [ToolScan::TOOLS, name]
          RuleKit.where( plan, path, 'Removal' ) { plan.remove( path, reason: 'an empty definition would replace Ceedling’s own' ) }
        end
      end
    end
  end
end
