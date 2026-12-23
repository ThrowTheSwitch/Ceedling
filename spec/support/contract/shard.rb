# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'contract/contract'

module Contract

  # Splits the rows among parallel workers, each a process running the same spec file.
  #
  # Rows split only when CONTRACT_SPLIT_ROWS is 1, which the parallel launcher in
  # tools/parallel_specs sets. Any other run gets every row. `parallel_tests` numbers the
  # workers from 1 in TEST_ENV_NUMBER and gives their count in PARALLEL_TEST_GROUPS.
  #
  # Every worker computes the same split from the same rows, so each row runs in exactly
  # one of them.
  module Shard

    SPLIT_ENV = 'CONTRACT_SPLIT_ROWS'.freeze

    # The worker's number, or nil in a run that does not split its rows
    def self.number(env = ENV)
      return nil unless env[SPLIT_ENV] == '1'

      return Integer( env.fetch( 'TEST_ENV_NUMBER' ), 10 )
    end

    # The rows this process runs, in their given order
    def self.select(rows, platform:, env: ENV)
      worker = number( env )
      return rows if worker.nil?

      count = Integer( env.fetch( 'PARALLEL_TEST_GROUPS' ), 10 )
      raise ArgumentError, "worker #{worker} is not one of #{count}" unless worker.between?( 1, count )

      return split( rows, count, platform )[worker - 1]
    end

    # `count` lists of rows with close to equal weight. The heaviest row goes first, each
    # to the lightest list so far, and equal weights keep the rows' order.
    def self.split(rows, count, platform)
      lists   = Array.new( count ) { [] }
      weights = Array.new( count, 0 )

      rows.each_with_index.sort_by { |row, index| [-weight( row, platform ), index] }.each do |row, index|
        lightest = weights.index( weights.min )
        lists[lightest] << [row, index]
        weights[lightest] += weight( row, platform )
      end

      return lists.map { |list| list.sort_by( &:last ).map( &:first ) }
    end

    # How many times a row runs Ceedling on `platform`, which is nearly all its cost
    def self.weight(row, platform)
      return 0 unless row.platforms.include?( platform )

      return row.variants.sum do |variant|
        (variant.leg.steps || row.steps).count { |step| %w[build clobber].include?( step.kind ) }
      end
    end

    # The timings file's name, with the worker's number where the rows are split
    def self.timings_name(platform, env = ENV)
      return ['timings', platform, number( env )].compact.join( '-' ) + '.txt'
    end

    # The timings file's text: each row's seconds in the order given, then their total
    def self.timings_text(timings)
      return timings.merge( 'total' => timings.values.sum ).map { |id, seconds| format( "%-10s %7.1fs\n", id, seconds ) }.join
    end

  end

end
