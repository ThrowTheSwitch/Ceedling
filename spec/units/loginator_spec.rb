# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'open3'
require 'rbconfig'
require 'stringio'
require 'fuzz'
require 'ceedling/loginator'

describe Loginator do
  before(:each) do
    @loginator = described_class.new( verbosinator: double( 'verbosinator' ), system_wrapper: nil )
  end

  # Loads the logger in a process of its own, whose stdout and stderr are real, and gives
  # what each received
  def logged(script)
    setup = <<~'RUBY'
      require 'constructor'
      require 'ceedling/loginator'
      written = []
      ConsoleWriter.singleton_class.prepend( Module.new do
        define_method( :write ) { |stream, text| written << stream.fileno; super( stream, text ) }
      end )
      verbosinator = Object.new
      def verbosinator.should_output?(_) = true
      system = Object.new
      def system.windows? = true
      def system.env_get(_) = nil
      logger = Loginator.new( verbosinator: verbosinator, system_wrapper: system )
    RUBY
    out, err, status = Open3.capture3(
      RbConfig.ruby, '-I', File.expand_path( '../../lib', __dir__ ), '-e', "#{setup}\n#{script}\nlogger.wrapup\n$stderr.puts written.inspect"
    )
    expect( status ).to be_success, err
    return out, err
  end

  # The text of each write to the console, and the content of the log file
  let(:console) { [] }
  let(:file)    { StringIO.new }

  # Answers by `level`, which an example changes as the command line does
  let(:verbosinator) do
    Struct.new( :level ) { def should_output?(verbosity) = verbosity <= level }.new( Verbosity::NORMAL )
  end

  # Builds a logger whose console and log file are held in memory
  def build_logger(log_file: true)
    allow( ConsoleWriter ).to receive( :write ) { |_, text| console << text }
    allow( File ).to receive( :open ).and_call_original
    allow( File ).to receive( :open ).with( 'build.log', 'a' ).and_yield( file )

    system = double( 'system_wrapper', windows?: true, env_get: nil, time_now: 'now' )
    logger = described_class.new( verbosinator: verbosinator, system_wrapper: system )
    logger.set_logfile( 'build.log' ) if log_file
    return logger
  end

  # The messages in the log file, without the stream and time that begin each line
  def filed
    return file.string.lines.map { |line| line.split( ' | ', 2 ).last }
  end

  # `log` and `lazy` choose where a message goes by the same rules
  {
    'log'  => ->(logger, text, verbosity) { logger.log( text, verbosity ) },
    'lazy' => ->(logger, text, verbosity) { logger.lazy( verbosity ) { text } }
  }.each do |name, send_message|
    describe "where ##{name} sends a message" do
      it 'prints a message the verbosity asks for, and adds it to the log file' do
        logger = build_logger
        send_message.call( logger, 'building', Verbosity::NORMAL )
        logger.wrapup

        expect( console ).to eq( ["building\n"] )
        expect( filed ).to eq( ["building\n"] )
      end

      it 'sends a message the verbosity leaves out to the log file alone' do
        logger = build_logger
        send_message.call( logger, 'detail', Verbosity::OBNOXIOUS )
        logger.wrapup

        expect( console ).to be_empty
        expect( filed ).to eq( ["detail\n"] )
      end

      it 'keeps an error off a silent console, and in the log file' do
        verbosinator.level = Verbosity::SILENT
        logger = build_logger
        send_message.call( logger, 'broken', Verbosity::ERRORS )
        logger.wrapup

        expect( console ).to be_empty
        expect( filed ).to eq( ["ERROR: broken\n"] )
      end

      it 'drops a message the verbosity leaves out when there is no log file' do
        logger = build_logger( log_file: false )
        send_message.call( logger, 'detail', Verbosity::OBNOXIOUS )
        send_message.call( logger, 'building', Verbosity::NORMAL )
        logger.wrapup

        expect( console ).to eq( ["building\n"] )
        expect( filed ).to be_empty
      end

      # The worker thread is held at its first message while the verbosity changes, so it
      # reaches every later message after the change
      it 'judges a message by the verbosity in force when it was logged' do
        gate   = Queue.new
        logger = build_logger
        allow( ConsoleWriter ).to receive( :write ) { |_, text| gate.pop; console << text }

        logger.log( 'held' )
        verbosinator.level = Verbosity::ERRORS
        send_message.call( logger, 'logged while quiet', Verbosity::NORMAL )
        verbosinator.level = Verbosity::NORMAL
        send_message.call( logger, 'logged after', Verbosity::NORMAL )
        verbosinator.level = Verbosity::ERRORS
        gate.close
        logger.wrapup

        expect( console ).to eq( ["held\n", "logged after\n"] )
        expect( filed ).to eq( ["held\n", "logged while quiet\n", "logged after\n"] )
      end
    end
  end

  describe '#log' do
    # The double fails at any call made to it
    it 'does no work on a message that goes nowhere' do
      logger = build_logger( log_file: false )

      expect { logger.log( double( 'message' ), Verbosity::OBNOXIOUS ) }.not_to raise_error
    end
  end

  describe '#lazy' do
    it 'does not run its block for a message that goes nowhere' do
      logger = build_logger( log_file: false )
      ran    = false
      logger.lazy( Verbosity::OBNOXIOUS ) { ran = true; 'detail' }
      logger.wrapup

      expect( ran ).to be( false )
    end
  end

  describe '#log_once' do
    # Runs the block in a second thread until that thread ends or has to wait
    def meanwhile(&block)
      return Thread.new( &block ).tap { |thread| Thread.pass until thread.stop? }
    end

    {
      silent:    [],
      errors:    [],
      warnings:  ["NOTICE: first\n"],
      normal:    ["NOTICE: first\n"],
      obnoxious: ["NOTICE: first\n", "NOTICE: again\n"],
      debug:     ["NOTICE: first\n", "NOTICE: again\n"]
    }.each do |name, printed|
      it "prints #{printed.length} of a notice and its repeat at the #{name} level" do
        verbosinator.level = VERBOSITY_OPTIONS[name]
        logger = build_logger
        logger.log_once( 'first', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :tie )
        logger.log_once( 'again', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :tie )
        logger.wrapup

        expect( console ).to eq( printed )
        expect( filed ).to eq( ["NOTICE: first\n", "NOTICE: again\n"] )
      end
    end

    it 'knows a repeat by an equal cause, however many others come between' do
      logger = build_logger
      logger.log_once( 'one', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:tie, 'a.c', ['src/a.c']] )
      logger.log_once( 'two', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:tie, 'a.c', ['lib/a.c']] )
      logger.log_once( 'one again', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: [:tie, 'a.c', ['src/a.c']] )
      logger.wrapup

      expect( console ).to eq( ["NOTICE: one\n", "NOTICE: two\n"] )
    end

    it 'joins an Array of lines, as #log does' do
      logger = build_logger
      logger.log_once( ['one', ['two']], Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :tie )
      logger.wrapup

      expect( console ).to eq( ["NOTICE: one\ntwo\n"] )
    end

    # The second thread logs its repeat while the first is still inside `log`
    it 'queues the first message ahead of a repeat from another thread' do
      verbosinator.level = Verbosity::OBNOXIOUS
      logger = build_logger
      repeat = nil
      inside = false
      allow( verbosinator ).to receive( :should_output? ) do
        unless inside
          inside = true
          repeat = meanwhile { logger.log_once( 'again', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :tie ) }
        end
        true
      end

      logger.log_once( 'first', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :tie )
      repeat.join
      logger.wrapup

      expect( console ).to eq( ["NOTICE: first\n", "NOTICE: again\n"] )
    end

    # The second thread logs while the first is still looking up its cause, which asks the
    # cause for its hash
    it 'records a cause and queues its message as one step' do
      logger = build_logger
      other  = nil
      inside = false
      second = -> { meanwhile { logger.log_once( 'second', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: :other ) } }
      cause  = Object.new
      cause.define_singleton_method( :hash ) do
        unless inside
          inside = true
          other  = second.call
        end
        super()
      end

      logger.log_once( 'first', Verbosity::COMPLAIN, LogLabels::NOTICE, cause: cause )
      other.join
      logger.wrapup

      expect( console ).to eq( ["NOTICE: first\n", "NOTICE: second\n"] )
    end

    # Each cause logs once at its own verbosity, and each repeat logs at OBNOXIOUS under its
    # own label. The log file gets them all.
    #
    # The inputs repeat. Set LOG_ONCE_FUZZ_SEED to try others, and LOG_ONCE_FUZZ_RUNS for
    # more of them.
    describe 'fuzzed messages' do
      let(:fuzz) { Fuzz.new( seed_var: 'LOG_ONCE_FUZZ_SEED', seed: 1240, runs_var: 'LOG_ONCE_FUZZ_RUNS', runs: 200 ) }

      # The heading of each label. AUTO, which has none here, takes it from the verbosity.
      let(:headings) { { LogLabels::NONE => '', LogLabels::NOTICE => 'NOTICE: ', LogLabels::WARNING => 'WARNING: ', LogLabels::RUN => '' } }
      let(:auto_headings) { { Verbosity::ERRORS => 'ERROR: ', Verbosity::COMPLAIN => 'WARNING: ' } }

      it 'logs each cause once at its own verbosity, and each repeat at OBNOXIOUS' do
        random = fuzz.random
        levels = VERBOSITY_OPTIONS.values
        labels = [LogLabels::AUTO, *headings.keys]

        fuzz.each_run do
          console.clear
          file.reopen( +'' )
          verbosinator.level = levels.sample( random: random )
          logger  = build_logger
          seen    = []
          printed = []
          written = []

          random.rand( 1..12 ).times do |number|
            # Few enough values that causes repeat, each built anew
            cause     = [%i[tie gap].sample( random: random ), Array.new( random.rand( 0..2 ) ) { "#{%w[a b].sample( random: random )}.c" }]
            verbosity = levels.sample( random: random )
            label     = labels.sample( random: random )
            logger.log_once( "message #{number}", verbosity, label, cause: cause )

            logged_at = seen.include?( cause ) ? Verbosity::OBNOXIOUS : verbosity
            seen << cause
            text = "#{headings.fetch( label ) { auto_headings.fetch( logged_at, '' ) }}message #{number}\n"
            printed << text if logged_at <= verbosinator.level
            written << text
          end
          logger.wrapup

          expect( console ).to eq( printed )
          expect( filed ).to eq( written )
        end
      end
    end
  end

  describe 'writing to the console' do
    it 'writes every message through ConsoleWriter, to stdout or stderr by its verbosity' do
      out, err = logged( "logger.log( 'plain' ); logger.log( 'bad', Verbosity::ERRORS )" )
      expect( out ).to eq( "plain\n" )
      expect( err ).to eq( "ERROR: bad\n[1, 2]\n" )
    end

    it 'writes a direct console message through ConsoleWriter too' do
      out, err = logged( "logger.console( 'direct' )" )
      expect( out ).to eq( "direct\n" )
      expect( err ).to eq( "[1]\n" )
    end
  end

  describe '#sanitize' do
    # Guidance such as the build step doctor's prescriptions writes bullets and
    # configuration paths with these characters, relying on this swap
    it 'swaps bullets, sub-entry arrows, and value arrows for plain characters when decorators are off' do
      text = "NOTE:\n• One\n• :cmock ↳ :treat_inlines ⇒ :include\n"

      expect( @loginator.sanitize( text.dup, false ) ).to eq( "NOTE:\n* One\n* :cmock >> :treat_inlines => :include\n" )
    end

    it 'leaves them in place when decorators are on' do
      text = "• :cmock ↳ :treat_inlines ⇒ :include\n"

      expect( @loginator.sanitize( text.dup, true ) ).to eq( text )
    end
  end
end
