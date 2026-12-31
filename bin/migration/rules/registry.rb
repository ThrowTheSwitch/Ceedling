# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'migration/rules/rule'

module Migration

  # The version steps in order, and which of them a file of a given source era needs.
  #
  # A step's rule files are loaded only when the step is asked for, and are required here
  # and nowhere else. Every rule does nothing when the old configuration it looks for is
  # absent, so running a step a file did not need is harmless: an unknown era runs them all.
  module Registry
    V1_0_0_SECTIONS = %w[project mixins paths defines flags tools environment runner plugins].freeze

    # Each step's rule files, in the order their rules run
    STEP_FILES = {
      '1.0.0' => V1_0_0_SECTIONS.map { |name| "v1_0_0_#{name}" },
      '1.1.0' => ['v1_1_0'],
      '1.2.0' => ['v1_2_0'],
      '1.2.2' => ['v1_2_2'],
      '1.2.3' => ['v1_2_3'],
      'final' => ['final']
    }.freeze

    STEP_RULES = {
      '1.0.0' => -> { V1_0_0_SECTIONS.flat_map { |name| V1_0_0.const_get( name.capitalize )::RULES } },
      '1.1.0' => -> { V1_1_0::RULES },
      '1.2.0' => -> { V1_2_0::RULES },
      '1.2.2' => -> { V1_2_2::RULES },
      '1.2.3' => -> { V1_2_3::RULES },
      'final' => -> { Final::RULES }
    }.freeze

    # The first step each source era needs. Eras are a release's major.minor.
    FIRST_STEP = { '0.31' => '1.0.0', '1.0' => '1.1.0', '1.1' => '1.2.0', '1.2' => '1.2.2' }.freeze

    ERAS = FIRST_STEP.keys.freeze

    # Steps for `era` (nil when unknown), the final step last
    def self.steps_from(era)
      versions = STEP_FILES.keys
      first = era.nil? ? 0 : versions.index( FIRST_STEP.fetch( era ) )
      return versions[first..].map { |version| Step.new( version, rules_for( version ) ) }
    end

    def self.rules_for(version)
      STEP_FILES.fetch( version ).each { |name| require "migration/rules/#{name}" }
      return STEP_RULES.fetch( version ).call
    end
  end
end
