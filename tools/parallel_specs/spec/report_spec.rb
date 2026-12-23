# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for merging what parallel workers report, and for refusing results with a gap.
# They live under tools/, which the gem leaves out, so no shipped suite reaches them.

require_relative '../report'

describe ParallelSpecs::Report do

  # A suite whose unit is the part of an example's ID before the bracket
  let( :suite ) do
    Struct.new( :units ) do
      def name
        return 'system'
      end

      def unit(example)
        return example['id'][/\A[^\[]+/]
      end
    end
  end

  def result(units, failures: 0, pending: 0, errors: 0, duration: 10.0)
    return {
      'version'  => '3.13.6',
      'examples' => units.map { |unit| { 'id' => "#{unit}[1:1]" } },
      'summary'  => {
        'duration' => duration, 'example_count' => units.size, 'failure_count' => failures,
        'pending_count' => pending, 'errors_outside_of_examples_count' => errors
      }
    }
  end

  def report(workers, units: %w[a b c], seconds: {}, wall: 12.34, clean_exit: true)
    return described_class.new( suite.new( units ), workers: workers, seconds: seconds, wall: wall, clean_exit: clean_exit )
  end

  let( :clean ) { { 'worker 1' => result( %w[a b], pending: 1, duration: 10.04 ), 'worker 2' => result( %w[c], duration: 5.0 ) } }

  describe '#pass?' do
    it 'passes when every unit ran once and nothing failed' do
      expect( report( clean ).pass? ).to be( true )
    end

    it 'fails on a failing example' do
      expect( report( clean.merge( 'worker 2' => result( %w[c], failures: 1 ) ) ).pass? ).to be( false )
    end

    it 'fails on an error outside the examples, such as a file that does not load' do
      expect( report( clean.merge( 'worker 2' => result( %w[c], errors: 1 ) ) ).pass? ).to be( false )
    end

    it 'fails on a problem alone' do
      expect( report( clean, units: %w[a b c d] ).pass? ).to be( false )
    end
  end

  describe '#problems' do
    it 'finds none in a whole run' do
      expect( report( clean ).problems ).to eq( [] )
    end

    it 'names a worker that left nothing, and what it never ran' do
      expect( report( clean.merge( 'worker 2' => nil ) ).problems ).to eq( ['worker 2 left no results', 'c never ran'] )
    end

    it 'names a unit that no worker ran' do
      expect( report( clean, units: %w[a b c d] ).problems ).to eq( ['d never ran'] )
    end

    it 'names a unit that ran twice, and where' do
      expect( report( clean.merge( 'worker 2' => result( %w[c a] ) ) ).problems ).to eq( ['a ran in worker 1 and worker 2'] )
    end

    it 'takes several examples of one unit in one worker as a single run' do
      expect( report( { 'worker 1' => result( %w[a a b c] ) } ).problems ).to eq( [] )
    end

    it 'names a command that failed though every example passed' do
      failed = report( clean, clean_exit: false )
      expect( failed.problems ).to eq( ['a worker exited with an error, though every example it reported passed'] )
      expect( failed.pass? ).to be( false )
    end

    it 'leaves out a failed command that a failure or another problem explains' do
      expect( report( clean.merge( 'worker 2' => result( %w[c], failures: 1 ) ), clean_exit: false ).problems ).to eq( [] )
      expect( report( clean, units: %w[a b c d], clean_exit: false ).problems ).to eq( ['d never ran'] )
    end

    it 'names a unit the suite does not hold' do
      expect( report( clean, units: %w[a b] ).problems ).to eq( ['c ran but is not part of the suite'] )
    end
  end

  describe '#failed' do
    it 'is empty when nothing failed' do
      expect( report( clean ).failed ).to eq( [] )
    end

    it 'takes a missing count of errors as none' do
      bare = result( %w[a b c] )
      bare['summary'].delete( 'errors_outside_of_examples_count' )
      expect( report( { 'worker 1' => bare } ).failed ).to eq( [] )
    end

    it 'names each failing example, then each worker with errors outside its examples' do
      bad = result( %w[c], errors: 2 )
      bad['examples'] = [{ 'id' => './c[1:1]', 'full_description' => 'C works', 'status' => 'failed' },
                         { 'id' => './c[1:2]', 'full_description' => 'C rests', 'status' => 'passed' }]
      expect( report( clean.merge( 'worker 2' => bad ) ).failed ).to eq( ['./c[1:1] C works', 'worker 2 had errors outside its examples: 2'] )
    end
  end

  describe '#merged' do
    it 'adds up the workers in the shape of a serial run' do
      merged = report( clean ).merged

      expect( merged['version'] ).to eq( '3.13.6' )
      expect( merged['messages'] ).to eq( [] )
      expect( merged['examples'].map { |example| example['id'] } ).to eq( %w[a[1:1] b[1:1] c[1:1]] )
      expect( merged['summary'] ).to eq(
        'duration' => 12.34, 'example_count' => 3, 'failure_count' => 0, 'pending_count' => 1,
        'errors_outside_of_examples_count' => 0
      )
      expect( merged['summary_line'] ).to eq( '3 examples, 0 failures, 1 pending' )
    end

    it 'counts failures and errors from every worker' do
      workers = { 'worker 1' => result( %w[a b], failures: 1, errors: 2 ), 'worker 2' => result( %w[c], failures: 1 ) }
      merged  = report( workers ).merged

      expect( merged['summary'] ).to include( 'failure_count' => 2, 'errors_outside_of_examples_count' => 2 )
      expect( merged['summary_line'] ).to eq( '3 examples, 4 failures, 0 pending' )
    end

    # The CI summary reads only the counts, so a gap has to show there
    it 'counts each problem as an error outside the examples' do
      merged = report( clean.merge( 'worker 2' => nil ) ).merged

      expect( merged['messages'] ).to eq( ['worker 2 left no results', 'c never ran'] )
      expect( merged['summary']['errors_outside_of_examples_count'] ).to eq( 2 )
    end

    # RSpec before 3.5 wrote no such count
    it 'reads a missing count as zero' do
      bare = result( %w[a b c] )
      bare['summary'].delete( 'errors_outside_of_examples_count' )
      expect( report( { 'worker 1' => bare } ).merged['summary']['errors_outside_of_examples_count'] ).to eq( 0 )
    end

    it 'holds no examples when every worker died' do
      merged = report( { 'worker 1' => nil } ).merged
      expect( merged ).to include( 'version' => nil, 'examples' => [] )
      expect( merged['summary']['errors_outside_of_examples_count'] ).to eq( 4 )
    end
  end

  describe '#metrics' do
    it 'gives each worker, the work done and the balance' do
      expect( report( clean ).metrics ).to eq(
        'suite' => 'system', 'wall' => 12.3, 'work' => 15.0, 'balance' => 0.75,
        'workers' => [{ 'name' => 'worker 1', 'seconds' => 10.0, 'examples' => 2 }, { 'name' => 'worker 2', 'seconds' => 5.0, 'examples' => 1 }],
        'slowest' => []
      )
    end

    it 'leaves the serial pass out of the balance but not out of the work' do
      metrics = report( { 'worker 1' => result( %w[a b], duration: 4.0 ), 'serial' => result( %w[c], duration: 40.0 ) } ).metrics
      expect( metrics ).to include( 'balance' => 1.0, 'work' => 44.0 )
      expect( metrics['workers'].map { |worker| worker['name'] } ).to eq( ['worker 1', 'serial'] )
    end

    it 'measures the balance against the busiest worker, whichever it is' do
      times = [2.0, 6.0, 3.0].each_with_index.to_h { |seconds, n| ["worker #{n}", result( [n.to_s], duration: seconds + 0.04 )] }
      expect( report( times ).metrics ).to include( 'balance' => 0.61, 'work' => 11.0 )
    end

    it 'gives tenths of a second' do
      metrics = report( { 'worker 1' => result( %w[a], duration: 1.26 ), 'worker 2' => result( %w[b], duration: 0.14 ) }, seconds: { 'a' => 1.26 } ).metrics
      expect( metrics ).to include( 'work' => 1.4, 'slowest' => [{ 'unit' => 'a', 'seconds' => 1.3 }] )
    end

    it 'has no balance when no worker reported' do
      expect( report( { 'worker 1' => nil } ).metrics ).to include( 'balance' => nil, 'work' => 0, 'workers' => [] )
    end

    it 'lists the ten slowest units, slowest first and ties by name' do
      seconds = { 'b' => 5.04, 'a' => 5.04, 'z' => 9.0 }.merge( ('k'..'t').to_h { |unit| [unit, 1.0] } )
      slowest = report( clean, seconds: seconds ).metrics['slowest']

      expect( slowest.size ).to eq( 10 )
      expect( slowest.first( 4 ) ).to eq(
        [{ 'unit' => 'z', 'seconds' => 9.0 }, { 'unit' => 'a', 'seconds' => 5.0 }, { 'unit' => 'b', 'seconds' => 5.0 }, { 'unit' => 'k', 'seconds' => 1.0 }]
      )
    end
  end

end
