# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/exceptions'
require 'ceedling/test_invoker/compilation_retryinator'

describe CompilationRetryinator do
  let(:generator)    { double( 'generator' ) }
  let(:retryinator)  { described_class.new( generator: generator ) }
  let(:compiled)     { [] }
  let(:arg_hash)     { { source: 'src/foo.c', object: 'build/foo.o', search_paths: ['src'], defines: ['TEST'] } }

  # The status is a process-wide global, so each example starts with none and leaves none behind
  around(:each) do |example|
    saved, $exit_code = $exit_code, nil
    example.run
  ensure
    $exit_code = saved
  end

  def attempt(name, **fields)
    return CompilationRetryinator::Attempt.new( name: name, **fields )
  end

  def failure_of(text, exit_code: 1)
    return ShellException.new( shell_result: { output: text, exit_code: exit_code }, name: 'compiler' )
  end

  # The generator double plays one outcome per compile. Each is nil for a pass, or the failure to raise.
  def compiler_yields(*outcomes)
    allow(generator).to receive(:generate_object_file_c) do |**args|
      compiled << args
      outcome = outcomes[compiled.length - 1]
      raise outcome if outcome
    end
  end

  describe 'a single attempt' do
    it 'compiles the arguments as given, at NORMAL verbosity, with the exit status left to it' do
      compiler_yields( nil )
      result = retryinator.compile( arg_hash, [attempt( :original )] )

      expect(compiled).to eq( [arg_hash.merge( verbosity: Verbosity::NORMAL, record_failure: false )] )
      expect(result.attempt.name).to eq( :original )
      expect(result.failure).to be_nil
      expect(result.failures).to eq( [] )
      expect($exit_code).to be_nil
    end

    it 'takes a compile that returns the compiler\'s result, as the generator does, for a pass' do
      allow(generator).to receive(:generate_object_file_c).and_return( { exit_code: 0 } )
      result = retryinator.compile( arg_hash, [attempt( :original )] )

      expect(result.attempt&.name).to eq( :original )
      expect(result.failures).to eq( [] )
    end

    it 'hands back a failure and sets the exit status to the process\'s own' do
      failure = failure_of( 'broken', exit_code: 3 )
      compiler_yields( failure )
      result = retryinator.compile( arg_hash, [attempt( :original )] )

      expect(result.attempt).to be_nil
      expect(result.failure).to equal( failure )
      expect(result.failures).to eq( [failure] )
      expect($exit_code).to eq( 3 )
    end
  end

  describe 'the order of attempts' do
    it 'stops at the first that compiles and never reads past it' do
      compiler_yields( failure_of( 'one' ), nil )
      read = []
      attempts = Enumerator.new do |list|
        [:one, :two, :three].each { |name| read << name; list << attempt( name ) }
      end
      result = retryinator.compile( arg_hash, attempts )

      expect(result.attempt.name).to eq( :two )
      expect(compiled.length).to eq( 2 )
      expect(read).to eq( [:one, :two] )
    end

    it 'makes each attempt\'s changes to the original arguments, not to the last attempt\'s' do
      compiler_yields( failure_of( 'one' ), nil )
      retryinator.compile( arg_hash, [attempt( :one, changes: { defines: ['ONE'] } ), attempt( :two, changes: { search_paths: ['copies'] } )] )

      expect(compiled[0]).to include( defines: ['ONE'], search_paths: ['src'] )
      expect(compiled[1]).to include( defines: ['TEST'], search_paths: ['copies'] )
      expect(arg_hash).to eq( source: 'src/foo.c', object: 'build/foo.o', search_paths: ['src'], defines: ['TEST'] )
    end

    it 'refuses a list with nothing in it, which would otherwise read as neither a pass nor a failure' do
      expect { retryinator.compile( arg_hash, [] ) }.to raise_error( ::ArgumentError, 'No attempts to compile src/foo.c' )
    end
  end

  describe 'the failure that stands' do
    let(:first)  { failure_of( 'first', exit_code: 3 ) }
    let(:second) { failure_of( 'second', exit_code: 4 ) }
    let(:attempts) { [attempt( :one ), attempt( :two )] }

    it 'is the first attempt\'s, with every failure kept in order' do
      compiler_yields( first, second )
      result = retryinator.compile( arg_hash, attempts )

      expect(result.failure).to equal( first )
      expect(result.failures).to eq( [first, second] )
      expect($exit_code).to eq( 3 )
    end

    it 'is the named attempt\'s when the caller names one' do
      compiler_yields( first, second )
      result = retryinator.compile( arg_hash, attempts, report: :two )

      expect(result.failure).to equal( second )
      expect(result.failures).to eq( [first, second] )
      expect($exit_code).to eq( 4 )
    end

    it 'is the first attempt\'s when the named one never ran' do
      compiler_yields( first )
      result = retryinator.compile( arg_hash, [attempt( :one )], report: :two )

      expect(result.failure).to equal( first )
    end
  end

  describe 'the exit status' do
    it 'stays unset when a later attempt repairs the compile, whose failures are still listed' do
      failure = failure_of( 'one', exit_code: 3 )
      compiler_yields( failure, nil )
      result = retryinator.compile( arg_hash, [attempt( :one ), attempt( :two )] )

      expect(result.failure).to be_nil
      expect(result.failures).to eq( [failure] )
      expect($exit_code).to be_nil
    end

    # Files compile in parallel, so the status may already hold another file's failure
    it 'keeps another compile\'s failure through a repair' do
      $exit_code = 5
      compiler_yields( failure_of( 'one', exit_code: 3 ), nil )
      retryinator.compile( arg_hash, [attempt( :one ), attempt( :two )] )

      expect($exit_code).to eq( 5 )
    end

    # A process a signal ended has no exit status to give
    it 'keeps another compile\'s failure when a signal ended this one' do
      $exit_code = 5
      compiler_yields( failure_of( 'killed', exit_code: nil ) )
      result = retryinator.compile( arg_hash, [attempt( :one )] )

      expect(result.failure).not_to be_nil
      expect($exit_code).to eq( 5 )
    end

    it 'stays unset for a compiler that never started, which has no result at all' do
      failure = ShellException.new( name: 'compiler', message: 'No such file or directory' )
      compiler_yields( failure )
      result = retryinator.compile( arg_hash, [attempt( :one )] )

      expect(result.failure).to equal( failure )
      expect($exit_code).to be_nil
    end
  end

  it 'lets an error that is no compile failure through, without another attempt' do
    compiler_yields( IOError.new( 'disk' ), nil )

    expect { retryinator.compile( arg_hash, [attempt( :one ), attempt( :two )] ) }.to raise_error( IOError, 'disk' )
    expect(compiled.length).to eq( 1 )
  end

  # Shapes a list of attempts can take. A caller writes each as data, with nothing added to the class.
  describe 'the lists a caller can write' do
    it 'takes an attempt that only adds a define' do
      compiler_yields( failure_of( 'first form' ), nil )
      attempts = [attempt( :first_form ), attempt( :second_form, changes: { defines: arg_hash[:defines] + ['SECOND_FORM'] } )]
      result = retryinator.compile( arg_hash, attempts )

      expect(result.attempt.name).to eq( :second_form )
      expect(compiled.map { |args| args[:defines] }).to eq( [['TEST'], ['TEST', 'SECOND_FORM']] )
      expect(compiled.map { |args| args.reject { |key, _| key == :defines } }.uniq.length).to eq( 1 )
    end

    it 'takes an attempt that compiles another file through other search paths' do
      compiler_yields( nil )
      changes = { compile_source: 'build/tmp1/foo.c', search_paths: ['mocks', 'src'] }
      retryinator.compile( arg_hash, [attempt( :isolated_copy, changes: changes )] )

      expect(compiled.first).to include( source: 'src/foo.c', **changes )
    end

    it 'takes a list worked out from what the last attempt left on disk' do
      disk = []
      allow(generator).to receive(:generate_object_file_c) do |**args|
        compiled << args
        disk << "copies#{compiled.length}"
        raise failure_of( 'broken' ) if compiled.length < 3
      end
      attempts = Enumerator.new do |list|
        list << attempt( :original )
        list << attempt( :every_copy, changes: { search_paths: [disk.last] } )
        list << attempt( :fewer_copies, changes: { search_paths: [disk.last] } )
      end
      result = retryinator.compile( arg_hash, attempts )

      expect(result.attempt.name).to eq( :fewer_copies )
      expect(compiled.map { |args| args[:search_paths] }).to eq( [['src'], ['copies1'], ['copies2']] )
    end

    it 'takes the name of the failure to report, in a longer list' do
      failures = [failure_of( 'every' ), failure_of( 'fewer' ), failure_of( 'none' )]
      compiler_yields( *failures )
      attempts = [attempt( :every_copy ), attempt( :fewer_copies ), attempt( :no_copy )]

      expect(retryinator.compile( arg_hash, attempts, report: :fewer_copies ).failure).to equal( failures[1] )
    end

    it 'takes a test for a failure that ends the list and stands, whichever was to be reported' do
      failures = [failure_of( 'every' ), failure_of( 'killed' )]
      compiler_yields( *failures, nil )
      attempts = [attempt( :every_copy ), attempt( :fewer_copies ), attempt( :no_copy )]
      result   = retryinator.compile( arg_hash, attempts, report: :every_copy, final: ->(failure) { failure.equal?( failures[1] ) } )

      expect(result.failure).to equal( failures[1] )
      expect(result.failures).to eq( failures )
      expect(compiled.length).to eq( 2 )
    end

    it 'lets the first failure stand where the test for a final one never holds' do
      failures = [failure_of( 'every' ), failure_of( 'fewer' )]
      compiler_yields( *failures )
      result = retryinator.compile( arg_hash, [attempt( :every_copy ), attempt( :fewer_copies )], final: ->(_) { false } )

      expect(result.failures).to eq( failures )
      expect(result.failure).to equal( failures[0] )
    end

    it 'takes an attempt whose progress line logs at OBNOXIOUS' do
      compiler_yields( failure_of( 'first form' ), nil )
      retryinator.compile( arg_hash, [attempt( :first_form ), attempt( :second_form, verbosity: Verbosity::OBNOXIOUS )] )

      expect(compiled.map { |args| args[:verbosity] }).to eq( [Verbosity::NORMAL, Verbosity::OBNOXIOUS] )
    end
  end

  # Random lists of attempts, each known in advance to pass or fail. The answer is the first
  # that passes. Nothing after it runs or is read, and only a list that never passes sets the status.
  describe 'random lists of attempts' do
    let(:fuzz)   { Fuzz.new( seed_var: 'RETRY_FUZZ_SEED', seed: 1240, runs_var: 'RETRY_FUZZ_RUNS', runs: 300 ) }
    let(:random) { fuzz.random }

    # An attempt's index is its name and its define. Statuses include nil, for a signal.
    def draw_outcomes
      return Array.new( random.rand( 1..6 ) ) do |index|
        random.rand < 0.3 ? nil : failure_of( "failure #{index}", exit_code: [nil, 1, 2, 3, 139].sample( random: random ) )
      end
    end

    it 'answers with the first that passes, and otherwise with the failure asked for' do
      fuzz.each_run do
        outcomes = draw_outcomes
        report   = random.rand < 0.5 ? nil : random.rand( 0..7 )
        earlier  = random.rand < 0.5 ? nil : 77
        ran, read = [], []

        allow(generator).to receive(:generate_object_file_c) do |defines:, **|
          ran << defines
          raise outcomes[defines] if outcomes[defines]
        end
        attempts = Enumerator.new do |list|
          outcomes.each_index { |index| read << index; list << attempt( index, changes: { defines: index } ) }
        end

        $exit_code = earlier
        result = retryinator.compile( arg_hash, attempts, report: report )

        passed   = outcomes.index( nil )
        tried    = (0..(passed || outcomes.length - 1)).to_a
        standing = passed ? nil : (outcomes[report || 0] || outcomes[0])
        status   = standing && standing.shell_result[:exit_code]

        expect(ran).to eq( tried )
        expect(read).to eq( tried )
        expect(result.attempt&.name).to eq( passed )
        expect(result.failure).to equal( standing )
        expect(result.failures).to eq( outcomes.first( passed || outcomes.length ) )
        expect($exit_code).to eq( status || earlier )
      end
    end
  end
end
