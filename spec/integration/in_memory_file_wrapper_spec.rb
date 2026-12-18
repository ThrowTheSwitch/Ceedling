# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# The migration's unit specs read and write through InMemoryFileWrapper in place of
# FileWrapper. These examples run against both, the real one on disk, so the fake cannot
# drift from what the disk does: what each method returns, and which calls fail.
#
# A failure is matched as SystemCallError: platforms differ in the Errno they raise (Linux
# EISDIR, Windows EACCES), and the code under test rescues SystemCallError.

require 'spec_helper'
require 'spec_integration_helper'
require 'file_tree_helper'
require 'in_memory_file_wrapper'

shared_examples 'the file access the migration uses' do
  # Provided by each context: `files`, `root`, `seed( relative, content )`, `dir( relative )`
  def at(relative)
    return File.join( root, relative )
  end

  before( :each ) do
    seed( 'a.yml', "é\r\n".b )
    dir( 'sub' )
  end

  it 'tells files, directories and missing paths apart' do
    expect( [files.exist?( at( 'a.yml' ) ), files.directory?( at( 'a.yml' ) )] ).to eq( [true, false] )
    expect( [files.exist?( at( 'sub' ) ), files.directory?( at( 'sub' ) )] ).to eq( [true, true] )
    expect( [files.exist?( at( 'none' ) ), files.directory?( at( 'none' ) )] ).to eq( [false, false] )
  end

  it 'gives a file its size, and no status for a missing path' do
    expect( files.stat( at( 'a.yml' ) ).size ).to eq( 4 )
    expect( files.stat( at( 'none' ) ) ).to be_nil
  end

  it 'reads a file\'s bytes, and fails for a directory or a missing path' do
    expect( files.read_binary( at( 'a.yml' ) ) ).to eq( "é\r\n".b )
    expect { files.read_binary( at( 'sub' ) ) }.to raise_error( SystemCallError )
    expect { files.read_binary( at( 'none' ) ) }.to raise_error( SystemCallError )
  end

  it 'reads a file as text, or as many bytes as asked, and fails for a missing path' do
    seed( 'c.yml', "a: 1\n" )
    expect( files.read( at( 'c.yml' ) ) ).to eq( "a: 1\n" )
    expect( files.read( at( 'c.yml' ) ).encoding ).to eq( Encoding.default_external )
    expect( files.read( at( 'c.yml' ), 2 ) ).to eq( 'a:' )
    expect { files.read( at( 'none' ) ) }.to raise_error( SystemCallError )
  end

  it 'writes bytes as given, and fails in a missing directory or over a directory' do
    files.open( at( 'b.yml' ), 'wb' ) { |io| io.write( "x\r\n".b ) }
    expect( files.read_binary( at( 'b.yml' ) ) ).to eq( "x\r\n".b )
    expect { files.open( at( 'none/b.yml' ), 'wb' ) { |io| io.write( 'x' ) } }.to raise_error( SystemCallError )
    expect { files.open( at( 'sub' ), 'wb' ) { |io| io.write( 'x' ) } }.to raise_error( SystemCallError )
  end

  it 'renames a file over another, and fails over a directory, leaving both' do
    seed( 'b.yml', 'old' )
    files.rename( at( 'a.yml' ), at( 'b.yml' ) )
    expect( [files.exist?( at( 'a.yml' ) ), files.read_binary( at( 'b.yml' ) )] ).to eq( [false, "é\r\n".b] )

    expect { files.rename( at( 'b.yml' ), at( 'sub' ) ) }.to raise_error( SystemCallError )
    expect( [files.exist?( at( 'b.yml' ) ), files.directory?( at( 'sub' ) )] ).to eq( [true, true] )
    expect { files.rename( at( 'none' ), at( 'c.yml' ) ) }.to raise_error( SystemCallError )
  end

  it 'removes a file, and quietly leaves a missing path or a directory' do
    files.rm_f( at( 'a.yml' ) )
    expect( files.exist?( at( 'a.yml' ) ) ).to be( false )
    expect { files.rm_f( at( 'none' ) ) }.not_to raise_error
    files.rm_f( at( 'sub' ) )
    expect( files.directory?( at( 'sub' ) ) ).to be( true )
  end
end

describe 'InMemoryFileWrapper against FileWrapper on disk (integration)' do
  context 'FileWrapper on disk' do
    include FileTreeHelper

    let( :files ) { FileWrapper.new( loginator: IntegrationSpecHelpers::NULL, verbosinator: IntegrationSpecHelpers::NULL ) }

    around( :each ) do |example|
      with_tree_root do |root|
        @root = root
        example.run
      end
    end

    def root = @root
    def seed(relative, content) = write( at( relative ), content )
    def dir(relative) = FileUtils.mkdir_p( at( relative ) )

    it_behaves_like 'the file access the migration uses'
  end

  context 'InMemoryFileWrapper' do
    let( :files ) { InMemoryFileWrapper.new }

    def root = File.expand_path( '/w' )
    def seed(relative, content) = files.add( at( relative ), content )
    def dir(relative) = files.mkdir( at( relative ) )

    it_behaves_like 'the file access the migration uses'
  end
end
