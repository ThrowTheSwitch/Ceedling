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

  # The change that gives a worker's `bundle install` in `dir` a download cache of its own,
  # none in a serial run. Workers install at the same moment, and on Windows one cannot write
  # a file in the user's shared cache while another has it open.
  def self.bundler_cache(dir, env = ENV)
    return {} unless env.key?( 'TEST_ENV_NUMBER' )

    return { 'BUNDLE_USER_CACHE' => File.join( dir, '.bundle', 'cache' ) }
  end

  # Bundler keeps each variable it replaces under this prefix, and this value for one that
  # was not set
  KEPT  = 'BUNDLER_ORIG_'.freeze
  UNSET = 'BUNDLER_ENVIRONMENT_PRESERVER_INTENTIONALLY_NIL'.freeze

  # Set to `1` for workers whose launcher ran outside Bundler
  OUTSIDE_BUNDLER = 'CONTRACT_OUTSIDE_BUNDLER'.freeze

  # The changes that put back what Bundler replaced to start a worker. Workers start
  # through `bundle exec`, and a Ceedling under test must not load this repository's own
  # bundle because of it. There are none in a serial run, or when the whole parallel run
  # is itself under `bundle exec`, whose gems may be visible only through Bundler.
  #
  # PATH stays as it is. Bundler only adds a folder to it, and on Windows, where the name
  # is `Path`, Bundler records it as not set.
  def self.originals(env = ENV)
    return {} unless env[OUTSIDE_BUNDLER] == '1'

    kept = env.to_h.select { |name, _| name.start_with?( KEPT ) }
    back = kept.to_h { |name, value| [name.delete_prefix( KEPT ), value == UNSET ? nil : value] }
    return kept.transform_values { nil }.merge( back.reject { |name, _| name.casecmp?( 'PATH' ) } )
  end

end
