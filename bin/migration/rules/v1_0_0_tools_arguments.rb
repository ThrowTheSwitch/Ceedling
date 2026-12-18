# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule_kit'
require 'migration/rules/v1_0_0_plugins_lists'
require 'migration/document/key_path'
require 'ceedling/interview/interview'

module Migration
  module V1_0_0

    # The tool definitions in :tools, as configuration data
    module ToolScan
      TOOLS = :tools

      # 0.31 Command Hooks tools, named by convention in :tools (moved by the plugin rules)
      HOOKS = %i[pre_mock_generate post_mock_generate pre_runner_generate post_runner_generate
                 pre_compile_execute post_compile_execute pre_link_execute post_link_execute
                 pre_test_fixture_execute post_test_fixture_execute pre_test post_test
                 pre_release post_release pre_build post_build post_error].freeze

      # 0.31 Beep plugin settings, also kept in :tools (moved by the plugin rules)
      BEEPS = %i[beep_on_done beep_on_error].freeze

      # [name, definition] for every tool defined as a mapping
      def self.tools(plan)
        tools = plan.value( [TOOLS] )
        return [] unless tools.is_a?( Hash )

        return tools.select { |_name, tool| tool.is_a?( Hash ) }.to_a
      end

      # [index, argument] for each of a tool's arguments
      def self.arguments(tool)
        return Array( tool[:arguments] ).each_with_index.map { |argument, index| [index, argument] }
      end

      def self.setting?(name)
        return HOOKS.include?( name ) || BEEPS.include?( name )
      end
    end

    module Tools

      # A tool argument such as `-I"$": COLLECTION_PATHS_TEST_SUPPORT_SOURCE_INCLUDE_VENDOR`, by
      # which 0.31 expanded a suite-wide collection into the command line. Since 1.0.0 each
      # test executable is built with its own search paths and defines, which built-in tools
      # receive as numbered arguments: `${5}` / `${6}` for compilers, `${3}` / `${4}` for
      # assemblers, `${4}` / `${3}` for the test preprocessors.
      class CollectionArguments < Rule
        Match = Struct.new( :tool, :index, :argument, :slot, keyword_init: true ) do
          def path
            return [ToolScan::TOOLS, tool, :arguments, index]
          end

          # The argument with its `$` made the numbered argument
          def replacement
            return argument.keys.first.to_s.sub( /(?<!\\)\$(?!\{)/, "${#{slot}}" )
          end
        end

        # [search paths, defines] argument numbers by tool
        SLOTS = {
          test_compiler: [5, 6], release_compiler: [5, 6], gcov_compiler: [5, 6], bullseye_compiler: [5, 6],
          test_assembler: [3, 4], release_assembler: [3, 4],
          test_file_full_preprocessor: [4, 3], test_file_directives_only_preprocessor: [4, 3]
        }.freeze

        # Tools other rules report on as a whole
        RETIRED = %i[test_file_preprocessor test_file_preprocessor_directives test_includes_preprocessor
                     test_dependencies_generator release_dependencies_generator].freeze

        def apply(plan)
          known, unknown = matches( plan ).partition( &:slot )
          unknown.each { |match| left( plan, match ) }
          return if known.empty?

          plan.decide( question( plan, known ) ) do |replace|
            replace ? replaced( plan, known ) : known.each { |match| left( plan, match ) }
          end
        end

        private

        def matches(plan)
          return ToolScan.tools( plan ).reject { |name, _tool| RETIRED.include?( name ) }.flat_map do |name, tool|
            ToolScan.arguments( tool ).select { |_index, argument| collection?( argument ) }.map do |index, argument|
              Match.new( tool: name, index: index, argument: argument, slot: SLOTS.dig( name, self.class::SLOT ) )
            end
          end
        end

        def collection?(argument)
          return false unless argument.is_a?( Hash ) && argument.size == 1

          flag, constants = argument.first
          return false unless flag.to_s.match?( self.class::FLAG ) && flag.to_s.match?( /(?<!\\)\$(?!\{)/ )

          return Array( constants ).all? { |constant| constant.is_a?( String ) && constant.match?( self.class::CONSTANT ) }
        end

        # A tool's first such argument becomes the numbered argument, which carries the whole
        # collection; any others are removed
        def replaced(plan, matches)
          matches.group_by( &:tool ).each do |tool, group|
            changes = group.each_with_index.to_h { |match, nth| [match.index, nth.zero? ? match.replacement : Lists::REMOVE] }
            Lists.edit( plan, [ToolScan::TOOLS, tool, :arguments], reason: self.class::REASON ) { |_argument, index| changes[index] }
          end
        end

        def question(plan, matches)
          return Interview::Confirm.new(
            id: self.class::QUESTION, title: self.class::TITLE,
            context: matches.first( 6 ).map { |match| "#{plan.locate( match.path )}  ➡️ #{match.replacement}" } + self.class::CONTEXT,
            default: true, safe_default: false )
        end
      end

      # T1: -I"$": COLLECTION_PATHS_* ➡️ -I"${5}"
      class T1 < CollectionArguments
        ID = 'T1'
        SLOT = 0
        FLAG = /\A-I/
        CONSTANT = /\ACOLLECTION_PATHS_/
        QUESTION = 'tools.collection_paths'
        TITLE = 'Give tools each test’s own search paths?'
        REASON = 'each test executable now has its own search paths, given to the tool as a numbered argument'
        CONTEXT = ['0.31 handed tools the whole suite’s search paths. Each test now has its own, ' \
                   'including any TEST_INCLUDE_PATH() entries, given as a numbered argument.'].freeze

        private

        def left(plan, match)
          action = match.slot.nil? ? nil : "To give each test its own search paths, replace it with `#{match.replacement}`."
          plan.notice( match.path, "#{KeyPath.render( match.path )}  #{plan.token( match.argument )} left as is",
                       reason: 'it still works, but passes the whole suite’s search paths rather than each test’s own', action: action )
        end
      end

      # T2: -D$: COLLECTION_DEFINES_* / DEFINES_TEST_PREPROCESS ➡️ -D${6}
      class T2 < CollectionArguments
        ID = 'T2'
        SLOT = 1
        FLAG = /\A-D/
        CONSTANT = /\A(COLLECTION_)?DEFINES_/
        QUESTION = 'tools.collection_defines'
        TITLE = 'Give tools each test’s own defines?'
        REASON = 'the defines collections are gone; each test executable’s defines are given as a numbered argument'
        CONTEXT = ['0.31’s COLLECTION_DEFINES_* and DEFINES_*_PREPROCESS no longer exist. Left as is, ' \
                   'the constant’s name itself reaches the command line, as in -DCOLLECTION_DEFINES_TEST_AND_VENDOR.'].freeze

        private

        def left(plan, match)
          action = match.slot.nil? ? 'Replace it with the defines this tool needs.' : "Replace it with `#{match.replacement}`."
          plan.warning( match.path, "#{KeyPath.render( match.path )}  #{plan.token( match.argument )} left as is",
                        reason: 'the constant no longer exists, so its name reaches the command line as written', action: action )
        end
      end

      # T3: 0.31 evaluated a whole argument written `{…}` as Ruby. 1.0.0 passes it on as written.
      class T3 < Rule
        ID = 'T3'
        PATTERN = /\A\{.+\}\z/m

        def apply(plan)
          ToolScan.tools( plan ).each do |name, tool|
            entries( name, tool ).each { |path, text| report( plan, path, text ) }
          end
        end

        private

        def entries(name, tool)
          texts = [[[ToolScan::TOOLS, name, :executable], tool[:executable]]]
          texts += ToolScan.arguments( tool ).flat_map { |index, argument| texts_of( [ToolScan::TOOLS, name, :arguments, index], argument ) }
          return texts.select { |_path, text| text.is_a?( String ) && text.match?( PATTERN ) }
        end

        # An argument's text, or each value of a substitution argument
        def texts_of(path, argument)
          return [[path, argument]] unless argument.is_a?( Hash )

          return argument.flat_map { |key, values| Array( values ).map { |value| [path + [key], value] } }
        end

        def report(plan, path, text)
          plan.warning( path, "`#{text}` is no longer evaluated as Ruby",
                        reason: 'whole-argument `{…}` evaluation was removed in 1.0.0, so the text reaches the command line as written',
                        action: "Rewrite it as inline Ruby `\#{…}` (run with --ruby-replacement) or as a literal value." )
        end
      end
    end
  end
end
