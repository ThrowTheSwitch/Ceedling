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
    module Plugins
      GCOV = :gcov

      # K7: :html_report, :html_report_type and :xml_report are report types in :reports now
      class K7 < Rule
        ID = 'K7'
        KEYS = %i[html_report html_report_type xml_report].freeze
        REASON = 'coverage reports are chosen by type in :gcov ↳ :reports now'

        def apply(plan)
          # A key with no text of its own is reported unmigrated, and left out
          present = KEYS.select { |key| RuleKit.where( plan, [GCOV, key], 'Change' ) { true } == true }
          return if present.empty?

          wanted = reports( plan )
          plan.value( [GCOV, :reports] ).is_a?( Array ) ? merged( plan, wanted, present ) : replaced( plan, wanted, present )
        end

        private

        # 0.31 made one HTML report, detailed if asked for, and a Cobertura report on request
        def reports(plan)
          type = plan.value( [GCOV, :html_report_type] ).to_s.downcase
          html = plan.value( [GCOV, :html_report] ) == true || %w[basic detailed].include?( type )
          reports = []
          reports << (type == 'detailed' ? 'HtmlDetailed' : 'HtmlBasic') if html
          reports << 'Cobertura' if plan.value( [GCOV, :xml_report] ) == true
          return reports
        end

        def merged(plan, wanted, present)
          existing = plan.value( [GCOV, :reports] )
          missing = wanted - existing.map( &:to_s )
          plan.rewrite( [GCOV, :reports], existing + missing, reason: REASON ) unless missing.empty?
          present.each { |key| plan.remove( [GCOV, key], reason: REASON ) }
        end

        # The first old key is rewritten in place as :reports, keeping its position
        def replaced(plan, wanted, present)
          return present.each { |key| plan.remove( [GCOV, key], reason: REASON ) } if wanted.empty?

          first, *rest = present
          plan.restructure( [GCOV, first], wanted, new_key: :reports, reason: REASON )
          rest.each { |key| plan.remove( [GCOV, key], reason: REASON ) }
        end
      end

      # PIN for K7: 0.31 made an HtmlBasic report when no report type was set. 1.0.0 makes none.
      class K7Default < Rule
        ID = 'K7.default'

        def apply(plan)
          return unless plan.context.era == '0.31' && Plugins.enabled( plan ).include?( 'gcov' ) && unset?( plan )

          plan.decide( question ) do |pin|
            next Additions.add( plan, { [GCOV, :reports] => ['HtmlBasic'] }, reason: '0.31 made this report when none was chosen' ) if pin

            plan.notice( [:plugins], 'gcov makes no coverage reports unless :gcov ↳ :reports lists them', reason: '0.31 made an HtmlBasic report',
                         action: 'List the reports you want in :gcov ↳ :reports, such as HtmlBasic or Cobertura.' )
          end
        end

        # No report type is chosen, in any way 0.31 or 1.0.0 would read
        def unset?(plan)
          return false if K7::KEYS.any? { |key| plan.present?( [GCOV, key] ) }

          return !plan.present?( [GCOV, :reports] ) && !plan.indirect?( [GCOV, :reports] )
        end

        def question
          return Interview::Confirm.new(
            id: 'gcov.reports', title: 'Keep making the HtmlBasic coverage report (:gcov ↳ :reports)?',
            context: ['0.31 made an HtmlBasic coverage report when no report type was chosen. Since 1.0.0 ' \
                      'gcov makes only the reports :gcov ↳ :reports lists.'],
            default: true, safe_default: false )
        end
      end

      # K8: the Cobertura report's gcovr options are named for it now
      K8 = { xml_artifact_filename: :cobertura_artifact_filename, xml_pretty: :cobertura_pretty }.map do |old, new|
        RuleKit.rename_key( "K8.#{old}", [GCOV, :gcovr, old], new, reason: 'the Cobertura report’s options are named for it now' )
      end

      # K9: removed with no direct replacement
      K9 = %i[abort_on_uncovered uncovered_ignore_list].map do |key|
        RuleKit.rule( "K9.#{key}" ) do |plan|
          next unless plan.present?( [GCOV, key] ) || plan.indirect?( [GCOV, key] )

          plan.warning( [GCOV, key], "#{KeyPath.render( [GCOV, key] )} is no longer supported", reason: 'it was removed in 1.0.0',
                        action: 'Remove it. :gcov ↳ :gcovr ↳ :fail_under_line (and the other :fail_under_* options) fail a build ' \
                                'on low coverage, and :gcov ↳ :untested_sources reports sources no test covers.' )
        end
      end

      # K10: 0.31 made reports only when `ceedling utils:gcov` ran. 1.0.0 makes them after every
      # gcov: build unless :report_task is TRUE, which offers `ceedling report:gcov` instead.
      class K10 < Rule
        ID = 'K10'
        PATH = [GCOV, :report_task].freeze

        def apply(plan)
          return unless plan.context.era == '0.31' && Plugins.enabled( plan ).include?( 'gcov' )
          return if plan.present?( PATH ) || plan.indirect?( PATH )

          plan.decide( question ) { |pin| pin ? pinned( plan ) : automatic( plan ) }
        end

        private

        def question
          return Interview::Confirm.new(
            id: 'gcov.report_task', title: 'Keep making coverage reports only on request (:gcov ↳ :report_task)?',
            context: ['0.31 made coverage reports only when `ceedling utils:gcov` ran. Since 1.0.0 they are made ' \
                      'after every gcov: build, unless :report_task is TRUE, which offers `ceedling report:gcov` instead.'],
            default: true, safe_default: false )
        end

        def pinned(plan)
          Additions.add( plan, { PATH => true }, reason: '0.31 made reports only on request' )
          plan.notice( PATH, '`ceedling utils:gcov` is `ceedling report:gcov` now', action: 'Replace `utils:gcov` with `report:gcov` in scripts.' )
        end

        def automatic(plan)
          plan.notice( [:plugins], 'Coverage reports are now made after every gcov: build', reason: '`ceedling utils:gcov` is gone',
                       action: 'Remove `utils:gcov` from scripts, or set :gcov ↳ :report_task ⇒ TRUE and run `report:gcov` instead.' )
        end
      end

      # K11: gcov's tools were renamed. 0.31's :gcov_report made the summary, a name 1.0.0 gives
      # to another tool, so it is renamed first, and only when the file is surely from 0.31.
      module GcovTools
        RENAMES = [[:gcov_report, :gcov_summary], [:gcov_gcov_post_report, :gcov_report],
                   [:gcov_gcovr_post_report, :gcov_gcovr_report], [:gcov_reportgenerator_post_report, :gcov_reportgenerator_report]].freeze

        RULES = RENAMES.map do |old, new|
          rename = RuleKit.rename_key( "K11.#{old}", [:tools, old], new, reason: 'gcov’s tools were renamed in 1.0.0' )
          next rename unless old == :gcov_report

          RuleKit.rule( "K11.#{old}" ) do |plan|
            next rename.new.apply( plan ) if plan.context.era == '0.31' || RENAMES.drop( 1 ).any? { |name, _| plan.present?( [:tools, name] ) }
            next unless plan.present?( [:tools, old] )

            plan.notice( [:tools, old], ':tools ↳ :gcov_report may be 0.31’s summary tool', reason: 'since 1.0.0 that tool is :gcov_summary',
                         action: 'If it runs `gcov -n` for the summary, rename it :gcov_summary.' )
          end
        end
      end

      GCOV_RULES = [K7, K7Default, *K8, *K9, K10, *GcovTools::RULES].freeze
    end
  end
end
