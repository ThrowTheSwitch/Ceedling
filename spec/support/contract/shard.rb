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

    # `count` lists of rows with close to equal weight
    def self.split(rows, count, platform)
      return deal( rows, count ) { |row| weight( row, platform ) }
    end

    # `count` lists of items with close to equal weight, which the block gives for each.
    # The heaviest item goes first, each to the lightest list so far, and equal weights
    # keep the items' order.
    def self.deal(items, count)
      lists   = Array.new( count ) { [] }
      weights = Array.new( count, 0 )

      items.each_with_index.map { |item, index| [item, index, yield( item )] }.sort_by { |_, index, weight| [-weight, index] }.each do |item, index, weight|
        lightest = weights.index( weights.min )
        lists[lightest] << [item, index]
        weights[lightest] += weight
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
