# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


module Migration

  # How likely the migrated file is to be ready to use, from the worst condition present.
  # The statement speaks of likelihood, never certainty, and ends with what is left to do.
  module Confidence
    GLYPHS = { green: '🟢', yellow: '🟡', orange: '🟠', red: '🔴' }.freeze

    UNFINISHED = %w[UNMIGRATED WARNING SKIPPED].freeze

    # `failure` is the first error's message when the run failed or was aborted
    def self.tier(events:, check:, failure: nil)
      return :red if !failure.nil? || events.any? { |event| event.label == 'ERROR' }
      return :orange if unfinished?( events, check )
      return :yellow if events.any?( &:action? )

      return :green
    end

    def self.unfinished?(events, check)
      return true if !check.nil? && check.status == :problems

      # A WARNING decided by an interview still leaves what Ceedling is likely to refuse
      return events.any? { |event| UNFINISHED.include?( event.display_label ) || event.label == 'WARNING' }
    end

    # One sentence on the file at `path`, the result planned (or the input, when no result
    # was planned), in the conditional for a dry run
    def self.statement(tier, path:, actions:, failure: nil, dry_run: false, planned: true)
      return "#{GLYPHS[:red]} #{path} #{planned ? 'was not written' : 'could not be migrated'}. #{failure}".rstrip if tier == :red

      text = "#{GLYPHS[tier]} #{path} #{sentence( tier, actions, dry_run )}"
      return dry_run ? "#{text} (dry run: nothing written)" : text
    end

    def self.sentence(tier, actions, dry_run)
      case tier
      when :green then "#{dry_run ? 'would very likely be' : 'is very likely'} ready to use as is. " \
                       'All changes were automatic or answered, and Ceedling accepted the result.'
      when :yellow then "#{dry_run ? 'would likely be' : 'is likely'} ready to use; review #{items( actions )}. " \
                        'A few choices were made cautiously on your behalf, or need a look.'
      else "#{dry_run ? 'would probably need' : 'probably needs'} manual work before use. Some configuration could not be migrated " \
           "or may be rejected; #{actions == 1 ? 'the item above is' : "the #{actions} items above are"} yours to finish."
      end
    end

    def self.items(count)
      return count == 1 ? '1 item' : "#{count} items"
    end

    private_class_method :unfinished?, :sentence, :items
  end
end
