# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'fuzz'
require 'ceedling/constants'
require 'ceedling/framework_logging'
require 'ceedling/generators/generator_mocks'
require 'ceedling/generators/generator_test_runner'

# CMock and Unity's runner generator run in Ceedling's own process. Each message they print
# must reach Ceedling's logger, which orders every console line on one thread, at the
# Ceedling verbosity its framework level names, with no label of the framework's own.
#
# The fuzz group's inputs are random but repeatable. Set FRAMEWORK_LOGGING_FUZZ_SEED to try
# others, and FRAMEWORK_LOGGING_FUZZ_RUNS for more of them. A failure names the seed and run.
describe FrameworkLogging do
  let(:loginator) { double( 'Loginator', log: nil ) }

  # Another spec may leave Ceedling's global logger set, and an example with no logger must
  # find none
  before(:each) do
    @global_loginator = $loginator
    $loginator = nil
    FrameworkLogging.loginator = loginator
  end

  after(:each) do
    FrameworkLogging.loginator = nil
    $loginator = @global_loginator
  end

  # A class that prints as CMock does, with bare `puts`, and writes a file through an IO
  def printer_class
    return Class.new do
      def say(*messages)
        puts( *messages )
      end

      def write(io, text)
        io.puts( text )
      end
    end
  end

  describe 'LEVELS' do
    it 'logs errors at ERRORS and warnings at COMPLAIN' do
      expect( FrameworkLogging::LEVELS[:error] ).to eq( Verbosity::ERRORS )
      expect( FrameworkLogging::LEVELS[:warning] ).to eq( Verbosity::COMPLAIN )
    end

    it 'logs normal messages at NORMAL and verbose ones at OBNOXIOUS' do
      expect( FrameworkLogging::LEVELS[:info] ).to eq( Verbosity::NORMAL )
      expect( FrameworkLogging::LEVELS[:debug] ).to eq( Verbosity::OBNOXIOUS )
    end
  end

  # In a build, Ceedling's own progress line names each mock, so a framework's progress
  # messages repeat it
  describe 'BUILD_LEVELS' do
    it 'logs errors and warnings as LEVELS does' do
      expect( FrameworkLogging::BUILD_LEVELS[:error] ).to eq( Verbosity::ERRORS )
      expect( FrameworkLogging::BUILD_LEVELS[:warning] ).to eq( Verbosity::COMPLAIN )
    end

    it 'logs normal and verbose messages at DEBUG' do
      expect( FrameworkLogging::BUILD_LEVELS[:info] ).to eq( Verbosity::DEBUG )
      expect( FrameworkLogging::BUILD_LEVELS[:debug] ).to eq( Verbosity::DEBUG )
    end
  end

  describe '.parse' do
    it 'reads a leading WARNING label as a warning and drops it' do
      expect( FrameworkLogging.parse( 'WARNING: No function prototypes found by CMock in board' ) ).to eq(
        [:warning, 'No function prototypes found by CMock in board']
      )
    end

    it 'reads a leading ERROR label as an error and drops it' do
      expect( FrameworkLogging.parse( 'ERROR: bad header' ) ).to eq( [:error, 'bad header'] )
    end

    it 'drops every space and tab after the label' do
      expect( FrameworkLogging.parse( "WARNING: \t  spaced" ) ).to eq( [:warning, 'spaced'] )
    end

    it 'reads an unlabeled message as normal information' do
      expect( FrameworkLogging.parse( 'Creating mock for board...' ) ).to eq( [:info, 'Creating mock for board...'] )
    end

    it 'keeps a label that does not lead the message' do
      expect( FrameworkLogging.parse( 'see WARNING: above' ) ).to eq( [:info, 'see WARNING: above'] )
    end

    it 'keeps a label in another case' do
      expect( FrameworkLogging.parse( 'Warning: soft' ) ).to eq( [:info, 'Warning: soft'] )
    end

    it 'reads a label with nothing after it as an empty message' do
      expect( FrameworkLogging.parse( 'WARNING:' ) ).to eq( [:warning, ''] )
    end

    it 'reads a non-string message by its text' do
      expect( FrameworkLogging.parse( :sym ) ).to eq( [:info, 'sym'] )
      expect( FrameworkLogging.parse( nil ) ).to eq( [:info, ''] )
    end
  end

  describe '.log' do
    it 'logs the message at the Ceedling verbosity its level names' do
      expect( loginator ).to receive( :log ).with( 'careful', Verbosity::COMPLAIN )

      FrameworkLogging.log( :warning, 'careful' )
    end

    it 'logs a level it does not know at DEBUG' do
      expect( loginator ).to receive( :log ).with( 'odd', Verbosity::DEBUG )

      FrameworkLogging.log( :notice, 'odd' )
    end

    it 'prints the message as the framework would, labeled, when no logger is set' do
      FrameworkLogging.loginator = nil

      expect { FrameworkLogging.log( :warning, 'careful' ) }.to output( "WARNING: careful\n" ).to_stdout
      expect { FrameworkLogging.log( :error, 'broken' ) }.to output( "ERROR: broken\n" ).to_stdout
      expect { FrameworkLogging.log( :info, 'plain' ) }.to output( "plain\n" ).to_stdout
    end
  end

  describe '.loginator' do
    it 'falls back to the global logger' do
      FrameworkLogging.loginator = nil
      saved = $loginator
      $loginator = loginator

      expect( FrameworkLogging.loginator ).to be( loginator )
    ensure
      $loginator = saved
    end

    it 'prefers the logger it was given' do
      saved = $loginator
      $loginator = double( 'other' )

      expect( FrameworkLogging.loginator ).to be( loginator )
    ensure
      $loginator = saved
    end
  end

  describe '.hook' do
    it 'logs each message a framework hands it' do
      expect( loginator ).to receive( :log ).with( 'careful', Verbosity::COMPLAIN )

      FrameworkLogging.hook.call( :warning, 'careful' )
    end

    # A framework keeps the hook for its whole life, so the hook finds the logger when it
    # logs, not when it was made
    it 'finds the logger when it logs' do
      hook  = FrameworkLogging.hook
      later = double( 'later', log: nil )
      FrameworkLogging.loginator = later

      expect( later ).to receive( :log ).with( 'x', Verbosity::NORMAL )

      hook.call( :info, 'x' )
    end
  end

  describe '.build_hook' do
    it 'logs a progress message at DEBUG and a warning at COMPLAIN' do
      expect( loginator ).to receive( :log ).with( 'Creating mock for board...', Verbosity::DEBUG ).ordered
      expect( loginator ).to receive( :log ).with( 'careful', Verbosity::COMPLAIN ).ordered

      FrameworkLogging.build_hook.call( :info, 'Creating mock for board...' )
      FrameworkLogging.build_hook.call( :warning, 'careful' )
    end

    it 'is one hook, so a framework given it twice is given the same one' do
      expect( FrameworkLogging.build_hook ).to be( FrameworkLogging.build_hook )
      expect( FrameworkLogging.hook ).to be( FrameworkLogging.hook )
      expect( FrameworkLogging.build_hook ).not_to be( FrameworkLogging.hook )
    end
  end

  describe '.route' do
    it "sends a class's bare puts to the logger, unlabeled, and prints nothing" do
      klass = printer_class
      FrameworkLogging.route( klass )

      expect( loginator ).to receive( :log ).with( 'No function prototypes found by CMock in board', Verbosity::COMPLAIN )
      expect { klass.new.say( 'WARNING: No function prototypes found by CMock in board' ) }.not_to output.to_stdout
    end

    it 'logs each message of one puts in turn, arrays flattened' do
      klass = printer_class
      FrameworkLogging.route( klass )

      expect( loginator ).to receive( :log ).with( 'a', Verbosity::NORMAL ).ordered
      expect( loginator ).to receive( :log ).with( 'b', Verbosity::COMPLAIN ).ordered
      expect( loginator ).to receive( :log ).with( 'c', Verbosity::NORMAL ).ordered

      klass.new.say( 'a', ['WARNING: b', 'c'] )
    end

    it 'logs an empty puts as an empty line, as puts prints one' do
      klass = printer_class
      FrameworkLogging.route( klass )

      expect( loginator ).to receive( :log ).with( '', Verbosity::NORMAL )

      klass.new.say
    end

    it 'returns nil, as puts does' do
      klass = printer_class
      FrameworkLogging.route( klass )

      expect( klass.new.say( 'x' ) ).to be_nil
    end

    it 'leaves a write through an IO alone' do
      klass = printer_class
      FrameworkLogging.route( klass )
      io = StringIO.new

      expect( loginator ).not_to receive( :log )
      klass.new.write( io, 'int x;' )

      expect( io.string ).to eq( "int x;\n" )
    end

    it 'prints as before when no logger is set' do
      klass = printer_class
      FrameworkLogging.route( klass )
      FrameworkLogging.loginator = nil

      expect { klass.new.say( 'WARNING: kept' ) }.to output( "WARNING: kept\n" ).to_stdout
    end

    it 'routes a class once, however often it is asked' do
      klass = printer_class
      2.times { FrameworkLogging.route( klass ) }

      expect( klass.ancestors.count( FrameworkLogging::Puts ) ).to eq( 1 )
    end

    it 'puts the routing ahead of a puts the class defines itself' do
      klass = Class.new do
        def say(text)
          puts( text )
        end

        def puts(*_messages)
          raise 'the class printed itself'
        end
      end
      FrameworkLogging.route( klass )

      expect( loginator ).to receive( :log ).with( 'x', Verbosity::NORMAL )

      klass.new.say( 'x' )
    end
  end

  # Loading the generators routes the frameworks they run
  describe 'the frameworks' do
    it 'routes CMock, its configuration and its header parser' do
      [CMock, CMockConfig, CMockHeaderParser].each do |klass|
        expect( klass.ancestors ).to include( FrameworkLogging::Puts )
      end
    end

    it "routes Unity's runner generator" do
      expect( UnityTestRunnerGenerator.ancestors ).to include( FrameworkLogging::Puts )
    end

    it "sends CMock's warning for a header with no prototypes to the logger" do
      parser = CMockHeaderParser.new( CMockConfig.new( verbosity: 3, when_no_prototypes: :warn ) )

      expect( loginator ).to receive( :log ).with( 'No function prototypes found by CMock in board', Verbosity::COMPLAIN )
      expect { parser.parse( 'board', "#define BOARD 1\n" ) }.not_to output.to_stdout
    end

    it "sends CMock's warning for a list option that isn't a list to the logger" do
      expect( loginator ).to receive( :log ).with( ':plugins should be an array.', Verbosity::COMPLAIN )
      expect { CMockConfig.new( verbosity: 3, plugins: :ignore ) }.not_to output.to_stdout
    end
  end

  describe 'fuzz' do
    fuzz = Fuzz.new(
      seed_var: 'FRAMEWORK_LOGGING_FUZZ_SEED', seed: 20261220,
      runs_var: 'FRAMEWORK_LOGGING_FUZZ_RUNS', runs: 200
    )

    let(:labels) { [['WARNING', :warning], ['ERROR', :error], [nil, :info]] }

    # Text that a label can't be read from: it starts with a letter that leads no label
    def body(random)
      chars = [*'a'..'z', *'A'..'Z', *'0'..'9', ' ', ':', '.', '_', '/', "\t"]
      first = %w[a b c d x y z].sample( random: random )
      return first + Array.new( random.rand( 0..30 ) ) { chars.sample( random: random ) }.join
    end

    it 'reads every label it is given and keeps every message whole' do
      random = fuzz.random
      fuzz.each_run do
        label, level = labels.sample( random: random )
        text         = body( random )
        gap          = [' ', "\t"].sample( random: random ) * random.rand( 0..3 )
        message      = label.nil? ? text : "#{label}:#{gap}#{text}"

        expect( FrameworkLogging.parse( message ) ).to eq( [level, text] )
      end
    end

    it 'logs every message a routed class prints, in order, and prints none' do
      random = fuzz.random
      klass  = printer_class
      FrameworkLogging.route( klass )
      fuzz.each_run do
        # Each message beside the text and Ceedling verbosity it must log at
        verbosities = { warning: Verbosity::COMPLAIN, error: Verbosity::ERRORS, info: Verbosity::NORMAL }
        drawn = Array.new( random.rand( 1..4 ) ) do
          label, level = labels.sample( random: random )
          text         = body( random )
          [label.nil? ? text : "#{label}: #{text}", [text, verbosities.fetch( level )]]
        end
        logged = []
        sink   = double( 'sink' )
        allow( sink ).to receive( :log ) { |text, verbosity| logged << [text, verbosity] }
        FrameworkLogging.loginator = sink

        expect { klass.new.say( *drawn.map( &:first ) ) }.not_to output.to_stdout
        expect( logged ).to eq( drawn.map( &:last ) )
      end
    end
  end
end
