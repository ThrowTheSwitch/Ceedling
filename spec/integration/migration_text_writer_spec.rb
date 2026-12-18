# =========================================================================
#   Ceedling - Test-Centered Build System for C
#   ThrowTheSwitch.org
#   Copyright (c) 2010-26 Mike Karlesky, Mark VanderVoord, & Greg Williams
#   SPDX-License-Identifier: MIT
# =========================================================================

# `ceedling migrate` writes every file through TextWriter: a temporary file beside the
# destination, flushed to disk and renamed over it, so a failure never leaves a partial
# file. Its unit spec holds the order of those steps; these hold what lands on disk, with a
# real FileWrapper.

require 'spec_helper'
require 'spec_integration_helper'
require 'file_tree_helper'
require 'migration/source/text_writer'
require 'migration/report/report_file'

describe 'ceedling migrate atomic writes (integration)' do
  include FileTreeHelper

  let( :files ) { FileWrapper.new( loginator: IntegrationSpecHelpers::NULL, verbosinator: IntegrationSpecHelpers::NULL ) }

  around( :each ) do |example|
    with_tree_root do |root|
      @root = root
      @path = File.join( root, 'out.yml' )
      example.run
    end
  end

  describe Migration::TextWriter do
    it 'writes the bytes as given and leaves no temporary file behind' do
      described_class.write( @path, "é\r\n".b, files )
      expect( File.binread( @path ) ).to eq( "é\r\n".b )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    it 'replaces an existing file' do
      write( @path, 'old' )
      described_class.write( @path, 'new'.b, files )
      expect( File.binread( @path ) ).to eq( 'new' )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    # Windows refuses a rename over a file another process holds open, and refuses moving
    # it aside too
    it 'leaves a destination held open whole, and no temporary file, when it cannot be replaced' do
      write( @path, 'old' )
      allow( files ).to receive( :rename ).and_raise( Errno::EACCES )
      expect { described_class.write( @path, 'new'.b, files ) }.to raise_error( Errno::EACCES )
      expect( File.binread( @path ) ).to eq( 'old' )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    it 'moves the destination aside and renames again when a rename over it is refused' do
      write( @path, 'old' )
      refused = false
      allow( files ).to receive( :rename ).and_wrap_original do |original, *args|
        next original.call( *args ) if refused

        refused = true
        raise Errno::EACCES
      end
      described_class.write( @path, 'new'.b, files )
      expect( File.binread( @path ) ).to eq( 'new' )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    it 'puts the destination back when the rename after moving it aside is refused too' do
      write( @path, 'old' )
      allow( files ).to receive( :rename ).and_wrap_original do |original, from, to|
        raise Errno::EACCES if to == @path && from.end_with?( '.tmp' )

        original.call( from, to )
      end
      expect { described_class.write( @path, 'new'.b, files ) }.to raise_error( Errno::EACCES )
      expect( File.binread( @path ) ).to eq( 'old' )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    it 'fails over a directory, leaving the directory and its contents and no temporary file' do
      write( File.join( @path, 'keep' ), 'k' )
      expect { described_class.write( @path, 'x'.b, files ) }.to raise_error( SystemCallError )
      expect( File.binread( File.join( @path, 'keep' ) ) ).to eq( 'k' )
      expect( Dir.children( @root ) ).to eq( ['out.yml'] )
    end

    it 'fails in a directory that does not exist, writing nothing' do
      expect { described_class.write( File.join( @root, 'none', 'out.yml' ), 'x'.b, files ) }.to raise_error( SystemCallError )
      expect( Dir.children( @root ) ).to eq( [] )
    end
  end

  # FileWrapper#mv would put the file inside a directory in the way, and report success
  describe 'FileWrapper#rename' do
    it 'refuses a directory in the way, where #mv moves the file into it' do
      write( File.join( @root, 'a.tmp' ), 'a' )
      write( File.join( @root, 'b.tmp' ), 'b' )
      FileUtils.mkdir_p( @path )

      expect { files.rename( File.join( @root, 'a.tmp' ), @path ) }.to raise_error( SystemCallError )
      files.mv( File.join( @root, 'b.tmp' ), @path )
      expect( Dir.children( @path ) ).to eq( ['b.tmp'] )
    end
  end

  describe Migration::ReportFile do
    it 'writes UTF-8 with LF endings on every platform' do
      described_class.write( @path, "a ↳ b\n".encode( Encoding::UTF_16LE ), files )
      expect( File.binread( @path ) ).to eq( "a ↳ b\n".b )
    end
  end
end
