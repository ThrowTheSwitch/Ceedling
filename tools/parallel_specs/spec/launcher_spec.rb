# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# Specs for running a suite's workers and publishing what they report. Each stands a fake
# in for the shell, which writes the result files real workers would.

require 'stringio'
require 'tmpdir'
require_relative '../launcher'

describe ParallelSpecs::Launcher do

  # Three units, one of which must run alone
  let( :suite ) do
    Class.new do
      attr_accessor :prepared, :serial_files

      def name
        return 'system'
      end

      def units
        return %w[a b c]
      end

      def unit(example)
        return example['id']
      end

      def env
        return { 'SPLIT' => '1' }
      end

      # Two of its files can share
      def workers(count)
        return [count, 2].min
      end

      def command(workers, format, work_dir)
        return ['run', workers.to_s, format, work_dir]
      end

      def prepare
        self.prepared = true
      end

      def seconds(work_dir)
        return { work_dir => 3.0 }
      end
    end.new.tap { |suite| suite.serial_files = ['c'] }
  end

  # Records each command, then writes the files `effects` maps to its first word
  let( :shell ) do
    Class.new do
      attr_reader :calls, :effects

      def initialize
        @calls   = []
        @effects = {}
      end

      def system(env, *command, **options)
        @calls << [env, command, options]
        files, status = @effects.fetch( command.first, [{}, true] )
        files.each { |name, text| File.write( File.join( options[:chdir], 'tmp/parallel_specs/system', name ), text ) }
        return status
      end
    end.new
  end

  let( :out ) { StringIO.new }

  around( :each ) do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  before( :each ) do
    shell.effects['run']    = [{ 'worker-1.json' => json( 'a' ), 'worker-2.json' => json( 'b' ) }, true]
    shell.effects['bundle'] = [{ 'serial.json' => json( 'c' ) }, true]
  end

  def json(*units, failures: 0)
    return JSON.generate(
      'version'  => '3.13.6',
      'examples' => units.map { |unit| { 'id' => unit } },
      'summary'  => { 'duration' => 1.0, 'example_count' => units.size, 'failure_count' => failures, 'pending_count' => 0, 'errors_outside_of_examples_count' => 0 }
    )
  end

  def launcher(**options)
    return described_class.new( suite, workers: 8, format: 'progress', root: @root, shell: shell, out: out, **options )
  end

  def read(path)
    return JSON.parse( File.read( File.join( @root, path ) ) )
  end

  describe '.workers' do
    it 'is one per processor unless the environment gives a count' do
      expect( described_class.workers( {}, processors: 7 ) ).to eq( 7 )
      expect( described_class.workers( { 'CEEDLING_SPEC_PROCESSES' => ' ' }, processors: 7 ) ).to eq( 7 )
      expect( described_class.workers( { 'CEEDLING_SPEC_PROCESSES' => ' 010 ' }, processors: 7 ) ).to eq( 10 )
      expect( described_class.workers( {} ) ).to eq( Etc.nprocessors )
    end

    it "reads this process's own environment by default" do
      stub_const( 'ENV', { 'CEEDLING_SPEC_PROCESSES' => '37' } )
      expect( described_class.workers ).to eq( 37 )
    end

    it 'takes one worker, and refuses anything less or other' do
      expect( described_class.workers( { 'CEEDLING_SPEC_PROCESSES' => '1' } ) ).to eq( 1 )
      %w[0 -2 two 1.5].each do |value|
        expect { described_class.workers( { 'CEEDLING_SPEC_PROCESSES' => value } ) }
          .to raise_error( ArgumentError, "CEEDLING_SPEC_PROCESSES must be a whole number of 1 or more, not '#{value}'" )
      end
    end
  end

  describe '#run' do
    it 'starts real processes unless given a shell' do
      suite.serial_files = []
      suite.define_singleton_method( :command ) { |*| [RbConfig.ruby, '-e', 'File.write( "ran", ENV.fetch( "SPLIT" ) )'] }
      described_class.new( suite, workers: 2, format: 'progress', root: @root, out: out ).run
      expect( File.read( File.join( @root, 'ran' ) ) ).to eq( '1' )
    end

    it 'runs the workers, then the files that run alone, from the root' do
      expect( launcher.run ).to be( true )
      expect( suite.prepared ).to be( true )
      expect( shell.calls ).to eq(
        [[{ 'SPLIT' => '1' }, ['run', '2', 'progress', 'tmp/parallel_specs/system'], { chdir: @root }],
         [{}, ['bundle', 'exec', 'rspec', '--format', 'progress', '--format', 'json', '--out', 'tmp/parallel_specs/system/serial.json', 'c'], { chdir: @root }]]
      )
    end

    it 'runs nothing alone when every file can share' do
      suite.serial_files = []
      shell.effects['run'].first['worker-2.json'] = json( 'b', 'c' )

      expect( launcher.run ).to be( true )
      expect( shell.calls.size ).to eq( 1 )
    end

    it 'starts no workers when every file must run alone' do
      suite.serial_files = %w[a b c]
      suite.define_singleton_method( :workers ) { |_| 0 }
      shell.effects['bundle'] = [{ 'serial.json' => json( 'a', 'b', 'c' ) }, true]
      expect( launcher.run ).to be( true )
      expect( shell.calls.map { |_, command, _| command.first } ).to eq( ['bundle'] )
    end

    it 'fails, and still runs the rest, when the workers fail' do
      shell.effects['run'][1] = false
      expect( launcher.run ).to be( false )
      expect( shell.calls.size ).to eq( 2 )
      expect( out.string ).to include( 'specs: failed', 'a worker exited with an error' )
    end

    # Kernel#system answers nil for a command it could not start
    it 'fails when a command cannot start' do
      shell.effects['bundle'][1] = nil
      expect( launcher.run ).to be( false )
    end

    it 'fails on a failing example even when every command succeeds' do
      shell.effects['run'].first['worker-2.json'] = json( 'b', failures: 1 )
      expect( launcher.run ).to be( false )
    end

    it 'fails when a worker leaves no results, or broken ones' do
      shell.effects['run'].first.delete( 'worker-2.json' )
      expect( launcher.run ).to be( false )
      expect( out.string ).to include( 'worker 2 left no results' )

      ['', '{"version"'].each do |broken|
        shell.effects['run'].first['worker-2.json'] = broken
        expect( launcher.run ).to be( false )
      end
    end

    it 'fails when the files that run alone leave no results' do
      shell.effects['bundle'] = [{}, true]
      expect( launcher.run ).to be( false )
      expect( out.string ).to include( 'serial left no results' )
    end

    it 'never reads results an earlier run left' do
      launcher.run
      shell.effects['run'].first.delete( 'worker-2.json' )
      expect( launcher.run ).to be( false )
    end

    it 'writes the merged results and the metrics where CI collects them' do
      launcher( results_dir: 'ci/results' ).run

      expect( read( 'ci/results/system.json' )['summary'] ).to include( 'example_count' => 3 )
      expect( read( 'ci/results/system-parallel.json' ) ).to include( 'suite' => 'system', 'work' => 3.0 )
    end

    # Copied from there into tools/parallel_specs/runtimes to divide later runs by
    it "keeps the workers' time log, when they left one" do
      launcher( results_dir: 'ci' ).run
      expect( Dir.children( File.join( @root, 'ci' ) ) ).to match_array( %w[system.json system-parallel.json] )

      shell.effects['run'].first['runtimes.log'] = "a:1.0\n"
      launcher( results_dir: 'ci' ).run
      expect( File.read( File.join( @root, 'ci/system-runtimes.log' ) ) ).to eq( "a:1.0\n" )
    end

    it 'writes them beside the workers without such a place' do
      expect( launcher( results_dir: '', summary: '' ).run ).to be( true )
      expect( read( 'tmp/parallel_specs/system/system.json' )['summary'] ).to include( 'example_count' => 3 )
    end

    it 'reads results as UTF-8 whatever the locale' do
      shell.effects['run'].first['worker-2.json'] = JSON.generate( JSON.parse( json( 'b' ) ).merge( 'version' => 'é' ) )
      shell.effects['run'].first['worker-1.json'] = shell.effects['run'].first['worker-2.json'].sub( '"b"', '"a"' )
      external = Encoding.default_external
      verbose, $VERBOSE = $VERBOSE, nil
      Encoding.default_external = Encoding::US_ASCII
      expect( launcher.run ).to be( true )
      expect( File.binread( File.join( @root, 'tmp/parallel_specs/system/system.json' ) ) ).to include( 'é'.b )
    ensure
      Encoding.default_external = external
      $VERBOSE = verbose
    end

    it 'prints to stdout by default' do
      expect { described_class.new( suite, workers: 8, format: 'progress', root: @root, shell: shell ).run }
        .to output( /Parallel system specs: passed/ ).to_stdout
    end

    it 'measures the whole run, and asks the suite for its times' do
      allow( Process ).to receive( :clock_gettime ).with( Process::CLOCK_MONOTONIC ).and_return( 100.0, 107.5 )
      launcher.run

      metrics = read( 'tmp/parallel_specs/system/system-parallel.json' )
      expect( metrics['wall'] ).to eq( 7.5 )
      expect( metrics['slowest'].first['unit'] ).to eq( File.join( @root, 'tmp/parallel_specs/system' ) )
    end

    # A piped stdout holds text back, and Rake's own error would come out ahead of it
    it 'prints the report before anything that follows it' do
      expect( out ).to receive( :flush ).and_call_original
      launcher.run
    end

    it "prints the report, and adds it to GitHub's summary" do
      page = File.join( @root, 'summary.md' )
      File.write( page, "earlier\n" )
      launcher( summary: page ).run

      expect( out.string ).to start_with( "\n### Parallel system specs: passed\n" )
      expect( File.read( page ) ).to eq( "earlier\n#{out.string.delete_prefix( "\n" )}\n" )
    end
  end

end
