# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'contract/loader'
require 'contract/shard'

describe Contract::Shard do

  # A row whose one variant runs `builds` builds
  def row(id, builds: 1, **over)
    data = {
      'id' => id, 'title' => 'A row', 'modes' => ['none'], 'tree' => { 'test/test_a.c' => "\n" },
      'steps' => Array.new( builds ) { { 'build' => 'test:all' } }
    }
    return Contract::Loader.parse( data.merge( over.transform_keys( &:to_s ) ), source: 'spec' )
  end

  def worker(number, count)
    return { 'CONTRACT_SPLIT_ROWS' => '1', 'TEST_ENV_NUMBER' => number.to_s, 'PARALLEL_TEST_GROUPS' => count.to_s }
  end

  def ids(rows)
    return rows.map( &:id )
  end

  describe '.number' do
    it 'reads the worker from the environment of a split run' do
      expect( described_class.number( worker( 3, 4 ) ) ).to eq( 3 )
    end

    it 'is nil unless the split was asked for' do
      expect( described_class.number( {} ) ).to be_nil
      expect( described_class.number( 'TEST_ENV_NUMBER' => '2', 'PARALLEL_TEST_GROUPS' => '4' ) ).to be_nil
      expect( described_class.number( worker( 1, 4 ).merge( 'CONTRACT_SPLIT_ROWS' => '0' ) ) ).to be_nil
    end

    # parallel_tests leaves the first worker's number empty unless told to start from 1
    it 'refuses a worker without a number' do
      expect { described_class.number( worker( '', 4 ) ) }.to raise_error( ArgumentError )
      expect { described_class.number( 'CONTRACT_SPLIT_ROWS' => '1' ) }.to raise_error( KeyError )
    end

    # A leading zero would otherwise read as octal
    it 'reads the number as decimal' do
      expect( described_class.number( worker( '010', 12 ) ) ).to eq( 10 )
    end

    it "reads this process's own environment by default" do
      stub_const( 'ENV', worker( 3, 4 ) )
      expect( described_class.number ).to eq( 3 )
    end
  end

  describe '.select' do
    let( :rows ) { (1..7).map { |n| row( "RES-90#{n}", builds: n ) } }

    it 'gives a run that does not split every row' do
      expect( described_class.select( rows, platform: 'linux', env: {} ) ).to equal( rows )
    end

    it 'runs each row in exactly one worker' do
      chosen = (1..3).flat_map { |n| ids( described_class.select( rows, platform: 'linux', env: worker( n, 3 ) ) ) }
      expect( chosen.sort ).to eq( ids( rows ) )
    end

    it "gives each worker its own list" do
      lists = described_class.split( rows, 3, 'linux' )
      picks = (1..3).map { |n| described_class.select( rows, platform: 'linux', env: worker( n, 3 ) ) }
      expect( picks ).to eq( lists )
    end

    it 'refuses a worker outside the count' do
      expect { described_class.select( rows, platform: 'linux', env: worker( 4, 3 ) ) }.to raise_error( ArgumentError, 'worker 4 is not one of 3' )
      expect { described_class.select( rows, platform: 'linux', env: worker( 0, 3 ) ) }.to raise_error( ArgumentError, 'worker 0 is not one of 3' )
    end

    it 'refuses a split without a count' do
      expect { described_class.select( rows, platform: 'linux', env: worker( 1, 3 ).reject { |key, _| key == 'PARALLEL_TEST_GROUPS' } ) }.to raise_error( KeyError )
    end

    it 'reads the count as decimal' do
      expect( described_class.select( rows, platform: 'linux', env: worker( 10, '010' ) ) ).to eq( [] )
      expect { described_class.select( rows, platform: 'linux', env: worker( 11, '010' ) ) }.to raise_error( ArgumentError, 'worker 11 is not one of 10' )
    end

    it "reads this process's own environment by default" do
      stub_const( 'ENV', worker( 2, 3 ) )
      expect( described_class.select( rows, platform: 'linux' ) ).to eq( described_class.split( rows, 3, 'linux' )[1] )
    end
  end

  describe '.split' do
    it 'balances by weight, heaviest first' do
      rows = [1, 1, 2, 4].each_with_index.map { |builds, n| row( "RES-90#{n}", builds: builds ) }
      expect( described_class.split( rows, 2, 'linux' ).map { |list| ids( list ) } ).to eq( [%w[RES-903], %w[RES-900 RES-901 RES-902]] )
    end

    # Weights 3, 3, 2, 2, 1: the last row belongs to the third worker of the three
    it 'gives each row to the least loaded worker' do
      rows = [3, 3, 2, 2, 1].each_with_index.map { |builds, n| row( "RES-90#{n}", builds: builds ) }
      expect( described_class.split( rows, 3, 'linux' ).map { |list| ids( list ) } ).to eq( [%w[RES-900 RES-904], %w[RES-901], %w[RES-902 RES-903]] )
    end

    # Long enough, and mixed enough, that a sort without a tie-break would reorder equals
    it 'deals out many rows of equal weight in turn' do
      rows  = (100..160).map { |n| row( "RES-#{n}", builds: 1 + (n % 3) ) }
      heavy = ids( rows ).select.with_index { |_, n| (100 + n) % 3 == 2 }
      lists = described_class.split( rows, 2, 'linux' ).map { |list| ids( list ) & heavy }
      expect( lists ).to eq( heavy.partition.with_index { |_, n| n.even? } )
    end

    it 'keeps the order of rows of equal weight, and of each list' do
      rows = (1..5).map { |n| row( "RES-90#{n}" ) }
      expect( described_class.split( rows, 2, 'linux' ).map { |list| ids( list ) } ).to eq( [%w[RES-901 RES-903 RES-905], %w[RES-902 RES-904]] )
    end

    it 'leaves a list empty when there are more workers than rows' do
      expect( described_class.split( [row( 'RES-901' )], 2, 'linux' ).map( &:size ) ).to eq( [1, 0] )
    end

    # Its examples are skips, which still have to be reported once
    it 'still places a row that does not run on this platform' do
      rows = [row( 'RES-901' ), row( 'RES-902', platforms: ['macos'], platform_note: 'only there' )]
      expect( described_class.split( rows, 2, 'linux' ).flatten.size ).to eq( 2 )
    end

    it 'splits the shipped rows on every platform with no row lost or doubled' do
      rows = Contract::Loader.all
      Contract::PLATFORMS.each do |platform|
        expect( described_class.split( rows, 4, platform ).flat_map { |list| ids( list ) }.sort ).to eq( ids( rows ).sort )
      end
    end
  end

  describe '.weight' do
    it 'counts the builds and clobbers of every variant' do
      steps = [{ 'build' => 'test:all' }, { 'write' => { 'src/a.c' => "\n" } }, { 'clobber' => true }, { 'build' => 'test:all' }]
      expect( described_class.weight( row( 'RES-901', steps: steps, modes: %w[none all] ), 'linux' ) ).to eq( 6 )
    end

    it "counts a leg's own steps in place of the row's" do
      legs = { 'default' => {}, 'thrice' => { 'steps' => Array.new( 3 ) { { 'build' => 'test:all' } } } }
      expect( described_class.weight( row( 'RES-901', legs: legs ), 'linux' ) ).to eq( 4 )
    end

    it 'is zero where the row does not run' do
      only = row( 'RES-901', platforms: ['macos'], platform_note: 'only there' )
      expect( described_class.weight( only, 'linux' ) ).to eq( 0 )
      expect( described_class.weight( only, 'macos' ) ).to eq( 1 )
    end
  end

  describe '.timings_name' do
    it "names the platform, and the worker when the rows are split" do
      expect( described_class.timings_name( 'linux', {} ) ).to eq( 'timings-linux.txt' )
      expect( described_class.timings_name( 'linux', worker( 2, 4 ) ) ).to eq( 'timings-linux-2.txt' )
    end

    it "reads this process's own environment by default" do
      stub_const( 'ENV', worker( 2, 4 ) )
      expect( described_class.timings_name( 'linux' ) ).to eq( 'timings-linux-2.txt' )
    end
  end

  describe '.timings_text' do
    it 'lines up each row in the order given, then the total' do
      expect( described_class.timings_text( 'RES-002' => 1.25, 'MOCK-001' => 100.0 ) ).to eq( <<~TEXT )
        RES-002        1.2s
        MOCK-001     100.0s
        total        101.2s
      TEXT
    end
  end

end
