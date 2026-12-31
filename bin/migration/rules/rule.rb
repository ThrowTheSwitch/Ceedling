# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module Migration

  # One migration: a single configuration change Ceedling made in one release, applied to
  # a document through a Plan. A rule names itself with an ID constant (as the migration
  # catalog does, e.g. 'P1') and does its work in #apply.
  #
  # Rules must be idempotent: a rule that finds nothing of the old configuration does
  # nothing. That is what makes running a step on a file that has already been migrated,
  # or whose age was misjudged, harmless.
  class Rule
    def self.id
      return const_get( :ID )
    end

    def apply(_plan)
      raise NotImplementedError.new( "#{self.class} must implement #apply" )
    end
  end

  # The rules for one Ceedling release, applied in order. `version` names the release that
  # made the changes, so a 1.0.0 step upgrades configuration from before 1.0.0.
  Step = Struct.new( :version, :rules )
end
