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
    it 'swaps bullets and sub-entry arrows for plain characters when decorators are off' do
      text = "NOTE:\n• One\n• :project ↳ :defines\n"

      expect( @loginator.sanitize( text.dup, false ) ).to eq( "NOTE:\n* One\n* :project >> :defines\n" )
    end

    it 'leaves them in place when decorators are on' do
      text = "• :project ↳ :defines\n"

      expect( @loginator.sanitize( text.dup, true ) ).to eq( text )
    end
  end
end
