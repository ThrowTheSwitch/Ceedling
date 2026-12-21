# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'

# The variables come in as a hash, so nothing here reads the process environment.
describe Fuzz do

  def fuzz(env = {})
    return Fuzz.new( seed_var: 'X_FUZZ_SEED', seed: 1475, runs_var: 'X_FUZZ_RUNS', runs: 300, env: env )
  end

  it 'takes its defaults when neither variable is set' do
    expect( [fuzz.seed, fuzz.runs] ).to eq( [1475, 300] )
  end

  it 'reads the seed and the run count from its own variables' do
    set = fuzz( 'X_FUZZ_SEED' => '42', 'X_FUZZ_RUNS' => '7' )

    expect( [set.seed, set.runs] ).to eq( [42, 7] )
  end

  [['X_FUZZ_SEED', 'abc'], ['X_FUZZ_SEED', '1.5'], ['X_FUZZ_RUNS', ''], ['X_FUZZ_RUNS', '0'], ['X_FUZZ_RUNS', '-3']].each do |name, value|
    it "refuses #{name}=#{value.inspect}, naming the variable" do
      expect { fuzz( name => value ) }.to raise_error( ArgumentError, /#{name}/ )
    end
  end

  it 'gives a fresh generator with the same sequence each time it is asked' do
    first = fuzz.random
    drawn = Array.new( 5 ) { first.rand( 1_000_000 ) }
    again = fuzz.random

    expect( Array.new( 5 ) { again.rand( 1_000_000 ) } ).to eq( drawn )
    expect( fuzz( 'X_FUZZ_SEED' => '1476' ).random.rand( 1_000_000 ) ).not_to eq( drawn.first )
  end

  it 'runs its block once per run, numbering the runs from 1' do
    seen = []
    fuzz( 'X_FUZZ_RUNS' => '4' ).each_run { |run| seen << run }

    expect( seen ).to eq( [1, 2, 3, 4] )
  end

  # A stress run sets a large run count, so repeating its failure needs both variables
  it 'labels a run with its seed, its number and the variables that repeat it' do
    expect( fuzz.label( 12 ) ).to eq( 'Fuzz seed 1475, run 12 of 300 (X_FUZZ_SEED=1475 X_FUZZ_RUNS=300 repeat it)' )
    expect( fuzz.label ).to eq( 'Fuzz seed 1475 (X_FUZZ_SEED=1475 X_FUZZ_RUNS=300 repeat it)' )
  end

  it "adds a failing run's label to a failed expectation" do
    failing = lambda do
      fuzz( 'X_FUZZ_RUNS' => '3' ).each_run { |run| expect( run ).to be < 2 }
    end

    expect( &failing ).to raise_error( RSpec::Expectations::ExpectationNotMetError ) do |error|
      expect( error.message ).to start_with( 'Fuzz seed 1475, run 2 of 3 (X_FUZZ_SEED=1475 X_FUZZ_RUNS=3 repeat it): ' )
    end
  end

  it "adds a failing run's label to an error, keeping its class" do
    failing = -> { fuzz.each_run { |run| raise KeyError, 'no such key' if run == 5 } }

    expect( &failing ).to raise_error( KeyError, 'Fuzz seed 1475, run 5 of 300 (X_FUZZ_SEED=1475 X_FUZZ_RUNS=300 repeat it): no such key' )
  end

  # A double's expectation fails with an error outside StandardError
  it "adds a failing run's label to a failed expectation on a double" do
    store = double( 'store' )
    allow( store ).to receive( :read ).with( 'a' ).and_return( 1 )
    failing = -> { fuzz.each_run { |run| store.read( run == 3 ? 'b' : 'a' ) } }

    expect( &failing ).to raise_error( RSpec::Mocks::MockExpectationError, /\AFuzz seed 1475, run 3 of 300 / )
  end

  # Retained fuzz group: whatever seed and run count a developer sets, the helper reads
  # them back, repeats its sequence and runs exactly that many times.
  describe 'under fuzzed settings' do
    let(:own) { Fuzz.new( seed_var: 'FUZZ_SPEC_SEED', seed: 2026, runs_var: 'FUZZ_SPEC_RUNS', runs: 100 ) }

    it 'reads back any seed and run count, and runs exactly that many times' do
      random = own.random

      own.each_run do
        seed = random.rand( -(2**64)..(2**64) )
        runs = random.rand( 1..50 )
        set  = fuzz( 'X_FUZZ_SEED' => seed.to_s, 'X_FUZZ_RUNS' => runs.to_s )
        count = 0
        set.each_run { count += 1 }

        expect( [set.seed, set.runs, count] ).to eq( [seed, runs, runs] )
        expect( set.random.rand( 2**32 ) ).to eq( Random.new( seed ).rand( 2**32 ) )
        expect( set.label( runs ) ).to include( "seed #{seed}, run #{runs} of #{runs}", "X_FUZZ_SEED=#{seed}" )
      end
    end
  end

end
