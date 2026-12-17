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

    # 1.2.0's changes to build configuration: flags, preprocessing, and CMock
    module Build

      # -P and --no-line-commands strip the line markers test preprocessing reads. Ceedling
      # refuses them in test preprocessing flags and preprocessor tools since 1.2.0.
      class S12_1 < Rule
        ID = 'S12-1'
        OPTIONS = ['-P', '--no-line-commands'].freeze
        OPERATIONS = [:preprocess, :compile].freeze
        TOOLS = [:test_file_full_preprocessor, :test_file_directives_only_preprocessor].freeze

        def apply(plan)
          return unless Support.test_preprocessing?( plan )

          lists = suppressing_lists( plan )
          return if lists.empty?

          plan.decide( question( plan, lists ) ) do |remove|
            lists.each { |path, list| remove ? removed( plan, path, list ) : left( plan, path, list ) }
          end
        end

        # Each list holding a suppressing entry, as [path, list]
        def suppressing_lists(plan)
          return list_paths( plan ).filter_map do |path|
            list = plan.value( path )
            next unless list.is_a?( Array ) && list.any? { |entry| suppresses?( entry ) }

            [path, list]
          end
        end

        # Flag lists of every context but :release, matcher lists included, and tool arguments
        def list_paths(plan)
          flags = plan.value( [:flags], {} )
          contexts = flags.is_a?( Hash ) ? flags.keys - [:release] : []
          paths = contexts.product( OPERATIONS ).flat_map { |context, op| matcher_lists( plan, [:flags, context, op] ) }
          return paths + TOOLS.map { |tool| [:tools, tool, :arguments] }
        end

        def matcher_lists(plan, path)
          value = plan.value( path )
          return value.keys.map { |matcher| path + [matcher] } if value.is_a?( Hash )

          return [path]
        end

        def suppresses?(entry)
          return entry.is_a?( String ) && stripped( entry ) != entry.split( ' ' ).join( ' ' )
        end

        # The entry without the suppressing options, which -Wp, may also carry
        def stripped(entry)
          tokens = entry.split( ' ' ).map do |token|
            next without_wp_options( token ) if token.start_with?( '-Wp,' )

            OPTIONS.include?( token ) ? nil : token
          end
          return tokens.compact.join( ' ' )
        end

        def without_wp_options(token)
          options = token.split( ',' ).drop( 1 ) - OPTIONS
          return options.empty? ? nil : (['-Wp'] + options).join( ',' )
        end

        def removed(plan, path, list)
          kept = list.map { |entry| suppresses?( entry ) ? stripped( entry ) : entry }.reject { |entry| entry == '' }
          return plan.rewrite( path, kept, reason: 'test preprocessing reads the line markers it suppresses' ) if kept.empty?

          list.each_with_index.reverse_each do |entry, index|
            next unless suppresses?( entry )

            edit( plan, path + [index], stripped( entry ) )
          end
        end

        def edit(plan, path, entry)
          reason = 'test preprocessing reads the line markers it suppresses'
          return plan.remove( path, reason: reason ) if entry.empty?

          plan.rewrite( path, entry, reason: reason )
        end

        def left(plan, path, list)
          list.each_with_index do |entry, index|
            next unless suppresses?( entry )

            plan.warning( path + [index], "#{KeyPath.render( path + [index] )} #{plan.token( entry )} left as is",
                          reason: 'Ceedling refuses -P and --no-line-commands while test preprocessing is on',
                          action: 'Remove -P and --no-line-commands from test preprocessing flags and preprocessor tools.' )
          end
        end

        def question(plan, lists)
          return Interview::Confirm.new(
            id: 'flags.line_markers', title: 'Remove -P and --no-line-commands from test preprocessing?',
            context: lists.map { |path, _list| plan.locate( path ) } +
                     ['Test preprocessing reads the line markers these options strip. Since 1.2.0 Ceedling',
                      'refuses them wherever they reach it, instead of quietly missing #includes and tests.'],
            default: true, safe_default: false )
        end
      end

      # Ceedling has only ever preprocessed tests. 1.2.0 began warning of release
      # preprocessing flags, which are never used.
      class S12_2 < Rule
        ID = 'S12-2'
        PATH = [:flags, :release, :preprocess].freeze

        def apply(plan)
          return unless plan.present?( PATH ) || plan.indirect?( PATH )

          plan.warning( PATH, "#{KeyPath.render( PATH )} is never used", reason: 'only test builds are preprocessed',
                        action: 'Remove :flags ↳ :release ↳ :preprocess.' )
        end
      end

      # A mock included through a folder is named by that folder since 1.2.0
      class S12_3 < Rule
        ID = 'S12-3'
        PATH = [:cmock, :mock_name_include_folder].freeze

        def apply(plan)
          return if plan.value( [:project, :use_mocks] ) == false || !Support.absent?( plan, PATH )

          Support.pin( plan, PATH, false, question: question, change: 'a mock included through a folder is named by that folder' )
        end

        def question
          return Interview::Confirm.new(
            id: 'cmock.mock_name_include_folder', title: 'Keep mocks named by their header alone (:cmock ↳ :mock_name_include_folder)?',
            context: ['Since 1.2.0 a mock included as "drivers/mock_uart.h" gets functions and an include guard',
                      'named by its folder (drivers_mock_uart_Init()). Generated runners call the new names, so',
                      'only tests calling a mock\'s Init(), Verify(), or Destroy() directly need this pinned.'],
            default: false, safe_default: false )
        end
      end

      RULES = [S12_1, S12_2, S12_3].freeze
    end
  end
end
