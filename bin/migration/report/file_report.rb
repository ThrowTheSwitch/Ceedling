# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


module Migration

  # Everything known about one file's migration, gathered as the run goes so the summary
  # can be printed whatever point the run reached.
  #  - input, output: file paths; output is nil until planned
  #  - era:      the SourceEra, once detected
  #  - events:   every Event, in the order produced
  #  - original, migrated: ConfigDocuments before and after, once built
  #  - check:    the CheckResult, once run
  #  - failure:  the message of the error or abort that ended the run, or nil
  #  - aborted:  true when the user ended the run
  #  - written:  true once the output file was written
  #  - origins:  each migrated line's original line number (nil for added lines)
  #  - references: [text, what became of it] for each file :mixins ↳ :enabled names
  #  - followed: true when --follow migrated those files too
  FileReport = Struct.new( :input, :output, :era, :target_version, :events, :original, :migrated, :origins, :check,
                           :failure, :aborted, :written, :dry_run, :references, :followed, keyword_init: true ) do

    def initialize(**fields)
      super( events: [], aborted: false, written: false, dry_run: false, references: [], followed: false, **fields )
    end

    def failed?
      return !failure.nil?
    end

    # True once the migrated text re-parsed and matched the data its rules declared
    def verified?
      return !migrated.nil? && !failed?
    end

    # Events the user must see to, in original line order (file-wide ones last)
    def actions
      return events.select( &:action? ).each_with_index.sort_by { |event, i| [event.first_line || Float::INFINITY, i] }.map( &:first )
    end

    # Events with one of `labels`, counting those logged only with --verbose when `verbose`
    def count(*labels, verbose: true)
      return events.count { |event| labels.include?( event.label ) && (verbose || !event.verbose) }
    end

    def changes
      return events.select( &:changed )
    end
  end
end
