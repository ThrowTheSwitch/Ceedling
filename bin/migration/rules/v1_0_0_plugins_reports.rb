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

      # 0.31's test report plugins, superseded by one report_tests_log_factory plugin
      module Reports
        FACTORY = :report_tests_log_factory

        Report = Struct.new( :plugin, :report, :old_default, :new_default, keyword_init: true ) do
          def section = plugin.to_sym
          def filename_path = [FACTORY, report, :filename]
        end

        # xml_tests_report wrote CppUnit XML, which the factory calls cppunit
        REPORTS = [
          Report.new( plugin: 'json_tests_report', report: :json, old_default: 'report.json', new_default: 'tests_report.json' ),
          Report.new( plugin: 'junit_tests_report', report: :junit, old_default: 'report.xml', new_default: 'junit_tests_report.xml' ),
          Report.new( plugin: 'xml_tests_report', report: :cppunit, old_default: 'report.xml', new_default: 'cppunit_tests_report.xml' )
        ].freeze

        # A pre-1.0 plugin the factory also replaced, with no report of its own to map
        OTHERS = ['test_suite_reporter'].freeze

        def self.by_plugin(name)
          return REPORTS.find { |report| report.plugin == name.to_s }
        end

        # The old report plugins enabled, in list order
        def self.enabled(plan)
          return Plugins.enabled( plan ).filter_map { |name| by_plugin( name ) }
        end
      end

      # K3: an old plugin's :artifact_filename is the factory report's :filename
      K3_FILENAMES = Reports::REPORTS.map do |report|
        RuleKit.move( "K3.#{report.report}", [report.section, :artifact_filename], report.filename_path,
                      reason: 'the log factory names each report’s file with :filename' )
      end

      # K3: reports are always written beneath build/artifacts/<context>/ now
      K3_PATHS = Reports::REPORTS.map do |report|
        RuleKit.rule( "K3.#{report.report}.path" ) do |plan|
          next unless plan.present?( [report.section, :path] )

          plan.warning( [report.section, :path], "#{KeyPath.render( [report.section, :path] )} is no longer used",
                        reason: 'reports are always written beneath the build’s artifacts directory now',
                        action: "Remove #{KeyPath.render( [report.section] )}, and copy the report in a post-build step if it is needed elsewhere." )
        end
      end

      # K3: the factory's default filenames differ from the old plugins'. Keeping the old ones
      # spares anything that reads the reports from changing. junit and xml both defaulted to
      # report.xml, so only junit's is kept when both were on.
      class K3 < Rule
        ID = 'K3'

        def apply(plan)
          defaulted = Reports.enabled( plan ).reject { |report| plan.present?( report.filename_path ) || plan.present?( [report.section, :artifact_filename] ) }
          return if defaulted.empty?

          plan.decide( question( defaulted ) ) { |keep| keep ? kept( plan, defaulted ) : renamed( plan, defaulted ) }
        end

        private

        def question(defaulted)
          return Interview::Confirm.new(
            id: 'plugins.report_filenames', title: 'Keep the old test report filenames?',
            context: defaulted.map { |report| "#{report.plugin} wrote #{report.old_default}; now #{report.new_default}" } +
                     ['Keeping them spares anything that reads the reports from changing.'],
            default: true, safe_default: false )
        end

        def kept(plan, defaulted)
          pinned = defaulted.reject { |report| report.report == :cppunit && defaulted.any? { |other| other.report == :junit } }
          additions = pinned.to_h { |report| [report.filename_path, report.old_default] }
          Additions.add( plan, additions, reason: 'keeps the filename the old plugin wrote' )
          renamed( plan, defaulted - pinned )
        end

        def renamed(plan, reports)
          reports.each do |report|
            plan.notice( Plugins::ENABLED, "#{report.plugin}’s report is now written as #{report.new_default}",
                         reason: "it was #{report.old_default}",
                         action: "Update anything that reads #{report.old_default}, or set #{KeyPath.render( report.filename_path )}." )
          end
        end
      end

      # K2: json_tests_report, junit_tests_report and xml_tests_report are one plugin now,
      # which writes the reports :report_tests_log_factory ↳ :reports names
      class K2 < Rule
        ID = 'K2'
        REASON = 'the test report plugins were combined into report_tests_log_factory'

        def apply(plan)
          names = Plugins.enabled( plan )
          return unless names.any? { |name| old?( name ) }

          reports = Reports.enabled( plan ).map { |report| report.report.to_s }
          enabled( plan, names.include?( Reports::FACTORY.to_s ) )
          listed( plan, reports ) unless reports.empty?
        end

        private

        def old?(name)
          return !Reports.by_plugin( name ).nil? || Reports::OTHERS.include?( name.to_s )
        end

        # The first old plugin becomes the factory; the rest go
        def enabled(plan, factory)
          Lists.edit( plan, Plugins::ENABLED, reason: REASON, label: 'RENAMED' ) do |name|
            next nil unless old?( name )
            next Lists::REMOVE if factory

            factory = true
            Reports::FACTORY.to_s
          end
        end

        def listed(plan, reports)
          path = [Reports::FACTORY, :reports]
          existing = plan.value( path )
          return Additions.add( plan, { path => reports }, reason: REASON ) unless existing.is_a?( Array )

          missing = reports - existing.map( &:to_s )
          plan.rewrite( path, existing + missing, reason: REASON ) unless missing.empty?
        end
      end

      REPORT_RULES = [*K3_FILENAMES, *K3_PATHS, K3, K2].freeze
    end
  end
end
