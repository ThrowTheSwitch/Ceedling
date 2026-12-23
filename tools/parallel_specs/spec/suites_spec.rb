# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for what each suite runs, and how it knows an example's file or row.

require 'tmpdir'
require 'fileutils'
require_relative '../suites'

RSpec.shared_context 'a checkout' do

  around( :each ) do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  def touch(*paths, text: '')
    paths.each do |path|
      full = File.join( @root, path )
      FileUtils.mkdir_p( File.dirname( full ) )
      File.write( full, text )
    end
  end

end

describe ParallelSpecs do

  include_context 'a checkout'

  describe '.read_seconds' do
    it 'reads the lines the pattern matches and passes over the rest' do
      touch( 'log', text: "a:1.5\r\nnoise\nb:2\n" )
      expect( described_class.read_seconds( File.join( @root, 'log' ), /\A(\w+):([\d.]+)\z/ ) ).to eq( 'a' => 1.5, 'b' => 2.0 )
    end

    it 'reads nothing from a missing file' do
      expect( described_class.read_seconds( File.join( @root, 'none' ), /(.)(.)/ ) ).to eq( {} )
    end

    it 'reads UTF-8 whatever the locale' do
      touch( 'log', text: "é:1\n" )
      external = Encoding.default_external
      verbose, $VERBOSE = $VERBOSE, nil
      Encoding.default_external = Encoding::US_ASCII
      expect( described_class.read_seconds( File.join( @root, 'log' ), /\A(.+):(\d)\z/ ) ).to eq( 'é' => 1.0 )
    ensure
      Encoding.default_external = external
      $VERBOSE = verbose
    end
  end

end

describe ParallelSpecs::SystemSuite do

  include_context 'a checkout'

  let( :suite ) { described_class.new( root: @root, platform: 'linux' ) }

  before( :each ) { touch( 'spec/system/b_spec.rb', 'spec/system/a_spec.rb', 'spec/system/support/cases.rb' ) }

  it 'runs every system spec file in this checkout by default' do
    units = Dir.chdir( @root ) { described_class.new.units }
    expect( units ).to include( 'spec/system/delta_builds_spec.rb' )
    expect( units.size ).to eq( Dir[File.join( ParallelSpecs::ROOT, 'spec/system/**/*_spec.rb' )].size )
  end

  it 'is named for its results file and takes no variables' do
    expect( suite.name ).to eq( 'system' )
    expect( suite.env ).to eq( {} )
    expect( suite.prepare ).to be_nil
  end

  it 'names its files in order, without the support code' do
    expect( suite.units ).to eq( %w[spec/system/a_spec.rb spec/system/b_spec.rb] )
  end

  # A shared example's file_path is its own file's, whichever spec ran it
  it 'finds the file that ran an example' do
    example = { 'id' => './spec/system/a_spec.rb[1:2:3]', 'file_path' => './spec/support/system/spec_system_helper.rb' }
    expect( suite.unit( example ) ).to eq( 'spec/system/a_spec.rb' )
    expect( suite.unit( 'id' => 'spec/system/a_spec.rb[1]' ) ).to eq( 'spec/system/a_spec.rb' )
  end

  it 'divides the files by size when no times are recorded for the platform' do
    expect( suite.command( 3, 'progress', 'tmp/work' ) ).to eq(
      ['bundle', 'exec', 'parallel_rspec', '-n', '3', '--first-is-1', '--serialize-stdout', '--combine-stderr',
       '--group-by', 'filesize',
       '-o', '--format progress --format json --out tmp/work/worker-$TEST_ENV_NUMBER.json ' \
             '--format ParallelTests::RSpec::RuntimeLogger --out tmp/work/runtimes.log',
       '--', 'spec/system/a_spec.rb', 'spec/system/b_spec.rb']
    )
  end

  it "divides the files by the platform's recorded times" do
    touch( 'tools/parallel_specs/runtimes/linux.log' )
    expect( suite.command( 3, 'progress', 'tmp/work' )[8, 6] ).to eq(
      ['--group-by', 'runtime', '--runtime-log', 'tools/parallel_specs/runtimes/linux.log', '--allowed-missing', '100']
    )

    other = described_class.new( root: @root, platform: 'macos' )
    expect( other.command( 3, 'progress', 'tmp/work' )[8, 2] ).to eq( %w[--group-by filesize] )
  end

  it "uses this platform's recorded times by default" do
    touch( "tools/parallel_specs/runtimes/#{Contract.platform}.log" )
    command = described_class.new( root: @root ).command( 3, 'progress', 'tmp/work' )
    expect( command ).to include( "tools/parallel_specs/runtimes/#{Contract.platform}.log" )
  end

  it 'starts no more workers than it has files to share among them' do
    expect( suite.workers( 1 ) ).to eq( 1 )
    expect( suite.workers( 9 ) ).to eq( 2 )
    expect( described_class.new( root: @root, serial_files: ['spec/system/a_spec.rb'] ).workers( 9 ) ).to eq( 1 )
  end

  it 'keeps a file that must run alone out of the workers' do
    alone = described_class.new( root: @root, platform: 'linux', serial_files: ['spec/system/a_spec.rb'] )
    expect( alone.serial_files ).to eq( ['spec/system/a_spec.rb'] )
    expect( alone.command( 3, 'progress', 'tmp/work' ).last( 2 ) ).to eq( ['--', 'spec/system/b_spec.rb'] )
    expect( alone.units ).to include( 'spec/system/a_spec.rb' )
  end

  it 'lists for running alone only files that exist' do
    real = described_class.new
    expect( real.serial_files ).to eq( described_class::SERIAL.keys )
    expect( real.serial_files - real.units ).to eq( [] )
  end

  it "reads each file's seconds from the workers' log" do
    touch( 'work/runtimes.log', text: "spec/system/b_spec.rb:12.25\nspec/system/a_spec.rb:9.1e-05\n" )
    expect( suite.seconds( File.join( @root, 'work' ) ) ).to eq( 'spec/system/b_spec.rb' => 12.25, 'spec/system/a_spec.rb' => 9.1e-05 )
  end

end

describe ParallelSpecs::ContractSuite do

  include_context 'a checkout'

  let( :out_dir ) { File.join( @root, 'out' ) }
  let( :suite )   { described_class.new( root: @root, platform: 'linux', out_dir: out_dir ) }

  before( :each ) do
    touch( 'spec/contract/rows/RES-002.yml', 'spec/contract/rows/MOCK-001.yml', 'spec/contract/contract_rows_spec.rb',
           'spec/contract/harness/runner_spec.rb', 'spec/contract/harness/loader_spec.rb' )
  end

  it 'runs every shipped row and harness spec by default' do
    units = Dir.chdir( @root ) { described_class.new.units }
    expect( units ).to include( 'RES-001', 'spec/contract/harness/shard_spec.rb' )
    expect( units ).not_to include( 'spec/contract/contract_rows_spec.rb' )
  end

  it 'is named for its results file and asks for the rows to be split' do
    expect( suite.name ).to eq( 'contract' )
    expect( suite.env( {} ) ).to eq( 'CONTRACT_SPLIT_ROWS' => '1', 'CONTRACT_OUTSIDE_BUNDLER' => '1' )
  end

  # A contributor's gems may be visible only through Bundler
  it 'keeps Bundler for the rows when the parallel run is under it' do
    expect( suite.env( { 'RUBYOPT' => '-W0 -r/gems/lib/bundler/setup' } ) ).to eq( 'CONTRACT_SPLIT_ROWS' => '1' )
  end

  it "reads this process's own environment by default" do
    stub_const( 'ENV', { 'RUBYOPT' => '-rbundler/setup' } )
    expect( suite.env.keys ).to eq( ['CONTRACT_SPLIT_ROWS'] )
  end

  it "names its rows, then the harness's own specs, which run alone" do
    expect( suite.serial_files ).to eq( %w[spec/contract/harness/loader_spec.rb spec/contract/harness/runner_spec.rb] )
    expect( suite.units ).to eq( %w[MOCK-001 RES-002] + suite.serial_files )
  end

  it 'finds the row or the file of an example' do
    row  = { 'full_description' => 'Contract rows RES-002 A title none matches', 'id' => './spec/contract/contract_rows_spec.rb[1:1]' }
    spec = { 'full_description' => 'Contract::Loader rejects Contract rows X', 'id' => './spec/contract/harness/loader_spec.rb[1:1]' }
    expect( suite.unit( row ) ).to eq( 'RES-002' )
    expect( suite.unit( spec ) ).to eq( 'spec/contract/harness/loader_spec.rb' )
    expect( suite.unit( 'full_description' => 'x', 'id' => 'spec/a_spec.rb[1]' ) ).to eq( 'spec/a_spec.rb' )
  end

  it 'starts every worker asked for, even beyond its rows' do
    expect( suite.workers( 9 ) ).to eq( 9 )
  end

  it 'gives every worker the same command' do
    expect( suite.command( 4, 'progress', 'tmp/work' ) ).to eq(
      ['bundle', 'exec', 'parallel_test', '-n', '4', '--first-is-1', '--serialize-stdout', '--combine-stderr', '-e',
       'bundle exec rspec --format progress --format json --out tmp/work/worker-$TEST_ENV_NUMBER.json spec/contract/contract_rows_spec.rb']
    )
  end

  it "removes an earlier run's worker timings, and nothing else" do
    touch( 'out/timings-linux-7.txt', 'out/timings-linux.txt', 'out/timings-macos-1.txt' )
    suite.prepare
    expect( Dir.children( out_dir ) ).to match_array( %w[timings-linux.txt timings-macos-1.txt] )
  end

  it "joins the workers' timings into the file a serial run writes" do
    touch( 'out/timings-linux-1.txt', text: "RES-002       2.0s\ntotal         2.0s\n" )
    touch( 'out/timings-linux-2.txt', text: "MOCK-001      1.5s\ntotal         1.5s\n" )

    expect( suite.seconds( 'unused' ) ).to eq( 'RES-002' => 2.0, 'MOCK-001' => 1.5 )
    expect( File.read( File.join( out_dir, 'timings-linux.txt' ) ) ).to eq( "MOCK-001       1.5s\nRES-002        2.0s\ntotal          3.5s\n" )
  end

  it "reads this platform's timings, from the harness's own folder, by default" do
    touch( "out/timings-#{Contract.platform}-1.txt", text: "RES-002       2.0s\n" )
    allow( Contract ).to receive( :out_dir ).and_return( out_dir )
    expect( described_class.new( root: @root ).seconds( 'unused' ) ).to eq( 'RES-002' => 2.0 )
  end

  it 'writes no timings when no worker left any' do
    expect( suite.seconds( 'unused' ) ).to eq( {} )
    expect( Dir.exist?( out_dir ) ).to be( false )
  end

end
