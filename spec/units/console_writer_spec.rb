# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'tempfile'
require 'rbconfig'
require 'ceedling/console_writer'

describe ConsoleWriter do

  # A pipe stands for the console. Its reader sees what a user would.
  around( :each ) do |example|
    @reader, @stream = IO.pipe
    @reader.binmode
    example.run
  ensure
    [@reader, @stream].each { |io| io.close unless io.closed? }
  end

  def received
    @stream.close
    return @reader.read
  end

  shared_examples 'a console' do
    it 'delivers the text at once, and leaves the stream open' do
      described_class.write( @stream, 'one ' )
      expect( @reader.read_nonblock( 100 ) ).to eq( 'one ' )
      described_class.write( @stream, 'two' )
      expect( @reader.read_nonblock( 100 ) ).to eq( 'two' )
      expect( @stream ).not_to be_closed
    end

    it 'keeps text already waiting in the stream ahead of its own' do
      @stream.sync = false
      @stream.print( 'first ' )
      described_class.write( @stream, 'second' )
      expect( @reader.read_nonblock( 100 ) ).to eq( 'first second' )
    end

    it 'raises when the console is gone' do
      @reader.close
      expect { described_class.write( @stream, 'text' ) }.to raise_error( SystemCallError )
    end

    it 'writes to an object that only stands in for a stream, and flushes it' do
      stand_in = double( 'stream' )
      expect( stand_in ).to receive( :write ).with( "text\n" ).ordered
      expect( stand_in ).to receive( :flush ).ordered
      described_class.write( stand_in, "text\n" )
    end
  end

  context 'on Windows' do
    before( :each ) do
      allow( SystemWrapper ).to receive( :windows? ).and_return( true )
      allow( @stream ).to receive( :fileno ).and_return( 1 )
      allow( @stream ).to receive( :binmode? ).and_return( false )
    end

    # The duplicates made of the stream
    let( :copies ) do
      [].tap do |made|
        allow( @stream ).to receive( :dup ).and_wrap_original do |original|
          original.call.tap { |copy| made << copy.binmode }
        end
      end
    end

    after( :each ) { copies.each( &:close ) }

    before( :each ) { copies }

    it_behaves_like 'a console'

    # Ruby points that descriptor at a program's pipe while it starts the program
    it "never writes through the stream's own descriptor" do
      [1, 2].each do |number|
        allow( @stream ).to receive( :fileno ).and_return( number )
        %i[write print puts << syswrite write_nonblock].each { |name| expect( @stream ).not_to receive( name ) }
        described_class.write( @stream, 'text' )
        expect( @reader.read_nonblock( 100 ) ).to eq( 'text' )
      end
    end

    # A second duplicate would reset the position it shares with the stream
    it 'makes one duplicate of a stream, however many threads write' do
      Array.new( 8 ) { Thread.new { 20.times { described_class.write( @stream, '.' ) } } }.each( &:join )
      expect( copies.size ).to eq( 1 )
      expect( @reader.read_nonblock( 1000 ) ).to eq( '.' * 160 )
    end

    it 'makes a duplicate for each stream' do
      reader, other = IO.pipe
      allow( other ).to receive( :fileno ).and_return( 2 )
      described_class.write( @stream, 'one' )
      described_class.write( other, 'two' )
      expect( @reader.read_nonblock( 100 ) ).to eq( 'one' )
      expect( reader.read_nonblock( 100 ) ).to eq( 'two' )
    ensure
      [reader, other].each( &:close )
    end

    it "ends each line on a pipe as Windows does, and changes nothing in the caller's text" do
      text = "é\nb\n".freeze
      described_class.write( @stream, text )
      expect( @reader.read_nonblock( 100 ) ).to eq( "é\r\nb\r\n".b )
    end

    it 'leaves line endings alone in a binary stream' do
      allow( @stream ).to receive( :binmode? ).and_return( true )
      described_class.write( @stream, "a\n" )
      expect( @reader.read_nonblock( 100 ) ).to eq( "a\n" )
    end

    # Windows itself ends the lines there
    it 'leaves line endings alone where the stream leads to a file' do
      allow( @stream ).to receive( :stat ).and_return( File.stat( __FILE__ ) )
      described_class.write( @stream, "a\n" )
      expect( @reader.read_nonblock( 100 ) ).to eq( "a\n" )
    end

    it 'writes directly to a stream that is neither stdout nor stderr' do
      allow( @stream ).to receive( :fileno ).and_return( 3 )
      described_class.write( @stream, 'text' )
      expect( copies ).to be_empty
    end
  end

  context 'elsewhere' do
    before( :each ) { allow( SystemWrapper ).to receive( :windows? ).and_return( false ) }

    it_behaves_like 'a console'

    it 'writes to the stream itself, with its line endings as given' do
      allow( @stream ).to receive( :fileno ).and_return( 1 )
      expect( @stream ).not_to receive( :dup )
      @stream.binmode
      described_class.write( @stream, "a\nb\n" )
      expect( received ).to eq( "a\nb\n" )
    end
  end

  # Builds that share one output file, as with `> build.log`, each write through a descriptor
  # of their own that shares its position
  it 'loses no text when several processes share one output file' do
    script = "require 'ceedling/console_writer'; 300.times { |n| ConsoleWriter.write( $stdout, \"line \#{ARGV[0]} \#{n}\\n\" ) }"
    lib    = File.expand_path( '../../lib', __dir__ )
    Tempfile.create( 'shared' ) do |file|
      runs = Array.new( 4 ) { |id| Process.spawn( RbConfig.ruby, '-I', lib, '-e', script, id.to_s, out: file ) }
      runs.each { |pid| Process.wait( pid ) }
      wanted = (0...4).flat_map { |id| (0...300).map { |n| "line #{id} #{n}" } }
      expect( File.readlines( file.path, chomp: true ) ).to match_array( wanted )
    end
  end
end
