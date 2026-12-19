# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'ceedling/batchinator'
require 'ceedling/constants'
require 'sequential_batchinator'

# The serial stand-in for Batchinator that specs hand to the objects under test. It must
# run work as Batchinator does with one worker thread, since a spec that swaps it in keeps
# the meaning it had with the real class. Batchinator itself is the reference here.
#
# The fuzz group's inputs are random but repeatable. Set SEQUENTIAL_BATCHINATOR_FUZZ_SEED
# to try others, and SEQUENTIAL_BATCHINATOR_FUZZ_RUNS for more of them. A failure names
# the seed that found it.
describe SequentialBatchinator do
  let(:serial) { SequentialBatchinator.new }

  # One worker, so Batchinator runs its items in the calling thread too
  let(:real) do
    Batchinator.new(
      configurator: double( 'configurator', project_compile_threads: 1, project_test_threads: 1 ),
      loginator:    double( 'loginator', lazy: nil ),
      reportinator: double( 'reportinator' )
    )
  end

  # What a batch visited, in order, with the thread each item ran on
  def visits(batchinator, things)
    seen = []
    results = batchinator.exec( workload: :compile, things: things ) do |key, value|
      seen << [key, value, Thread.current]
      block_given? ? yield( key, value ) : key
    end
    return [results, seen]
  end

  describe '#exec' do
    it 'runs every item of an Array once, in order' do
      _results, seen = visits( serial, %w[a b c d] )

      expect( seen.map( &:first ) ).to eq( %w[a b c d] )
      expect( seen.map { |_key, value, _thread| value } ).to all( be_nil )
    end

    it 'gives each pair of a Hash to a two-parameter block as key and value' do
      _results, seen = visits( serial, { a: 1, b: 2, c: 3 } )

      expect( seen.map { |key, value, _thread| [key, value] } ).to eq( [[:a, 1], [:b, 2], [:c, 3]] )
    end

    it 'gives a one-parameter block the whole pair of a Hash' do
      pairs = []
      serial.exec( workload: :compile, things: { a: 1, b: 2 } ) { |pair| pairs << pair }

      expect( pairs ).to eq( [[:a, 1], [:b, 2]] )
    end

    it 'runs every item on the calling thread' do
      _results, seen = visits( serial, (1..5).to_a )

      expect( seen.map { |_key, _value, thread| thread } ).to all( equal( Thread.current ) )
    end

    it 'returns what each run of the block returned, in input order' do
      results, _seen = visits( serial, [3, 1, 2] ) { |key, _value| key * 10 }

      expect( results ).to eq( [30, 10, 20] )
    end

    it 'returns nil for a run that ends in next without a value' do
      results = serial.exec( workload: :compile, things: [1, 2, 3] ) { |item| next if item == 2; item }

      expect( results ).to eq( [1, nil, 3] )
    end

    it 'returns an empty Array for nothing to run' do
      expect( serial.exec( workload: :test, things: [] ) { raise 'unreachable' } ).to eq( [] )
      expect( serial.exec( workload: :test, things: {} ) { raise 'unreachable' } ).to eq( [] )
    end

    it 'takes the same options as Batchinator#exec' do
      expect( serial.exec( workload: :test, things: [1] ) { |item| item } ).to eq( [1] )
      expect( serial.exec( workload: :compile, things: [1] ) { |item| item } ).to eq( [1] )
    end

    # A stub that forwards to the stand-in must still catch a call the real class refuses
    it 'refuses a call without a workload, as Batchinator#exec does' do
      expect { serial.exec( things: [1] ) { |item| item } }.to raise_error( ::ArgumentError, /workload/ )
    end

    it 'refuses a workload Batchinator#exec does not know' do
      expect { serial.exec( workload: :link, things: [1] ) { |item| item } }.to raise_error( ::ArgumentError, 'Unrecognized batch workload type: link' )
    end

    it 'refuses an option Batchinator#exec does not take' do
      expect { serial.exec( workload: :test, things: [1], threads: 2 ) { |item| item } }.to raise_error( ::ArgumentError, /threads/ )
    end

    it 'raises the first error and starts no item after it' do
      ran = []

      expect do
        serial.exec( workload: :compile, things: [1, 2, 3, 4] ) do |item|
          ran << item
          raise ArgumentError, 'second item' if item == 2
        end
      end.to raise_error( ArgumentError, 'second item' )

      expect( ran ).to eq( [1, 2] )
    end

    it 'returns what Batchinator#exec returns for the same call' do
      [%w[a b c], { a: 1, b: 2 }, [], [[1, 2], [3, 4]]].each do |things|
        expect( visits( serial, things ).first ).to eq( visits( real, things ).first )
      end
    end
  end

  describe 'fuzzed batches' do
    def seed
      return Integer( ENV.fetch( 'SEQUENTIAL_BATCHINATOR_FUZZ_SEED', '1481' ) )
    end

    def runs
      return Integer( ENV.fetch( 'SEQUENTIAL_BATCHINATOR_FUZZ_RUNS', '200' ) )
    end

    let(:random) { Random.new( seed ) }

    # Items a build hands over, as paths, names, pairs, and keyed Hashes
    def item
      return case random.rand( 4 )
             when 0 then random.rand( -50..50 )
             when 1 then Array.new( random.rand( 0..8 ) ) { random.rand( 0x61..0x7A ) }.pack( 'U*' )
             when 2 then [random.rand( 0..9 ), random.rand( 0..9 )]
             else nil
             end
    end

    def things
      return case random.rand( 3 )
             when 0 then Array.new( random.rand( 0..12 ) ) { item }
             when 1 then Array.new( random.rand( 0..12 ) ) { [random.rand( 0..99 ), item] }
             else Array.new( random.rand( 0..12 ) ) { |index| ["key#{index}", item] }.to_h
             end
    end

    # What a run does: the value each item returns, and the item at which it raises
    def script(count)
      return { raise_at: random.rand( count + 1 ), values: Array.new( count ) { item } }
    end

    # Runs the batch, reporting what the block saw, and either the results or the error
    def outcome(batchinator, batch, script)
      seen = []
      index = -1
      begin
        results = batchinator.exec( workload: :compile, things: batch ) do |key, value|
          index += 1
          seen << [key, value, Thread.current.equal?( Thread.main )]
          raise IndexError, "at #{index}" if index == script[:raise_at]
          script[:values][index]
        end
        return [seen, results, nil]
      rescue IndexError => e
        return [seen, nil, e.message]
      end
    end

    it 'runs, returns and stops as Batchinator does' do
      runs.times do |run|
        batch = things
        work  = script( batch.size )

        expect( outcome( serial, batch, work ) ).to eq( outcome( real, batch, work ) ), "run #{run} of seed #{seed}"
      end
    end
  end
end
