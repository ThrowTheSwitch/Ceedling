# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'stringio'
require 'ceedling/console_writer'

describe ConsoleWriter do

  # A pipe stands for the console. Its reader sees what a user would.
  around( :each ) do |example|
    @reader, @stream = IO.pipe
    example.run
  ensure
    [@reader, @stream].each { |io| io.close unless io.closed? }
  end

  def received
    @stream.close
    return @reader.read
  end

  it 'writes the text to where the stream leads, and leaves the stream open' do
    described_class.write( @stream, "one\n" )
    described_class.write( @stream, "two\n" )
    expect( @stream ).not_to be_closed
    expect( received ).to eq( "one\ntwo\n" )
  end

  # On Windows, Ruby points that descriptor at a program's pipe while it starts the program
  it "never writes through the stream's own descriptor" do
    used = []
    allow( @stream ).to receive( :dup ).and_wrap_original do |original|
      original.call.tap { |copy| used << copy.fileno }
    end
    %i[write print puts << syswrite write_nonblock].each { |name| expect( @stream ).not_to receive( name ) }

    described_class.write( @stream, "text\n" )
    expect( used.size ).to eq( 1 )
    expect( used ).not_to include( @stream.fileno )
    expect( received ).to eq( "text\n" )
  end

  it 'delivers the text at once' do
    described_class.write( @stream, "text\n" )
    expect( @reader.read_nonblock( 100 ) ).to eq( "text\n" )
  end

  it 'keeps text already waiting in the stream ahead of its own' do
    @stream.sync = false
    @stream.print( 'first ' )
    described_class.write( @stream, "second\n" )
    expect( received ).to eq( "first second\n" )
  end

  it 'closes each copy it makes, even when the write fails' do
    copies = []
    allow( @stream ).to receive( :dup ).and_wrap_original do |original|
      original.call.tap { |copy| copies << copy }
    end

    described_class.write( @stream, 'text' )
    @reader.close
    expect { described_class.write( @stream, 'text' ) }.to raise_error( SystemCallError )
    expect( copies.map( &:closed? ) ).to eq( [true, true] )
  end

  it 'follows a stream that is pointed elsewhere' do
    reader, writer = IO.pipe
    @stream.reopen( writer )
    writer.close
    described_class.write( @stream, 'moved' )
    @stream.close
    expect( reader.read ).to eq( 'moved' )
  ensure
    reader&.close
  end

  it 'writes to an object that only stands in for a stream' do
    text = StringIO.new
    described_class.write( text, 'text' )
    expect( text.string ).to eq( 'text' )
  end

  it 'flushes such an object' do
    stand_in = double( 'stream' )
    expect( stand_in ).to receive( :write ).with( 'text' ).ordered
    expect( stand_in ).to receive( :flush ).ordered
    described_class.write( stand_in, 'text' )
  end
end
