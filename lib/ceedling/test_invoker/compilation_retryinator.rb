# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'ceedling/constants'
require 'ceedling/exceptions'

# Compiles one object by the first of a list of attempts that works.
#
# A caller that knows more than one way to compile a file lists them in the order to try.
# This class runs them, and decides which failure stands. Only a failure that stands sets the
# command's exit status, so a repaired compile leaves a passing build passing.
#
# It knows nothing of why a caller would try again. The caller owns the choice of attempts,
# the files on disk they need, and what becomes of the failure. The class keeps no state, so
# one instance serves every compilation thread.
class CompilationRetryinator

  # One way to compile a file. `changes` are the compile arguments that differ from the
  # caller's own, and `verbosity` is that of the attempt's progress line.
  Attempt = Struct.new( :name, :changes, :verbosity, keyword_init: true ) do
    def initialize(name:, changes: {}, verbosity: Verbosity::NORMAL)
      super
    end
  end

  # `attempt` compiled, or is nil. `failure` stands when none compiled, and is otherwise nil.
  # `failures` holds every failed attempt's, in order, even when a later attempt compiled.
  Result = Struct.new( :attempt, :failure, :failures, keyword_init: true )

  constructor :generator

  # Runs `attempts` in turn, up to the first that compiles.
  #
  # `arg_hash` holds the arguments of Generator#generate_object_file_c. `attempts` is anything
  # with `each`. It is read one attempt at a time and never past the one that compiles, so an
  # Enumerator can work out an attempt from what the last left on disk. The first failure
  # stands when none compiles, unless `report` names another attempt that ran.
  #
  # `final` tells, given a failure, whether it leaves nothing to learn from another attempt. Such a
  # failure ends the list and stands.
  def compile(arg_hash, attempts, report: nil, final: nil)
    attempt, failed = run( arg_hash, attempts, final )
    failures = failed.map( &:last )
    return Result.new( attempt: attempt, failures: failures ) if attempt

    # Without this, an empty list would return no attempt and no failure
    raise ::ArgumentError, "No attempts to compile #{arg_hash[:source]}" if failed.empty?

    _, standing = failed.assoc( report ) || failed.first
    standing = failures.last if final&.call( failures.last )
    record( standing )
    return Result.new( failure: standing, failures: failures )
  end

  ### Private ###

  private

  # The first attempt that compiles, or nil, and each that failed as `[name, failure]`
  def run(arg_hash, attempts, final)
    failed = []

    attempts.each do |attempt|
      failure = failure_of( arg_hash, attempt )
      return attempt, failed if failure.nil?

      failed << [attempt.name, failure]
      break if final&.call( failure )
    end

    return nil, failed
  end

  # The attempt's failure, or nil when it compiles
  def failure_of(arg_hash, attempt)
    @generator.generate_object_file_c( **arg_hash, **attempt.changes, verbosity: attempt.verbosity, record_failure: false )
    return nil
  rescue ShellException => e
    return e
  end

  # Sets the exit status Ceedling ends with, which every thread shares. A process that a signal
  # ended, or that never started, has none to give, and must not clear another compile's.
  def record(failure)
    exit_code = failure.shell_result[:exit_code]
    $exit_code = exit_code unless exit_code.nil?
  end

end
