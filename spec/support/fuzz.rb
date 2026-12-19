# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The settings of one seeded fuzz group, and the label its failures carry.
#
# A fuzz group draws random but repeatable inputs. Two variables name its seed and its
# run count, each with a default sized so the unit tier stays fast. A developer sets
# them to try other inputs, or many more of them in a stress run. A failure names the
# seed, the run and the variables that repeat it. See spec/README.md, "Fuzzing".
class Fuzz

  attr_reader :seed, :runs

  def initialize(seed_var:, seed:, runs_var:, runs:, env: ENV)
    @seed_var = seed_var
    @runs_var = runs_var
    @seed     = Fuzz.integer( env, seed_var, seed )
    @runs     = Fuzz.integer( env, runs_var, runs )

    raise ArgumentError, "#{runs_var} must be at least 1, not #{@runs}" if @runs < 1
  end

  # A generator starting the group's sequence afresh
  def random
    return Random.new( @seed )
  end

  # Runs the block once per run, numbered from 1. A failed run raises with its label: a
  # failed expectation, a double's failed expectation, or any other error. A failure that
  # gathers several, as `aggregate_failures` does, keeps RSpec's own message.
  def each_run
    (1..@runs).each do |run|
      yield run
    rescue RSpec::Expectations::ExpectationNotMetError, RSpec::Mocks::MockExpectationError, StandardError => e
      raise e.exception( "#{label( run )}: #{e.message}" )
    end
  end

  # The seed, the run, and both variables, since a stress run raises the run count too
  def label(run = nil)
    at = run.nil? ? '' : ", run #{run} of #{@runs}"
    return "Fuzz seed #{@seed}#{at} (#{@seed_var}=#{@seed} #{@runs_var}=#{@runs} repeat it)"
  end

  # A whole number from the named variable, or the default when it is unset
  def self.integer(env, name, default)
    text = env.fetch( name, default.to_s )
    return Integer( text, 10 )
  rescue ArgumentError, TypeError
    raise ArgumentError, "#{name} must be a whole number, not #{text.inspect}"
  end

end
