# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

require 'spec_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'contract/tree_writer'

describe 'respelling_compiler.rb' do

  # Runs the fake over a stand-in compiler, a Ruby script of these lines
  def respelled( *script )
    Dir.mktmpdir do |dir|
      stand_in = File.join( dir, 'compiler.rb' )
      File.binwrite( stand_in, script.join( "\n" ) )
      fake = File.join( Contract::TOOLS, 'respelling_compiler.rb' )
      return Open3.capture3( RbConfig.ruby, fake, RbConfig.ruby, stand_in, File.join( dir, 'out.i' ), binmode: true ) + [Dir.children( dir ).to_h { |name| [name, File.binread( File.join( dir, name ) )] }]
    end
  end

  it 'respells the directories a message names and leaves each file name alone' do
    _, err, = respelled(
      '$stderr.binmode',
      '$stderr.write( "In file included from src/a-b/Foo.h:3,\n" )',
      '$stderr.write( "src\\\\os\\\\task.h:2:2: error: #error \"include kernel.h first\"\n" )'
    )

    expect( err ).to eq( "In file included from SRC/A-B/Foo.h:3,\nSRC\\OS\\task.h:2:2: error: #error \"include kernel.h first\"\n" )
  end

  it 'leaves line markers and plain text alone' do
    out, = respelled( '$stdout.binmode', '$stdout.write( "# 1 \"src/a/foo.h\" 1\nint a/b;\n" )' )

    expect( out ).to eq( "# 1 \"src/a/foo.h\" 1\nint a/b;\n" )
  end

  it 'passes on bytes that are no text and line endings as they are' do
    _, err, = respelled( '$stderr.binmode', '$stderr.write( "src/a/x.c:1: \x91f\x92\r\n".b )' )

    expect( err ).to eq( "SRC/A/x.c:1: \x91f\x92\r\n".b )
  end

  it "keeps the streams apart, and passes on the exit status and the compiler's files" do
    out, err, status, files = respelled(
      '$stdout.print( "src/a/x.c:1: note" )',
      '$stderr.print( "src/b/y.c:2: error" )',
      'File.binwrite( ARGV.first, "# 1 \"src/a/x.c\"" )',
      'exit( 3 )'
    )

    expect( [out, err, status.exitstatus] ).to eq( ['SRC/A/x.c:1: note', 'SRC/B/y.c:2: error', 3] )
    expect( files['out.i'] ).to eq( '# 1 "src/a/x.c"' )
  end

end
