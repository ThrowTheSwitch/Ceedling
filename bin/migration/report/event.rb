# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/document/key_path'

module Migration

  # Everything the migration reports is an Event: one line of the log, one count in the
  # summary, and, when it carries `action` text, one item the user must see to.
  #
  #  - label:     what happened (see Labels), e.g. 'RENAMED' or 'UNMIGRATED'
  #  - decision:  :answered or :defaulted when an interview question decided it, which the
  #               log shows as DECIDED or DEFAULTED in place of the label
  #  - changed:   whether the configuration's text changed
  #  - lines:     [first, last] 1-based lines of the original file, or nil for text the
  #               migration itself added earlier in the run
  #  - path:      the key path concerned; target_path is where a moved entry went
  #  - change:    what happened, briefly; reason: why (optional)
  #  - action:    what the user still has to do (optional)
  #  - dropped / relocated: comments removed, or moved above a regenerated block, as
  #               [1-based original line or nil, comment] pairs
  Event = Struct.new( :label, :decision, :changed, :lines, :path, :target_path, :change, :reason, :action,
                      :rule, :step, :dropped, :relocated, keyword_init: true ) do

    def display_label
      return 'DECIDED' if decision == :answered
      return 'DEFAULTED' if decision == :defaulted

      return label
    end

    def action?
      return !action.nil? && !action.empty?
    end

    def first_line
      return lines&.first
    end

    def key_path
      return KeyPath.render( path || [] )
    end
  end
end
