# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/report/event_format'
require 'migration/document/key_path'
require 'migration/file_graph'

module Migration

  # The summary's figures, each as the text after its glyph and name
  module Metrics
    CHANGE_WORDS = { 'RENAMED' => 'renamed', 'REWRITTEN' => 'rewritten', 'MOVED' => 'moved', 'REMOVED' => 'removed',
                     'RESTRUCTURED' => 'restructured', 'ADDED' => 'added' }.freeze

    def self.era(report)
      era = report.era
      return 'not detected' if era.nil?

      name = era.era.nil? ? 'unknown' : "Ceedling #{era.era}.x"
      hint = era.hint.nil? ? '' : "; :ceedling_version #{era.hint_disagrees? ? 'disagrees' : 'agrees'}"
      return "#{name} (#{era.source}#{hint})   Target: #{report.target_version}"
    end

    def self.sections(report)
      keys = report.events.flat_map { |event| [event.path, event.target_path] }.compact.reject( &:empty? ).map( &:first ).uniq
      return '<none>' if keys.empty?

      return "#{keys.map { |key| KeyPath.render( [key] ) }.join( ', ' )} (#{keys.length})"
    end

    def self.changes(report)
      changes = report.changes
      parts = CHANGE_WORDS.filter_map do |label, word|
        count = changes.count { |event| event.label == label }
        count.zero? ? nil : "#{count} #{word}"
      end
      return parts.empty? ? changes.length.to_s : "#{changes.length} — #{parts.join( ' · ' )}"
    end

    def self.decisions(report)
      answered = report.events.count { |event| event.decision == :answered }
      defaulted = report.events.count { |event| event.decision == :defaulted }
      return "#{answered} answered · #{defaulted} defaulted"
    end

    def self.comments(report)
      relocated = report.events.sum { |event| (event.relocated || []).length }
      dropped = report.events.flat_map { |event| event.dropped || [] }
      return "#{relocated} relocated · #{dropped.length} dropped#{EventFormat.lines_note( dropped.filter_map( &:first ) )}"
    end

    def self.unmigrated(report)
      events = report.events.select { |event| event.label == 'UNMIGRATED' }
      return "#{events.length}#{EventFormat.lines_note( events.filter_map( &:first_line ).uniq )}"
    end

    def self.verification(report)
      return 'not reached' if report.migrated.nil?

      structure = report.verified? ? '✅' : '❌'
      return "re-parse #{structure} · structure #{structure} · ceedling check #{check( report.check )}"
    end

    def self.check(check)
      return 'not run' if check.nil?
      return "not run (#{check.reason})" if check.status == :not_run

      mark = check.passed? ? '✅' : "⚠️ (#{check.problems.length} problem#{check.problems.length == 1 ? '' : 's'})"
      replacement = check.ruby_replacement ? ', with --ruby-replacement' : ''
      return "#{mark} (tool executables not checked#{replacement})"
    end

    def self.output(report)
      return "written ⏩️ #{report.output}" if report.written
      return 'not written (dry run)' if report.dry_run && !report.failed?

      return 'not written'
    end

    # What became of the mixin files the configuration enables, or nil when it enables none
    def self.referenced(report)
      return report.references.map { |text, fate| "#{text} #{fate}" }.join( ' · ' ) if report.followed

      count = report.migrated.nil? ? 0 : FileGraph.references( report.migrated.data, '.' ).length
      return nil if count.zero?

      return "#{count} mixin file#{count == 1 ? '' : 's'} not migrated (use --follow)"
    end

    private_class_method :check
  end
end
