# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================


require 'migration/rules/v1_1_0'
require 'migration/rules/v1_2_0_build'
require 'migration/rules/v1_2_0_plugins'
require 'migration/rules/v1_2_0_checks'

module Migration

  # Configuration changes Ceedling 1.2.0 made.
  #
  # A 1.1 file starts here, so the rules for what 1.1's patch releases began refusing run
  # again first. Each does nothing to a file an earlier step already fixed.
  module V1_2_0
    LATE_1_1 = [V1_1_0::S11_3, V1_1_0::S11_6].freeze

    RULES = [*LATE_1_1, *Build::RULES, *Plugins::RULES, *Checks::RULES].freeze
  end
end
