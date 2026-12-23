# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

module ParallelSpecs

  # One suite's results, put together from what each worker reported.
  #
  # A worker that dies leaves nothing behind, and a passing remainder would hide that. So
  # the report compares what ran with what should have: every unit, which is a spec file or
  # a contract row, runs in exactly one worker. Anything else is a problem, and a report
  # with problems never passes.
  class Report

    SLOWEST = 10
    OUTSIDE = 'errors_outside_of_examples_count'.freeze
    COUNTS  = ['example_count', 'failure_count', 'pending_count', OUTSIDE].freeze

    # `workers` maps each worker's name to its parsed RSpec JSON, or nil when it left none.
    # `seconds` maps units to their run times, and `wall` is the whole run's. `clean_exit`
    # is whether every command that ran the workers succeeded.
    def initialize(suite, workers:, seconds:, wall:, clean_exit:)
      @suite   = suite
      @workers = workers
      @seconds = seconds
      @wall    = wall
      @clean   = clean_exit
    end

    def pass?
      return problems.empty? && failures.zero?
    end

    # Why the results cannot stand for the whole suite, one sentence each
    def problems
      return @problems ||= (silent + unrun + repeated + unknown).then { |found| found + unexplained( found ) }
    end

    # What failed, one line each: every failing example, then each worker with errors
    # outside its examples, such as a file that does not load
    def failed
      bad = examples.values.flatten( 1 ).select { |example| example['status'] == 'failed' }
      return bad.map { |example| "#{example['id']} #{example['full_description']}" } + outside
    end

    # RSpec's own JSON shape, as a serial run of the suite would have written it
    def merged
      return {
        'version'      => results.values.map { |result| result['version'] }.first,
        'messages'     => problems,
        'examples'     => examples.values.flatten( 1 ),
        'summary'      => totals,
        'summary_line' => summary_line
      }
    end

    def summary_line
      return "#{total( 'example_count' )} examples, #{failures} failures, #{total( 'pending_count' )} pending"
    end

    # Where the time went. `balance` is the average worker's time over the longest's: 1.0
    # means they all finished together.
    def metrics
      return {
        'suite'   => @suite.name,
        'wall'    => @wall.round( 1 ),
        'work'    => workers.sum { |worker| worker['seconds'] }.round( 1 ),
        'balance' => balance,
        'workers' => workers,
        'slowest' => slowest
      }
    end

    private

    def results
      return @workers.compact
    end

    def examples
      return @examples ||= results.transform_values { |result| result['examples'] }
    end

    def total(key)
      return results.values.sum { |result| result['summary'][key].to_i }
    end

    # Each problem counts as an error outside the examples, which the CI summary reports
    # as a failure
    def totals
      counts = COUNTS.to_h { |key| [key, total( key )] }
      counts[OUTSIDE] += problems.size
      return counts.merge( 'duration' => @wall )
    end

    def workers
      return results.map do |name, result|
        { 'name' => name, 'seconds' => result['summary']['duration'].round( 1 ), 'examples' => result['summary']['example_count'] }
      end
    end

    # Specs that ran alone say nothing about how well the rest were divided
    def balance
      times = workers.reject { |worker| worker['name'] == 'serial' }.map { |worker| worker['seconds'] }
      return times.sum.zero? ? nil : (times.sum / times.size / times.max).round( 2 )
    end

    def slowest
      return @seconds.sort_by { |unit, seconds| [-seconds, unit] }.first( SLOWEST ).map do |unit, seconds|
        { 'unit' => unit, 'seconds' => seconds.round( 1 ) }
      end
    end

    def failures
      return total( 'failure_count' ) + total( OUTSIDE )
    end

    # The workers that ran each unit
    def ran
      return @ran ||= examples.each_with_object( {} ) do |(name, list), ran|
        list.map { |example| @suite.unit( example ) }.uniq.each { |unit| (ran[unit] ||= []) << name }
      end
    end

    # RSpec fails its command for a failing example, so only a failure that nothing else
    # accounts for is a problem of its own: a crash after the results were written.
    def unexplained(found)
      return [] if @clean || found.any? || failures.positive?

      return ['a worker exited with an error, though every example it reported passed']
    end

    def outside
      bad = results.select { |_, result| result['summary'][OUTSIDE].to_i.positive? }
      return bad.map { |name, result| "#{name} had errors outside its examples: #{result['summary'][OUTSIDE]}" }
    end

    def silent
      return (@workers.keys - results.keys).map { |name| "#{name} left no results" }
    end

    def unrun
      return (@suite.units - ran.keys).map { |unit| "#{unit} never ran" }
    end

    def repeated
      return ran.select { |_, names| names.size > 1 }.map { |unit, names| "#{unit} ran in #{names.join( ' and ' )}" }
    end

    def unknown
      return (ran.keys - @suite.units).map { |unit| "#{unit} ran but is not part of the suite" }
    end

  end

end
