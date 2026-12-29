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

    # :project and the top-level keys 1.0.0 moved under a section
    module Project
      PROJECT = :project

      P1 = RuleKit.map_value( 'P1', [PROJECT, :use_test_preprocessor], { true => :all, false => :none },
                              reason: 'test preprocessing is now chosen as :none, :all, :tests, or :mocks' )

      P2 = [:use_deep_dependencies, :generate_deep_dependencies, :auto_link_deep_dependencies].map do |key|
        RuleKit.remove( "P2.#{key}", [PROJECT, key], reason: 'dependency tracking is built in now' )
      end

      P3 = RuleKit.remove( 'P3', [PROJECT, :use_preprocessor_directives], reason: 'directives-only preprocessing is chosen internally now' )

      P5 = RuleKit.remove( 'P5', [PROJECT, :debug], reason: 'debug output comes from the command line now (--verbosity, --log)' )

      P6 = RuleKit.remove( 'P6', [PROJECT, :use_auxiliary_dependencies], reason: 'no longer used' )

      P8 = RuleKit.move( 'P8', [:graceful_fail], [:test_build, :graceful_fail], reason: 'test build options live under :test_build now' )

      P9 = RuleKit.move( 'P9', [:default_tasks], [PROJECT, :default_tasks], reason: 'default tasks live under :project now' )

      # 0.31's option files merged by `ceedling options:<name>` became mixins, found in
      # :mixins ↳ :load_paths and merged with `--mixin <name>`
      class P4 < Rule
        ID = 'P4'
        PATH = [PROJECT, :options_paths].freeze
        TARGET = [:mixins, :load_paths].freeze

        def apply(plan)
          RuleKit.where( plan, PATH, 'Move' ) do
            next conflict( plan ) if plan.present?( TARGET )

            plan.decide( question( plan ) ) { |choice| choice == 'move' ? moved( plan ) : left( plan ) }
          end
        end

        def question(plan)
          return Interview::Choice.new(
            id: 'project.options_paths', title: 'Option file directories (:project ↳ :options_paths)',
            context: [plan.locate( PATH ),
                      "0.31 merged option files with `ceedling options:<name>`. Mixins replace them: the same",
                      "directories can be mixin load paths, merged with `ceedling --mixin <name>`."],
            options: [['move', 'Move them to :mixins ↳ :load_paths'], ['leave', 'Leave as is (unmigrated)']],
            default: 'move', safe_default: 'leave' )
        end

        def moved(plan)
          plan.move( PATH, TARGET, reason: 'option files are mixins now' )
          plan.notice( TARGET, 'Merge these with `--mixin <name>`', reason: 'the `options:<name>` command line task is gone',
                       action: 'Replace any `ceedling options:<name>` in scripts with `ceedling --mixin <name>`.' )
        end

        def left(plan)
          plan.unmigrated( PATH, ':project ↳ :options_paths left as is', reason: 'Ceedling no longer reads it',
                           action: 'Move these directories to :mixins ↳ :load_paths and merge files with `--mixin <name>`.' )
        end

        def conflict(plan)
          plan.unmigrated( PATH, ':project ↳ :options_paths left as is', reason: ':mixins ↳ :load_paths already exists',
                           action: 'Add these directories to :mixins ↳ :load_paths by hand, then remove :project ↳ :options_paths.' )
        end
      end

      # 0.31 enabled CException by default. 1.0.0 does not, unless CMock's :cexception
      # plugin is on. Only a 0.31 file that never set it depends on the old default.
      class P7 < Rule
        ID = 'P7'
        PATH = [PROJECT, :use_exceptions].freeze

        # A file with no :project section is a mixin or an imported file; the project file is
        # where :use_exceptions belongs, and that file is asked
        def apply(plan)
          return unless plan.present?( [PROJECT] )
          return if plan.context.era != '0.31' || plan.present?( PATH ) || plan.indirect?( PATH ) || cexception_plugin?( plan )

          plan.decide( question ) do |pin|
            next plan.add( PATH, true, reason: '0.31 enabled CException by default; 1.0.0 does not' ) if pin

            plan.notice( [PROJECT], 'CException is no longer enabled by default', reason: 'it was in 0.31',
                         action: 'If tests use CException, set :project ↳ :use_exceptions ⇒ TRUE.' )
          end
        end

        def cexception_plugin?(plan)
          return Array( plan.value( [:cmock, :plugins], [] ) ).map( &:to_s ).include?( 'cexception' )
        end

        def question
          return Interview::Confirm.new(
            id: 'project.use_exceptions', title: 'Keep CException enabled (:project ↳ :use_exceptions)?',
            context: ['0.31 enabled CException in every build unless told not to. Since 1.0.0 it is off ' \
                      'by default. Pinning TRUE keeps builds as they were.'],
            default: true, safe_default: false )
        end
      end

      RULES = [P1, *P2, P3, P4, P5, P6, P7, P8, P9].freeze
    end
  end
end
