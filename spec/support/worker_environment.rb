# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The variables that mark a process as one of several parallel spec workers.
#
# parallel_tests sets them for each worker, and every process a worker starts inherits
# them. SimpleCov changes how it records when it sees them, and prints a notice. A
# Ceedling under test runs without them, so it runs as it would for a user.
module WorkerEnvironment

  NAMES = %w[TEST_ENV_NUMBER PARALLEL_TEST_GROUPS PARALLEL_PID_FILE].freeze

  # The changes that take them out of a child's environment, none in a serial run. A nil
  # value unsets a variable, both for `ENV.update` and for a spawned process.
  def self.removals(env = ENV)
    return NAMES.select { |name| env.key?( name ) }.to_h { |name| [name, nil] }
  end

end
