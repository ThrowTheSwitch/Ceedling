# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'open3'
require 'rbconfig'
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
